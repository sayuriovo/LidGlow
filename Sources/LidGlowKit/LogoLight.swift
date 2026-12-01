import Foundation
import IOKit

public enum LogoLightError: Error, CustomStringConvertible {
    case deviceNotFound(String)
    case propertyMissing(String)
    case writeFailed(backend: String, code: kern_return_t)
    case backendUnavailable(String)
    case noBackend
    case systemControlFailed(String)

    public var description: String {
        switch self {
        case .deviceNotFound(let n):
            return L("找不到 logo 灯设备 \(n)。这台 Mac 可能没有发光 logo，或者系统换了设备名。运行 `logoctl doctor` 查看详情。", "Logo light device \(n) not found. This Mac may not have a glowing logo, or macOS renamed the device. Run `logoctl doctor` for details.")
        case .propertyMissing(let k):
            return L("设备缺少属性 \(k)", "Device is missing property \(k)")
        case .writeFailed(let b, let code):
            return L("写入失败（后端 ", "Write failed (backend ") + b + L("，返回码 ", ", code ") + String(format: "0x%08x", UInt32(bitPattern: code)) + L("）", ")")
        case .backendUnavailable(let b):
            return L("后端 \(b) 不可用", "Backend \(b) unavailable")
        case .noBackend:
            return L("没有可用的后端", "No backend available")
        case .systemControlFailed(let why):
            return L("通过系统控制失败：\(why)", "System control failed: \(why)")
        }
    }
}

/// 驱动用的亮度单位：0 到 2³²，2³¹ 就是 50%
public enum Duty {
    public static let fullScale: Double = 4_294_967_296

    public static func units(_ fraction: Double) -> UInt64 {
        UInt64((min(max(fraction, 0), 1) * fullScale).rounded())
    }

    public static func fraction(_ units: UInt64) -> Double {
        Double(units) / fullScale
    }
}

/// 驱动寄存器里的 PWM 状态：亮的时长和灭的时长（单位是时钟周期）
public struct PWMState: Equatable {
    public let high: Int
    public let low: Int
    public var fraction: Double { Double(high) / Double(max(high + low, 1)) }
}

/// logo 灯。负责找设备、读状态、写亮度，写失败时自动换后端。
public final class LogoLight {
    public static let defaultDeviceName = "bklb-backlight"

    public let deviceName: String
    /// PWM 频率，从 default-hz 读出来（这台机器上是 25000）
    public let hz: Int
    /// PWM 时钟，从 pwm-frequency 读出来（这台机器上是 24 MHz）
    public let clock: Int

    let service: io_service_t
    private var backends: [LogoBackend]
    public private(set) var activeBackend: LogoBackend

    public init(deviceName: String = LogoLight.defaultDeviceName) throws {
        guard let s = Registry.find(deviceName) else { throw LogoLightError.deviceNotFound(deviceName) }
        guard let hz = Registry.int(s, "default-hz"), hz > 0 else {
            IOObjectRelease(s); throw LogoLightError.propertyMissing("default-hz")
        }
        guard let clock = Registry.int(s, "pwm-frequency"), clock > 0 else {
            IOObjectRelease(s); throw LogoLightError.propertyMissing("pwm-frequency")
        }
        self.deviceName = deviceName
        self.service = s
        self.hz = hz
        self.clock = clock
        let direct = DirectBackend(service: s)
        var list: [LogoBackend] = [direct]
        if let apple = AppleClassBackend(service: s) { list.append(apple) }
        self.backends = list
        self.activeBackend = direct
    }

    deinit { IOObjectRelease(service) }

    // MARK: 读

    /// 当前寄存器状态。注意：这是系统最近一次写入的值，不一定反映灯的真实亮度。
    public var state: PWMState? {
        guard let h = Registry.int(service, "high-period"), let l = Registry.int(service, "low-period") else { return nil }
        return PWMState(high: h, low: l)
    }

    /// 一个 PWM 周期有多少个时钟周期（24 MHz / 25000 Hz = 960）
    public var ticks: Int { max(clock / hz, 2) }

    /// 硬件允许的亮度范围：最少亮半个时钟周期，最多灭半个时钟周期。
    /// 和 Apple 的 hwMinPwm / hwMaxPwm 一致（约 0.05% 到 99.95%）
    public var range: ClosedRange<Double> {
        let half = 0.5 / Double(ticks)
        return half...(1 - half)
    }

    public var backendNames: [String] { backends.map(\.name) }

    /// 寄存器里的 enabled（灯是否开启）。读不到时返回 nil。
    public var registryEnabled: Bool? {
        Registry.property(service, "enabled") as? Bool
    }

    // MARK: 写

    /// 动态频率允许的最低 PWM 频率。太低可能出现肉眼或相机可见的频闪，所以设个下限（推测值，待实测）
    public static let minDynamicHz = 2000
    /// 动态频率下，希望"亮"的部分至少有这么多个时钟周期，这样相邻两档亮度之间的跳变不超过约 5%
    public static let targetOnTicks = 20.0

    /// 某个频率下，一个 PWM 周期有多少个时钟周期
    public func ticks(atHz hz: Int) -> Int { max(clock / max(hz, 1), 2) }

    /// 某个频率下硬件允许的亮度范围
    public func range(atHz hz: Int) -> ClosedRange<Double> {
        let half = 0.5 / Double(ticks(atHz: hz))
        return half...(1 - half)
    }

    /// 为某个亮度挑选 PWM 频率。
    /// 960 个时钟一个周期时，最小一档是 0.1%，很暗的时候相邻两档的亮度差别很大，呼吸到暗部就会一顿一顿的。
    /// 降低频率可以让一个周期包含更多时钟，暗部就能调得更细。系统自己也会这样做：测试 1 时看到过总周期变成 1977。
    ///
    /// 频率随亮度**连续**变化，不要分档：
    /// 暗的时候 LED 的脉冲很短，同样的占空比，频率越低、单个脉冲越长，看起来反而越亮。
    /// 曾经把频率改成 25000 / 12500 / 6250 / 3125 四档，结果每次跨档亮度都会突然跳一下，
    /// 呼吸变暗时看起来像"突然回亮"（DEVLOG：呼吸像锯齿）。连续变化时这个效应是渐变的，看不出来。
    public func dynamicHz(for fraction: Double) -> Int {
        let ideal = Double(clock) * max(fraction, 0) / Self.targetOnTicks
        return Int(min(max(ideal, Double(Self.minDynamicHz)), Double(hz)))
    }

    /// 设置亮度（0 到 1），会自动夹到硬件允许的范围。
    /// dynamicFrequency 为 true 时，暗的时候会降低 PWM 频率，换取更细的亮度档位（呼吸等动画用）。
    public func setBrightness(_ fraction: Double, dynamicFrequency: Bool = false) throws {
        let useHz = dynamicFrequency ? dynamicHz(for: fraction) : hz
        let r = range(atHz: useHz)
        let clamped = min(max(fraction, r.lowerBound), r.upperBound)
        try write(duty: Duty.units(clamped), enabled: true, hz: useHz)
    }

    /// 关灯（set-enabled = false）
    public func turnOff() throws {
        try write(duty: Duty.units(range.lowerBound), enabled: false, hz: hz)
    }

    private let writeLock = NSLock()

    private func write(duty: UInt64, enabled: Bool, hz: Int) throws {
        writeLock.lock()
        defer { writeLock.unlock() }
        // 先用当前后端，失败了按顺序试其他后端
        let order = [activeBackend] + backends.filter { $0 !== activeBackend }
        var lastError: Error = LogoLightError.noBackend
        for backend in order {
            do {
                try backend.write(duty: duty, enabled: enabled, hz: hz)
                activeBackend = backend
                return
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}
