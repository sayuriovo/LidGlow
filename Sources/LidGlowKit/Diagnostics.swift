import Foundation

/// `logoctl doctor` 用的诊断报告。只读，不写硬件。
/// 别人在 issue 里反馈问题时，贴这份报告就能看出卡在哪一层。
public enum Diagnostics {
    public static func report() -> [String] {
        var lines: [String] = []
        let os = ProcessInfo.processInfo.operatingSystemVersion
        lines.append(L("机型：", "Model: ") + (sysctlString("hw.model") ?? "?"))
        lines.append("macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) (\(sysctlString("kern.osversion") ?? "?"))")

        let pwm = Registry.names(ofClass: "AppleARMPWMDevice")
        lines.append(L("PWM 设备：", "PWM devices: ") + (pwm.isEmpty ? "-" : pwm.joined(separator: ", ")))

        do {
            let light = try LogoLight()
            lines.append(L("✅ 找到 logo 灯：\(light.deviceName)", "✅ Found the logo light: \(light.deviceName)"))
            lines.append(L("   default-hz=\(light.hz)  pwm-frequency=\(light.clock)  每周期 \(light.ticks) 个时钟", "   default-hz=\(light.hz)  pwm-frequency=\(light.clock)  \(light.ticks) clock ticks per cycle"))
            lines.append(String(format: L("   亮度范围：%.3f%% ~ %.3f%%", "   Brightness range: %.3f%% ~ %.3f%%"), light.range.lowerBound * 100, light.range.upperBound * 100))
            if let s = light.state {
                lines.append(String(format: L("   当前寄存器：high=%d low=%d（%.2f%%）", "   Current register: high=%d low=%d (%.2f%%)"), s.high, s.low, s.fraction * 100))
            }
            lines.append(L("   可用后端（按优先顺序）：", "   Backends (in order): ") + light.backendNames.joined(separator: " → "))
        } catch {
            lines.append("❌ \(error)")
        }

        let sys = SystemControl.check()
        lines.append((sys.available ? "✅ " : "⚠️ ") + L("系统维持方式（CoreBrightness BrightnessSystemClient）：", "System-maintained mode (CoreBrightness BrightnessSystemClient):"))
        sys.details.forEach { lines.append("   \($0)") }
        if let sc = SystemControl() {
            if let n = sc.appliedNits { lines.append(String(format: L("   系统给 logo 的亮度：%.1f 尼特", "   System logo brightness: %.1f nits"), n)) }
            if let m = sc.backlightMode { lines.append(L("   LEBacklightMode = \(m)（0 表示用过官方关灯命令）", "   LEBacklightMode = \(m) (0 means the official turn-off command was used)")) }
            if SystemControl.loadBackup() != nil {
                lines.append((sc.isModified ? L("   对照表已被修改", "   Tables modified") : L("   对照表与备份一致", "   Tables match the backup")) + L("，原表备份在 ", "; original backup at ") + SystemControl.backupURL.path)
            } else {
                lines.append(L("   对照表未被修改（没有备份文件）", "   Tables not modified (no backup file)"))
            }
        } else if sys.available {
            lines.append(L("   ⚠️ 读不到系统的 logo 对照表", "   ⚠️ Could not read the system logo tables"))
        }

        let apple = AppleClassBackend.check()
        lines.append((apple.available ? "✅ " : "⚠️ ") + L("备用后端 CoreBrightness PWMDeviceController：", "Fallback backend CoreBrightness PWMDeviceController:"))
        apple.details.forEach { lines.append("   \($0)") }

        let state = ControlStore.load()
        if state.controlled {
            lines.append(L("控制状态：由程序控制", "Control state: app-controlled") + " (mode \(state.mode ?? "?"), method \(state.method ?? "?")). " + L("运行 `logoctl on` 可恢复跟随系统", "Run `logoctl on` to follow the system again"))
        } else {
            lines.append(L("控制状态：跟随系统", "Control state: following the system"))
        }
        return lines
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }
}
