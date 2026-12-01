import AppKit
import Foundation
import LidGlowKit

let usage = L("""
logoctl：控制 MacBook 屏幕背面发光 logo 的亮度

用法：
  logoctl get                         查看当前状态
  logoctl set <0-1>                   由程序控制：固定亮度，屏幕亮度变化时不跟着变
  logoctl off                         由程序控制：关灯
  logoctl on                          跟随系统：恢复默认的自动亮度
  logoctl hold <0-1|off>              备用方式：被改了就改回来来保持亮度（会闪），
          [--interval 毫秒]           只在 set 用不了时使用；Ctrl+C 结束并交还给系统
  logoctl breathe [每分钟次数]        呼吸效果（默认每分钟 10 次），按 Ctrl+C 结束
          [--min 0] [--max 0.5] [--duration 秒] [--old]   --old 用旧算法（对比用）
  logoctl pulse [次数]                快速闪烁（默认 2 次），结束后回到原来的状态
  logoctl trigger <指令>              外部触发：pulse [次数] | alert | working | attention | done | idle
                                      菜单栏 App 在运行时由 App 执行，否则只支持 pulse 类
  logoctl doctor                      诊断：检查机型、设备和后端（只读）

set / off 会修改系统的 logo 对照表（原表已备份），程序退出后仍然有效，直到运行 logoctl on。
特效结束或按 Ctrl+C 时，灯会回到特效开始前的状态。
如果灯不对劲：运行 logoctl on 或 scripts/restore.sh，再调一下屏幕亮度。
""", """
logoctl: control the glowing logo on the back of a MacBook display

Usage:
  logoctl get                         Show the current state
  logoctl set <0-1>                   App-controlled: fixed brightness that ignores screen brightness
  logoctl off                         App-controlled: light off
  logoctl on                          Follow the system: restore macOS automatic brightness
  logoctl hold <0-1|off>              Fallback: keep a level by rewriting it whenever it changes (flickers),
          [--interval ms]             only if set doesn't work; Ctrl+C stops and hands back to the system
  logoctl breathe [per-minute]        Breathing effect (default 10/min), Ctrl+C to stop
          [--min 0] [--max 0.5] [--duration s] [--old]   --old uses the old algorithm (for comparison)
  logoctl pulse [count]               Quick pulses (default 2), then back to the previous state
  logoctl trigger <action>            External trigger: pulse [count] | alert | working | attention | done | idle
                                      Handled by the menu bar app when it's running; otherwise only pulse-type actions
  logoctl doctor                      Diagnostics: check model, device and backends (read-only)

set / off change the system's logo tables (originals backed up) and stay in effect after exit until logoctl on.
When an effect ends or you press Ctrl+C, the light returns to its previous state.
If the light misbehaves: run logoctl on or scripts/restore.sh, then nudge the screen brightness.
""")

// Ctrl+C / kill 时设置这个标记，让特效循环优雅退出并恢复灯光
nonisolated(unsafe) var stopRequested: Int32 = 0
signal(SIGINT) { _ in stopRequested = 1 }
signal(SIGTERM) { _ in stopRequested = 1 }

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

/// 读 "--name 值" 形式的选项
func option(_ args: [String], _ name: String) -> Double? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    guard let v = Double(args[i + 1]) else { fail(L("\(name) 后面要跟一个数字", "\(name) must be followed by a number")) }
    return v
}

/// 不带值的开关选项
let flagOptions: Set<String> = ["--old"]

/// 第一个不是选项的参数（以及不是某个选项的值）
func positional(_ args: [String]) -> String? {
    var skip = false
    for a in args {
        if skip { skip = false; continue }
        if flagOptions.contains(a) { continue }
        if a.hasPrefix("--") { skip = true; continue }
        return a
    }
    return nil
}

func percent(_ f: Double) -> String { String(format: "%.1f%%", f * 100) }

func openLight() -> LogoLight {
    do { return try LogoLight() } catch { fail("\(error)") }
}

/// 运行一段特效，结束（或被 Ctrl+C 打断）后回到特效开始前的状态
func runEffect(_ light: LogoLight, _ body: (EffectPlayer) throws -> Void) {
    let before = ControlStore.load()
    let systemFraction = before.controlled ? before.systemFraction : light.state?.fraction
    let player = EffectPlayer(light: light, isCancelled: { stopRequested != 0 })
    var effectError: Error?
    do { try body(player) } catch { effectError = error }
    do {
        try light.restoreAfterEffect(before, systemFraction: systemFraction)
    } catch {
        fail(L("⚠️ 恢复失败：\(error)\n请运行 logoctl on，或者调一下屏幕亮度。", "⚠️ Restore failed: \(error)\nRun logoctl on, or nudge the screen brightness."))
    }
    if let e = effectError { fail(L("特效中断：\(e)", "Effect interrupted: \(e)")) }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { print(usage); exit(0) }
let rest = Array(args.dropFirst())

switch command {
case "get":
    let light = openLight()
    let s = ControlStore.load()
    if let st = light.state {
        print(L("寄存器亮度：\(percent(st.fraction))（high=\(st.high) low=\(st.low)）", "Register brightness: \(percent(st.fraction)) (high=\(st.high) low=\(st.low))"))
    }
    if let nits = SystemControl()?.appliedNits {
        print(String(format: L("系统给 logo 的亮度：%.1f 尼特", "System logo brightness: %.1f nits"), nits))
    }
    if s.controlled {
        let what = s.mode == "off" ? L("关灯", "Off") : L("固定亮度 \(percent(s.fraction ?? 0))", "fixed brightness \(percent(s.fraction ?? 0))")
        let how = s.method == ControlMethod.system.rawValue ? L("系统维持", "held by the system") : L("只写了一次，可能已被系统覆盖", "written once, may have been overridden by the system")
        print(L("控制状态：由程序控制（\(what)，\(how)）", "Control state: app-controlled (\(what), \(how))"))
    } else {
        print(L("控制状态：跟随系统", "Control state: following the system"))
    }

case "set", "off":
    let v: Double
    if command == "off" {
        v = 0
    } else {
        guard let arg = positional(rest), let x = Double(arg), (0...1).contains(x) else {
            fail(L("用法：logoctl set <0-1>，例如 logoctl set 0.5（0 等于关灯）", "Usage: logoctl set <0-1>, e.g. logoctl set 0.5 (0 means off)"))
        }
        v = x
    }
    let light = openLight()
    let result: (method: ControlMethod, systemError: Error?)
    do { result = try light.takeOver(fraction: v) } catch { fail("\(error)") }
    print(v == 0 ? L("已关灯。", "Light off.") : L("已设为 \(percent(v))。", "Set to \(percent(v))."))
    switch result.method {
    case .system:
        print(L("由系统维持：屏幕亮度变化时不会跟着变，也不闪。运行 logoctl on 恢复跟随系统。", "Held by the system: it won’t follow screen brightness changes and won’t flicker. Run logoctl on to follow the system again."))
    case .direct:
        print(L("⚠️ 没能通过系统维持：", "⚠️ Could not hand it to the system: ") + (result.systemError.map { "\($0)" } ?? "?"))
        print(L("   只写了一次，屏幕亮度变化时会被系统覆盖。可以改用 logoctl hold。", "   Written once; screen brightness changes will override it. Try logoctl hold instead."))
    }

case "hold":
    guard let arg = positional(rest) else { fail(L("用法：logoctl hold <0-1|off>", "Usage: logoctl hold <0-1|off>")) }
    let target: Keeper.Target
    if arg == "off" {
        target = .off
    } else if let v = Double(arg), (0...1).contains(v) {
        target = .brightness(v)
    } else {
        fail(L("用法：logoctl hold <0-1|off>，例如 logoctl hold 0.3", "Usage: logoctl hold <0-1|off>, e.g. logoctl hold 0.3"))
    }
    let light = openLight()
    if case .brightness(let v) = target { light.takeControl(mode: "set", fraction: v) } else { light.takeControl(mode: "off") }
    var keeper = Keeper(light: light, target: target, isCancelled: { stopRequested != 0 })
    if let ms = option(rest, "--interval") {
        guard ms >= 1 else { fail(L("--interval 单位是毫秒，至少 1", "--interval is in milliseconds, at least 1")) }
        keeper.interval = ms / 1000
    }
    let what: String
    if case .brightness(let v) = target { what = L("亮度 \(percent(v))", "brightness \(percent(v))") } else { what = L("关灯", "Off") }
    print(L("保持\(what)中，被系统覆盖时会自动改回来。按 Ctrl+C 结束。", "Holding \(what); changes back when the system overrides it. Press Ctrl+C to stop."))
    do {
        try keeper.run { n in print(L("  系统改了亮度，已改回（第 \(n) 次）", "  The system changed the brightness; changed it back (\(n) times)")) }
    } catch {
        print(L("⚠️ 写入出错：\(error)", "⚠️ Write error: \(error)"))
    }
    do { try light.releaseControl() } catch { fail(L("⚠️ 交还失败：\(error)\n请运行 logoctl on，或者调一下屏幕亮度。", "⚠️ Handing back failed: \(error)\nRun logoctl on, or nudge the screen brightness.")) }
    print(L("\n已结束，交还给系统。", "\nStopped; handed back to the system."))

case "on":
    let light = openLight()
    do { try light.releaseControl() } catch { fail("⚠️ \(error)") }
    print(L("已恢复跟随系统：系统的对照表已写回原值。屏幕亮度或环境光变化时，系统会接着自动调节 logo。", "Following the system again: the system tables were restored. The logo will adjust with screen brightness and ambient light."))

case "breathe":
    let perMinute = positional(rest).flatMap(Double.init) ?? 10
    let old = rest.contains("--old")
    let lo = option(rest, "--min") ?? (old ? 0.02 : 0)
    let hi = option(rest, "--max") ?? 0.5
    let duration = option(rest, "--duration")
    guard perMinute > 0, lo >= 0, hi <= 1, lo < hi else { fail(L("参数不对：要求 次数 > 0，0 ≤ min < max ≤ 1", "Invalid arguments: need count > 0 and 0 ≤ min < max ≤ 1")) }
    let light = openLight()
    print(L("呼吸中：每分钟 \(perMinute) 次，亮度 \(percent(lo)) ~ \(percent(hi))。按 Ctrl+C 结束。", "Breathing: \(perMinute)/min, brightness \(percent(lo)) ~ \(percent(hi)). Press Ctrl+C to stop.") + (old ? " (old algorithm)" : ""))
    runEffect(light) { player in
        var p = player
        p.smooth = !old
        if old { p.fps = 30 }
        try p.breathe(perMinute: perMinute, min: lo, max: hi, duration: duration)
    }
    print(L("\n已结束，灯回到原来的状态（后端 \(light.activeBackend.name)）。", "\nStopped; the light is back to its previous state (backend \(light.activeBackend.name))."))

case "pulse":
    let count = positional(rest).flatMap(Int.init) ?? 2
    guard count > 0 else { fail(L("次数要大于 0", "Count must be greater than 0")) }
    let light = openLight()
    runEffect(light) { try $0.pulse(count: count) }
    print(L("闪了 \(count) 次，灯回到原来的状态。", "Pulsed \(count) times; the light is back to its previous state."))

case "trigger":
    guard let action = TriggerAction(rest.joined(separator: " ")) else {
        fail(L("用法：logoctl trigger <\(TriggerAction.usage)>", "Usage: logoctl trigger <\(TriggerAction.usage)>"))
    }
    let appRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: TriggerChannel.appBundleID).isEmpty
    if appRunning {
        // 交给菜单栏 App 统一调度，避免两边同时写灯
        TriggerChannel.post(action)
    } else {
        // App 没在运行：闪烁类的指令自己执行；working / idle 需要常驻进程，跳过
        switch action {
        case .pulse(let n):
            runEffect(openLight()) { try $0.pulse(count: n) }
        case .attention, .done, .alert:
            runEffect(openLight()) { try $0.pulse(count: 2, onTime: 0.1, offTime: 0.12) }
        case .working, .idle:
            break
        }
    }

case "doctor":
    Diagnostics.report().forEach { print($0) }

case "-h", "--help", "help":
    print(usage)

default:
    fail(L("未知命令 \(command)\n\n\(usage)", "Unknown command \(command)\n\n\(usage)"))
}
