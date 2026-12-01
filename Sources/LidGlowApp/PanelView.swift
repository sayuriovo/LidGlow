import SwiftUI
import LidGlowKit

/// 点菜单栏图标弹出的面板：只放常用的快速切换，详细设置在设置窗口里。
/// 样式参考 macOS 控制中心：标题 + 分组的圆角模块。
struct PanelView: View {
    @EnvironmentObject private var c: LightController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if c.available {
                Picker(L("控制方式", "Control"), selection: Binding(get: { c.mode }, set: { c.setMode($0) })) {
                    Text(L("跟随系统", "Follow system")).tag(LightController.Mode.system)
                    Text(L("由程序控制", "App-controlled")).tag(LightController.Mode.program)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                brightnessModule
                effectsModule
            }

            if let e = c.errorText {
                Text(e)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().padding(.vertical, 2)
            HStack {
                Button(L("设置…", "Settings…")) {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut(",")
                Spacer()
                Button(L("退出", "Quit")) { c.quit(restoreSystem: false) }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            c.refresh()
            c.acknowledgeReminder()   // 打开面板就算"看到了"，停止重复提醒
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Logo 灯", "Logo light")).font(.headline)
                Spacer()
                if let n = c.appliedNits {
                    Text(L("\(Int(n.rounded())) 尼特", "\(Int(n.rounded())) nits")).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            // 现在灯为什么在动：一排图标，鼠标停在上面能看到说明
            HStack(spacing: 6) {
                ForEach(statusIcons, id: \.symbol) { icon in
                    Image(systemName: icon.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(icon.tint)
                        .frame(width: 24, height: 22)
                        .background(icon.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .help(icon.help)
                }
                Spacer()
            }
        }
    }

    private struct StatusIcon {
        let symbol: String
        let tint: Color
        let help: String
    }

    /// 顺序：提醒 → 状态 → 安静条件 → 底色
    private var statusIcons: [StatusIcon] {
        var a: [StatusIcon] = []
        for (key, entry) in c.reminders.sorted(by: { $0.value.kind > $1.value.kind }) {
            let need = entry.kind == .needYou
            a.append(StatusIcon(symbol: need ? "hand.raised.fill" : (key == "export" ? "film" : "checkmark.circle.fill"),
                                tint: need ? .orange : .green,
                                help: L("提醒·\(entry.kind.title)：\(entry.reason)", "Reminder · \(entry.kind.title): \(entry.reason)")))
        }
        if c.meetingActive { a.append(StatusIcon(symbol: "video.fill", tint: .red, help: L("状态：会议中（摄像头或麦克风在用）", "State: in a meeting (camera or microphone in use)"))) }
        if c.agentWorking && c.agentShowWorking { a.append(StatusIcon(symbol: "sparkles", tint: .purple, help: L("状态：AI 助手工作中", "State: AI assistant working"))) }
        if c.musicOn { a.append(StatusIcon(symbol: "music.note", tint: .pink, help: L("状态：音乐律动", "State: music"))) }
        if c.breathing { a.append(StatusIcon(symbol: "wind", tint: .teal, help: L("状态：呼吸", "State: breathing"))) }
        if c.nightActive { a.append(StatusIcon(symbol: "moon.zzz.fill", tint: .indigo, help: L("夜间时段", "Night hours"))) }
        if c.lidClosed { a.append(StatusIcon(symbol: "laptopcomputer.slash", tint: .gray, help: L("盖子已合上", "Lid closed"))) }
        if c.animationPaused { a.append(StatusIcon(symbol: "pause.circle", tint: .gray, help: L("灯效已暂停（息屏、锁屏或低电量）", "Effects paused (display asleep, screen locked or Low Power Mode)"))) }
        switch c.mode {
        case .system: a.append(StatusIcon(symbol: "laptopcomputer", tint: .secondary, help: L("底色：跟随系统", "Base: follow system")))
        case .program:
            a.append(c.isOff
                     ? StatusIcon(symbol: "moon", tint: .secondary, help: L("底色：关灯", "Base: off"))
                     : StatusIcon(symbol: "sun.max", tint: .secondary, help: L("底色：固定亮度 \(Int(c.brightness * 100))%", "Base: fixed brightness \(Int(c.brightness * 100))%")))
        }
        return a
    }

    private var brightnessModule: some View {
        Module {
            HStack(spacing: 8) {
                Image(systemName: "sun.min").foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { c.brightness }, set: { c.dragBrightness($0) }),
                    in: 0.01...1,
                    onEditingChanged: { editing in if !editing { c.commitBrightness() } }
                )
                Image(systemName: "sun.max").foregroundStyle(.secondary)
            }
            .disabled(c.mode == .system || c.isOff)

            row(L("关灯", "Off"), systemImage: "moon") {
                Toggle(L("关灯", "Off"), isOn: Binding(get: { c.isOff }, set: { c.setOff($0) }))
            }
            .disabled(c.mode == .system)
        }
        .opacity(c.mode == .system ? 0.55 : 1)
    }

    private var effectsModule: some View {
        Module {
            row(L("呼吸", "Breathing"), systemImage: "wind") {
                Toggle(L("呼吸", "Breathing"), isOn: Binding(get: { c.breathing }, set: { c.setBreathing($0) }))
            }
            row(L("音乐律动", "Music"), systemImage: "music.note") {
                Toggle(L("音乐律动", "Music"), isOn: Binding(get: { c.musicWanted }, set: { c.setMusic($0) }))
            }
            if let note = c.musicNote {
                Text(note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 一行：图标 + 文字，右边是开关（像控制中心里的行）
    private func row<Content: View>(_ title: String, systemImage: String, @ViewBuilder trailing: () -> Content) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            trailing()
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }
}

/// 控制中心风格的圆角模块
private struct Module<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
