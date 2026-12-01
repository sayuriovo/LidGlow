import Foundation
import IOKit
import ObjectiveC

/// 真正把亮度写给硬件的"后端"。
/// 设计成可替换的：某次系统更新弄坏了一个后端，可以自动换另一个。
public protocol LogoBackend: AnyObject {
    var name: String { get }
    /// duty：0 到 2³²（2³¹ = 50%）；enabled：灯是否开启；hz：PWM 频率
    func write(duty: UInt64, enabled: Bool, hz: Int) throws
}

// MARK: - 后端 B：直接写驱动（首选）

/// 直接用 IORegistryEntrySetCFProperties 写 PWM 驱动。
/// 格式来自 DEVLOG 的测试 5/6：三个键必须放在同一个字典里，set-enabled 必须是布尔值。
final class DirectBackend: LogoBackend {
    let name = "direct-iokit"
    private let service: io_service_t

    init(service: io_service_t) { self.service = service }

    func write(duty: UInt64, enabled: Bool, hz: Int) throws {
        let dict: [String: Any] = [
            "set-duty-cycle": NSNumber(value: Int64(duty)),
            "set-enabled": (enabled ? kCFBooleanTrue : kCFBooleanFalse) as Any,
            "set-hz": NSNumber(value: Int64(hz)),
        ]
        let r = IORegistryEntrySetCFProperties(service, dict as CFDictionary)
        if r != KERN_SUCCESS { throw LogoLightError.writeFailed(backend: name, code: r) }
    }
}

// MARK: - 后端 A：借用 Apple CoreBrightness 的 PWMDeviceController（备用）

/// 调用 Apple 私有类 PWMDeviceController。只有直接写失败时才会用到。
/// 启动前会检查类和方法签名，跟预期不一致就不启用，绝不乱调。
final class AppleClassBackend: LogoBackend {
    let name = "corebrightness-class"

    static let frameworkPath = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
    static let className = "PWMDeviceController"
    /// 测试 3 时在 macOS 27.2.1 上看到的方法签名
    static let expectedSignatures: [String: String] = [
        "initWithService:": "@20@0:8I16",
        "setDutyCycle:": "B24@0:8Q16",
        "setEnabled:commit:": "B24@0:8B16B20",
    ]

    private typealias Ptr = UnsafeRawPointer
    private typealias AllocFn = @convention(c) (Ptr, Selector) -> Ptr
    private typealias InitFn = @convention(c) (Ptr, Selector, UInt32) -> Ptr?
    private typealias SetDutyFn = @convention(c) (Ptr, Selector, UInt64) -> Bool
    private typealias SetEnabledFn = @convention(c) (Ptr, Selector, Bool, Bool) -> Bool

    private let service: io_service_t
    private let cls: AnyClass
    private var controller: Ptr?   // 第一次用到时才创建

    /// 检查结果：每个方法是否存在且签名一致。只读，不创建任何对象。
    static func check() -> (available: Bool, details: [String]) {
        guard dlopen(frameworkPath, RTLD_NOW) != nil else { return (false, [L("无法加载 CoreBrightness", "Could not load CoreBrightness")]) }
        guard let cls: AnyClass = objc_lookUpClass(className) else { return (false, [L("找不到类 \(className)", "Class not found: \(className)")]) }
        var ok = true
        var details: [String] = []
        for (sel, expected) in expectedSignatures.sorted(by: { $0.key < $1.key }) {
            guard let m = class_getInstanceMethod(cls, NSSelectorFromString(sel)) else {
                ok = false; details.append(L("缺少方法 \(sel)", "Missing method \(sel)")); continue
            }
            let actual = method_getTypeEncoding(m).map { String(cString: $0) } ?? "?"
            if actual == expected {
                details.append(L("\(sel) 签名一致", "\(sel) signature matches"))
            } else {
                ok = false; details.append(L("\(sel) 签名变了：\(actual)（预期 \(expected)）", "\(sel) signature changed: \(actual) (expected \(expected))"))
            }
        }
        return (ok, details)
    }

    init?(service: io_service_t) {
        guard Self.check().available, let c: AnyClass = objc_lookUpClass(Self.className) else { return nil }
        self.service = service
        self.cls = c
    }

    private func imp<T>(_ sel: String, _ t: T.Type) -> T {
        unsafeBitCast(method_getImplementation(class_getInstanceMethod(cls, NSSelectorFromString(sel))!), to: t)
    }

    private func obtainController() throws -> Ptr {
        if let c = controller { return c }
        let clsPtr = Ptr(Unmanaged.passUnretained(cls as AnyObject).toOpaque())
        guard let am = class_getClassMethod(cls, NSSelectorFromString("alloc")) else {
            throw LogoLightError.backendUnavailable(name)
        }
        let raw = unsafeBitCast(method_getImplementation(am), to: AllocFn.self)(clsPtr, NSSelectorFromString("alloc"))
        guard let c = imp("initWithService:", InitFn.self)(raw, NSSelectorFromString("initWithService:"), service) else {
            throw LogoLightError.backendUnavailable(name)
        }
        controller = c
        return c
    }

    func write(duty: UInt64, enabled: Bool, hz: Int) throws {
        let c = try obtainController()
        let ok: Bool
        if enabled {
            ok = imp("setDutyCycle:", SetDutyFn.self)(c, NSSelectorFromString("setDutyCycle:"), duty)
        } else {
            ok = imp("setEnabled:commit:", SetEnabledFn.self)(c, NSSelectorFromString("setEnabled:commit:"), false, true)
        }
        if !ok { throw LogoLightError.writeFailed(backend: name, code: -1) }
    }
}
