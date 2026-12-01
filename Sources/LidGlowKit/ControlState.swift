import Foundation

/// 记录"现在是谁在控制灯"，这样 `logoctl on` 能把控制权交还给系统。
/// 存在 ~/Library/Application Support/LidGlow/state.json
public struct ControlState: Codable, Equatable {
    /// 是否由我们接管
    public var controlled: Bool = false
    /// 接管前系统设定的亮度（交还控制权时写回去）
    public var systemFraction: Double?
    /// 我们设定的模式，例如 "set" 或 "off"
    public var mode: String?
    /// 我们设定的亮度（mode == "set" 时有效）
    public var fraction: Double?
    /// 用的是哪种方式维持："system"（系统维持，不闪）或 "direct"（只写了一次，会被系统覆盖）
    public var method: String?

    public init() {}
}

/// 由程序控制时，用哪种方式维持亮度
public enum ControlMethod: String {
    /// 修改系统对照表，系统自己维持：不闪，程序退出后也有效
    case system
    /// 只直接写一次：屏幕亮度变化时会被系统覆盖
    case direct
}

public enum ControlStore {
    public static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LidGlow/state.json")
    }

    public static func load() -> ControlState {
        guard let data = try? Data(contentsOf: url),
              let s = try? JSONDecoder().decode(ControlState.self, from: data) else { return ControlState() }
        return s
    }

    public static func save(_ s: ControlState) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: url, options: .atomic) }
    }

    public static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

extension LogoLight {
    /// 接管前记下系统当前的亮度（已经接管过就不重复记）
    public func takeControl(mode: String, fraction: Double? = nil) {
        var s = ControlStore.load()
        if !s.controlled {
            s.systemFraction = state?.fraction
            s.controlled = true
        }
        s.mode = mode
        s.fraction = fraction
        ControlStore.save(s)
    }

    /// 由程序控制：把 logo 设成 fraction（0 = 关灯）。
    /// 优先修改系统对照表，让系统自己维持（不闪、程序退出后也有效）；不行就退回只写一次。
    /// 返回实际用的方式，以及（如果系统方式失败）失败原因。
    @discardableResult
    public func takeOver(fraction f: Double) throws -> (method: ControlMethod, systemError: Error?) {
        let off = f <= 0
        takeControl(mode: off ? "off" : "set", fraction: off ? nil : f)
        var method = ControlMethod.direct
        var systemError: Error?
        if let sys = SystemControl() {
            do {
                try sys.apply(nits: off ? 0 : calibration.nits(forFraction: f))
                method = .system
            } catch {
                systemError = error
            }
        } else {
            systemError = LogoLightError.systemControlFailed(L("CoreBrightness 的系统接口不可用（运行 logoctl doctor 查看）", "CoreBrightness system interface unavailable (run logoctl doctor for details)"))
        }
        // 系统要等下一次重新计算才会按新表调整，所以再直接写一次，让 logo 立刻到位
        if off { try turnOff() } else { try setBrightness(f) }
        var s = ControlStore.load()
        s.method = method.rawValue
        ControlStore.save(s)
        return (method, systemError)
    }

    /// 交还控制权（"跟随系统"）：写回系统的原始对照表，再写回接管前的亮度。
    /// 之后屏幕亮度一变，系统就会接着自己调。
    public func releaseControl() throws {
        var tableError: Error?
        if SystemControl.loadBackup() != nil {
            do {
                guard let sys = SystemControl() else {
                    throw LogoLightError.systemControlFailed(L("系统接口不可用，无法写回原始对照表", "System interface unavailable; could not restore the original tables"))
                }
                try sys.restore()
            } catch {
                tableError = error
            }
        }
        let s = ControlStore.load()
        try setBrightness(s.systemFraction ?? state?.fraction ?? 0.15)
        ControlStore.clear()
        if let e = tableError { throw e }
    }

    /// 特效（呼吸、闪烁）结束后，回到特效开始前的状态
    public func restoreAfterEffect(_ before: ControlState, systemFraction: Double?) throws {
        if before.controlled {
            if before.mode == "off" { try turnOff() } else { try setBrightness(before.fraction ?? systemFraction ?? 0.15) }
        } else {
            try setBrightness(systemFraction ?? 0.15)
        }
    }
}
