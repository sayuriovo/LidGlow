import SwiftUI
import LidGlowKit

/// App 的设置窗口：左侧边栏 + 右侧分组表单，样式参考 macOS「系统设置」。
struct SettingsView: View {
    @EnvironmentObject private var c: LightController
    @State private var page: SettingsPage? = .general

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: $page) { p in
                Label { Text(p.title) } icon: { IconBadge(symbol: p.symbol, tint: p.tint) }
                    .padding(.vertical, 2)
                    .tag(p)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 190, max: 220)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch page ?? .general {
                case .general: GeneralPage()
                case .effects: EffectsPage()
                case .reminders: RemindersPage()
                case .automation: AutomationPage()
                case .agents: AgentsPage()
                case .about: AboutPage()
                }
            }
            .navigationTitle((page ?? .general).title)
        }
        .frame(minWidth: 740, idealWidth: 780, minHeight: 560, idealHeight: 620)
        .onAppear { c.refresh() }
    }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, effects, reminders, automation, agents, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("通用", "General")
        case .effects: return L("灯效", "Effects")
        case .reminders: return L("提醒", "Reminders")
        case .automation: return L("自动化", "Automation")
        case .agents: return L("AI 助手", "AI assistants")
        case .about: return L("关于", "About")
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .effects: return "sun.max.fill"
        case .reminders: return "bell.badge.fill"
        case .automation: return "bolt.fill"
        case .agents: return "sparkles"
        case .about: return "info"
        }
    }
    var tint: Color {
        switch self {
        case .general: return Color(nsColor: .systemGray)
        case .effects: return Color(nsColor: .systemYellow)
        case .reminders: return Color(nsColor: .systemRed)
        case .automation: return Color(nsColor: .systemIndigo)
        case .agents: return Color(nsColor: .systemOrange)
        case .about: return Color(nsColor: .systemBlue)
        }
    }
}

// MARK: - 通用

private struct GeneralPage: View {
    @EnvironmentObject private var c: LightController

    var body: some View {
        Form {
            Section { LightLanguage() }

            Section {
                HStack(spacing: 12) {
                    ChoiceCard(symbol: "laptopcomputer", title: L("跟随系统", "Follow system"),
                               detail: L("logo 按屏幕亮度和环境光自动调节。", "The logo adjusts with screen brightness and ambient light."),
                               selected: c.mode == .system) { c.setMode(.system) }
                    ChoiceCard(symbol: "slider.horizontal.3", title: L("由程序控制", "App-controlled"),
                               detail: L("固定在「灯效」里设定的亮度（或关灯），由系统保存，退出 App 或重启后依然有效。", "Stays at the brightness set in Effects (or off). Saved by the system, so it survives quitting and restarting."),
                               selected: c.mode == .program) { c.setMode(.program) }
                }
                .padding(.vertical, 4)
            } header: {
                Text(L("底色", "Base"))
            }

            Section {
                Toggle(L("登录时自动打开 LidGlow", "Open LidGlow at login"), isOn: Binding(get: { c.launchAtLogin }, set: { c.setLaunchAtLogin($0) }))
                if let note = c.launchAtLoginNote { Footnote(note) }
            } header: {
                Text(L("启动", "Startup"))
            } footer: {
                Footnote(L("提醒和动态灯效需要 App 一直运行；只用固定亮度或关灯的话不需要。", "Reminders and animated effects need LidGlow running. Fixed brightness and off do not."))
            }

            Section {
                HStack {
                    Button(L("退出并恢复跟随系统", "Quit and follow system")) { c.quit(restoreSystem: true) }
                    Spacer()
                    Button(L("卸载 LidGlow…", "Uninstall LidGlow…"), role: .destructive) { c.uninstall() }
                }
            } header: {
                Text(L("退出与卸载", "Quit and uninstall"))
            } footer: {
                Footnote(L("卸载会先把系统设置恢复原样、移除 Claude Code / Codex hooks、关闭开机自启，全部成功后才把 App 移到废纸篓。直接把 App 拖进废纸篓不会自动恢复这些设置。", "Uninstalling first restores the system settings, removes the Claude Code / Codex hooks and turns off launch at login, and only then moves the app to the Trash. Dragging the app to the Trash does not undo these settings."))
            }
        }
        .formStyle(.grouped)
    }
}

/// 三层灯语的说明
private struct LightLanguage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L("提醒：明亮、有节奏，重复到你碰一下电脑", "Reminders: bright and rhythmic, repeat until you touch the Mac"), systemImage: "bell.fill")
            Label(L("状态：柔和、持续，事情结束就停（会议中 › AI 工作中 › 音乐 › 呼吸）", "States: soft and continuous, stop when done (meeting › AI working › music › breathing)"), systemImage: "circle.dashed")
            Label(L("底色：什么都没发生时，跟随系统或由程序控制", "Base: when nothing is happening, follow system or app-controlled"), systemImage: "sun.max")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// 底色的二选一卡片
private struct ChoiceCard: View {
    let symbol: String
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol).font(.title3).foregroundStyle(selected ? Color.accentColor : .secondary)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
                }
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.08) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 灯效（平时想调的：亮度、呼吸、音乐）

private struct EffectsPage: View {
    @EnvironmentObject private var c: LightController

    var body: some View {
        Form {
            Section {
                LabeledContent(L("亮度", "Brightness")) {
                    HStack {
                        Slider(value: Binding(get: { c.brightness }, set: { c.dragBrightness($0) }), in: 0.01...1,
                               onEditingChanged: { if !$0 { c.commitBrightness() } })
                            .frame(minWidth: 200)
                        Text("\(Int(c.brightness * 100))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                }
                .disabled(c.mode != .program || c.isOff)
                Toggle(L("关灯", "Off"), isOn: Binding(get: { c.isOff }, set: { c.setOff($0) }))
                    .disabled(c.mode != .program)
            } header: {
                SectionTitle(symbol: "sun.max.fill", tint: Color(nsColor: .systemYellow), title: L("亮度", "Brightness"))
            } footer: {
                Footnote(c.mode == .program ? L("logo 平时固定在这个亮度。", "The logo stays at this brightness.") : L("底色是「跟随系统」时由系统决定亮度。想自己定亮度，到「通用」里选「由程序控制」。", "With the base set to Follow system, macOS decides the brightness. To set it yourself, choose App-controlled in General."))
            }

            Section {
                Toggle(L("呼吸", "Breathing"), isOn: Binding(get: { c.breathing }, set: { c.setBreathing($0) }))
                LabeledSlider(title: L("速度", "Speed"), value: $c.breathePerMinute, range: 3...30, format: { L("\(Int($0)) 次/分", "\(Int($0))/min") })
                LabeledSlider(title: L("最亮", "Brightest"), value: $c.breatheMax, range: 0.05...1, format: { "\(Int($0 * 100))%" })
            } header: {
                SectionTitle(symbol: "wind", tint: Color(nsColor: .systemTeal), title: L("呼吸", "Breathing"))
            } footer: {
                Footnote(L("从全暗慢慢亮到最亮，再暗下去。", "Slowly from fully dark to brightest and back."))
            }

            Section {
                Toggle(L("音乐律动", "Music"), isOn: Binding(get: { c.musicWanted }, set: { c.setMusic($0) }))
                if let note = c.musicNote {
                    Footnote(note)
                    Button(L("打开「屏幕与系统录音」设置", "Open Screen & System Audio Recording settings")) { c.openScreenRecordingSettings() }
                }
                LabeledSlider(title: L("鼓点强度", "Beat strength"), value: $c.musicSensitivity, range: 0...1, format: { "\(Int($0 * 100))%" })
                LabeledSlider(title: L("最亮", "Brightest"), value: $c.musicMax, range: 0.1...1, format: { "\(Int($0 * 100))%" })
                LabeledSlider(title: L("最暗", "Dimmest"), value: $c.musicMin, range: 0...0.5, format: { String(format: "%.0f%%", $0 * 100) })
            } header: {
                SectionTitle(symbol: "music.note", tint: Color(nsColor: .systemPink), title: L("音乐律动", "Music"))
            } footer: {
                Footnote(L("logo 跟着电脑正在播放的声音的低音起伏。读取的是系统输出的声音，不用麦克风、不保存，需要「屏幕与系统录音」权限。音乐律动比呼吸优先；开会和 AI 工作时会暂时盖过这里的灯效。", "The logo follows the bass of whatever your Mac is playing. It reads system audio output, never the microphone, and saves nothing. Needs Screen & System Audio Recording permission. Music takes priority over breathing; meetings and AI work temporarily override it."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 提醒

private struct RemindersPage: View {
    @EnvironmentObject private var c: LightController
    @State private var customExpanded = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $c.agentShowAttention) {
                    RowText(title: L("AI 助手需要你批准或回复", "AI assistant needs your approval or reply"), detail: L("显示「需要你」", "Shows “Needs you”"))
                }
                Toggle(isOn: $c.agentShowDone) {
                    RowText(title: L("AI 助手这一轮做完", "AI assistant finished a turn"), detail: L("显示「完成了」", "Shows “Finished”"))
                }
            } header: {
                Text(L("提醒来源", "Sources"))
            } footer: {
                Footnote(L("需要先在「AI 助手」里连接 Claude Code 或 Codex。", "Connect Claude Code or Codex in AI assistants first."))
            }

            Section {
                Toggle(isOn: $c.watchEnabled) {
                    RowText(title: L("视频导出 / 渲染完成提醒", "Video export / render finished"),
                            detail: L("盯着你选的输出文件夹，有新的视频或音频文件导出完毕，logo 就显示「完成了」，不用一直守着进度条。", "Watches the output folders you choose. When a new video or audio file finishes exporting, the logo shows “Finished”, so you don’t have to watch the progress bar."))
                }
                ForEach(c.watchFolders, id: \.self) { path in
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                        Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { c.removeWatchFolder(path) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                    .disabled(!c.watchEnabled)
                }
                HStack {
                    Button(L("添加输出文件夹…", "Add output folder…")) { c.addWatchFolders() }
                    Spacer()
                    if let f = c.lastFinishedFile { Text(L("最近完成：\(f)", "Last finished: \(f)")).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                .disabled(!c.watchEnabled)
                LabeledContent(L("文件类型", "File types")) {
                    TextField("", text: $c.watchExtensions).multilineTextAlignment(.trailing)
                }
                .disabled(!c.watchEnabled)
            } header: {
                Text(L("导出完成", "Export finished"))
            } footer: {
                Footnote(L("适用于把成品输出到文件夹的软件，例如 Final Cut Pro、Premiere Pro、DaVinci Resolve、After Effects、剪映、HandBrake、Blender、Logic Pro。文件出现后 5 秒内大小不再变化，就算导出完成。", "Works with any app that writes its output to a folder, such as Final Cut Pro, Premiere Pro, DaVinci Resolve, After Effects, CapCut, HandBrake, Blender and Logic Pro. A file counts as finished once its size stops changing for 5 seconds."))
            }

            Section {
                Toggle(L("没处理时重复提醒", "Repeat until handled"), isOn: $c.repeatReminders)
                Picker(L("提醒持续到", "Remind until"), selection: $c.reminderStop) {
                    Text(L("键盘或触摸板有操作", "Keyboard or trackpad is used")).tag(LightController.ReminderStop.input)
                    Text(L("打开菜单栏面板（最多 10 分钟）", "Menu bar panel is opened (max 10 min)")).tag(LightController.ReminderStop.panel)
                }
                .disabled(!c.repeatReminders)
                LabeledSlider(title: L("「需要你」每隔", "Repeat “Needs you” every"), value: $c.needYouInterval, range: 1.5...15,
                              format: { String(format: L("%.1f 秒", "%.1f s"), $0) })
                    .disabled(!c.repeatReminders)
                LabeledSlider(title: L("「完成了」每隔", "Repeat “Finished” every"), value: $c.finishedInterval, range: 2...60,
                              format: { L("\(Int($0.rounded())) 秒", "\(Int($0.rounded())) s") })
                    .disabled(!c.repeatReminders)
                LabeledSlider(title: L("确认后熄灭", "Dark after acknowledging"), value: $c.ackDarkSeconds, range: 0...30,
                              format: { $0 < 0.5 ? L("不熄灭", "Don’t go dark") : L("\(Int($0.rounded())) 秒", "\(Int($0.rounded())) s") })
            } header: {
                Text(L("规则", "Rules"))
            } footer: {
                Footnote(L("碰一下电脑就算看到了：logo 先熄灭一会儿作为回应，再回到平时的状态。App 只知道\"距离上次操作过了几秒\"，不知道你按了什么。开会时提醒先排队，会后再显示。", "Touching the Mac counts as seen: the logo goes dark for a moment as an acknowledgement, then returns to normal. LidGlow only knows how many seconds have passed since your last input, not what you pressed. During a meeting, reminders wait until it ends."))
            }

            Section {
                ReminderTester()
            } header: {
                Text(L("测试", "Test"))
            } footer: {
                Footnote(L("左边的方块会在屏幕上演示，同时 logo 也会真的亮起。碰一下电脑就会停。", "The square on the left demonstrates on screen while the real logo lights up too. Touch the Mac to stop."))
            }

            Section {
                DisclosureGroup(isExpanded: $customExpanded) {
                    if let path = c.bundledLogoctl {
                        CommandRow(command: "'\(path)' trigger alert")
                        CommandRow(command: "'\(path)' trigger pulse 3")
                        Footnote(L("alert：显示「完成了」提醒（会重复）；pulse n：短促脉冲 n 下（只一次）。可以加在长时间运行的命令后面，或者在快捷指令、自动化脚本里调用。", "alert: shows a “Finished” reminder (repeats); pulse n: n short pulses (once). Append it to a long-running command, or call it from Shortcuts or automation scripts."))
                    } else {
                        Footnote(L("用 scripts/build-app.sh 打包后，这里会显示 App 内置命令行工具的路径。", "After building with scripts/build-app.sh, the path to the bundled command-line tool appears here."))
                    }
                } label: {
                    RowText(title: L("脚本触发", "Script triggers"), detail: L("用命令让 logo 提醒你，适合编译、下载、批处理等任务", "Let a command remind you, for builds, downloads, batch jobs and more"))
                }
            } header: {
                Text(L("自定义", "Custom"))
            }
        }
        .formStyle(.grouped)
    }
}

/// 提醒测试：屏幕上的方块演示 + 让真的 logo 亮起
private struct ReminderTester: View {
    @EnvironmentObject private var c: LightController
    @State private var demo: LightController.Reminder?
    @State private var demoStart = Date()

    var body: some View {
        HStack(spacing: 16) {
            TimelineView(.animation) { ctx in
                let level = demoLevel(at: ctx.date)
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.75))
                    // 不用苹果 logo 图形（商标）：用一个发光的圆点代表 logo 灯
                    Circle()
                        .fill(.white.opacity(0.1 + 0.9 * Curves.perceivedLightness(level)))
                        .frame(width: 24, height: 24)
                        .shadow(color: .white.opacity(0.6 * Curves.perceivedLightness(level)), radius: 8)
                }
                .frame(width: 64, height: 64)
            }
            VStack(alignment: .leading, spacing: 8) {
                TestButton(symbol: "hand.raised.fill", tint: Color(nsColor: .systemOrange),
                           title: L("需要你", "Needs you"), detail: String(format: L("两下短促的柔和脉冲，每 %.1f 秒一次", "Two short soft pulses, every %.1f s"), c.interval(for: .needYou))) { start(.needYou) }
                TestButton(symbol: "checkmark.circle.fill", tint: Color(nsColor: .systemGreen),
                           title: L("完成了", "Finished"), detail: L("一次缓慢明亮的亮起，每 \(Int(c.interval(for: .finished).rounded())) 秒一次", "One slow bright swell, every \(Int(c.interval(for: .finished).rounded())) s")) { start(.finished) }
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private func start(_ kind: LightController.Reminder) {
        demo = kind
        demoStart = Date()
        c.demo(kind)
    }

    /// 和真实灯效同样的曲线，按提醒间隔重复，最多演示 3 次
    private func demoLevel(at date: Date) -> Double {
        guard let d = demo else { return 0.15 }
        let t = date.timeIntervalSince(demoStart)
        let iv = c.interval(for: d)
        if t > iv * 3 { DispatchQueue.main.async { demo = nil }; return 0.15 }
        var elapsed = t.truncatingRemainder(dividingBy: iv)
        for g in d.pattern {
            if elapsed < g.duration {
                let base = 0.15
                return base + (g.peak - base) * pow(sin(Double.pi * elapsed / g.duration), 2)
            }
            elapsed -= g.duration
        }
        return 0.15
    }
}

private struct TestButton: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, tint: tint, size: 22)
            RowText(title: title, detail: detail)
            Spacer()
            Button(L("试一下", "Try it"), action: action)
        }
    }
}

// MARK: - 自动化（满足条件时自动发生的）

private struct AutomationPage: View {
    @EnvironmentObject private var c: LightController

    var body: some View {
        Form {
            Section {
                Toggle(L("开会时点亮 logo", "Light the logo during meetings"), isOn: $c.meetingEnabled)
                Toggle(L("麦克风在用时也算开会", "Count the microphone too"), isOn: $c.meetingIncludesMic).disabled(!c.meetingEnabled)
                LabeledSlider(title: L("亮度", "Brightness"), value: $c.meetingBrightness, range: 0.1...1, format: { "\(Int($0 * 100))%" })
                    .disabled(!c.meetingEnabled)
            } header: {
                SectionTitle(symbol: "video.fill", tint: Color(nsColor: .systemRed), title: L("会议指示灯", "Meeting light"))
            } footer: {
                Footnote(L("摄像头（以及麦克风）在用时常亮，每 6 秒轻轻\"眨\"一下，和平时的常亮区分开，让身边的人知道你在开会；优先级最高。只检测\"是否在用\"，不读取画面和声音，不需要任何权限。", "Stays on while the camera (and optionally the microphone) is in use, with a gentle blink every 6 s so it differs from normal steady light, letting people around you know you’re in a meeting. Highest priority. Only checks whether they are in use; never reads video or audio, and needs no permission."))
            }

            Section {
                Toggle(L("夜间自动关灯", "Turn off at night"), isOn: $c.nightEnabled)
                DatePicker(L("开始", "Start"), selection: minutesBinding(\.nightStart), displayedComponents: .hourAndMinute)
                    .disabled(!c.nightEnabled)
                DatePicker(L("结束", "End"), selection: minutesBinding(\.nightEnd), displayedComponents: .hourAndMinute)
                    .disabled(!c.nightEnabled)
                Toggle(L("夜间不显示任何提醒和灯效", "No reminders or effects at night"), isOn: $c.nightQuietEffects).disabled(!c.nightEnabled)
                if c.nightActive { Footnote(L("现在是夜间时段，logo 已关闭。", "It’s night hours now; the logo is off.")) }
            } header: {
                SectionTitle(symbol: "moon.zzz.fill", tint: Color(nsColor: .systemIndigo), title: L("夜间时段", "Night hours"))
            } footer: {
                Footnote(L("到时间自动关灯（由系统维持），结束时恢复成之前的状态。夜间你手动改了设置的话，今晚就不再自动干预。", "Turns the light off on schedule (held by the system) and restores the previous state at the end. If you change settings manually during the night, LidGlow leaves it alone until the next night."))
            }

            Section {
                Toggle(L("合盖时也显示提醒和灯效", "Show reminders and effects with the lid closed"), isOn: $c.lidEffects)
                if c.lidClosed { Footnote(L("现在盖子是合上的。", "The lid is closed now.")) }
            } header: {
                SectionTitle(symbol: "laptopcomputer", tint: Color(nsColor: .systemGray), title: L("合盖使用", "Lid closed"))
            } footer: {
                Footnote(L("合上盖子接外接显示器时（需要同时接着电源和外接键盘或鼠标，否则会睡眠），系统会关掉 logo；打开后，提醒和灯效仍会点亮合上的盖子上的 logo，结束后再关掉。", "When the lid is closed on an external display (macOS also needs power and an external keyboard or mouse, otherwise it sleeps), the system turns the logo off. With this on, reminders and effects still light the logo on the closed lid, then turn it off again."))
            }
        }
        .formStyle(.grouped)
    }

    /// 把"从 0 点算起的分钟数"转成时间选择器用的 Date
    private func minutesBinding(_ key: ReferenceWritableKeyPath<LightController, Int>) -> Binding<Date> {
        Binding(
            get: {
                let m = c[keyPath: key]
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                c[keyPath: key] = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            }
        )
    }
}

// MARK: - AI 助手

private struct AgentsPage: View {
    @EnvironmentObject private var c: LightController

    var body: some View {
        Form {
            Section {
                Toggle(L("AI 工作时显示轻呼吸", "Light breathing while the AI works"), isOn: $c.agentShowWorking)
                LabeledSlider(title: L("速度", "Speed"), value: $c.agentPerMinute, range: 3...20, format: { L("\(Int($0)) 次/分", "\(Int($0))/min") })
                    .disabled(!c.agentShowWorking)
            } header: {
                SectionTitle(symbol: "sparkles", tint: Color(nsColor: .systemPurple), title: L("AI 工作中", "AI working"))
            } footer: {
                Footnote(L("AI 在干活时 logo 轻轻呼吸（不会全暗，和普通呼吸区分开）。等你处理、做完的提醒在「提醒」里设置。", "While the AI works, the logo breathes lightly (never fully dark, unlike normal breathing). Needs-you and finished reminders are set in Reminders."))
            }

            ForEach(LightController.agents, id: \.name) { agent in
                Section {
                    Toggle(L("连接 \(agent.name)", "Connect \(agent.name)"), isOn: Binding(
                        get: { c.agentInstalled[agent.name] ?? false },
                        set: { c.setAgentHooks(agent, $0) }))
                    if let note = c.agentNotes[agent.name] {
                        Footnote(note).textSelection(.enabled)
                    }
                    ForEach(agent.events, id: \.event) { e in
                        LabeledContent(e.event) { Text(e.explanation).font(.caption).foregroundStyle(.secondary) }
                    }
                } header: {
                    HStack {
                        Text(agent.name)
                        Spacer()
                        Button(L("备份文件夹", "Backup folder")) { c.revealBackups(agent) }.buttonStyle(.link).font(.caption)
                    }
                } footer: {
                    Footnote(L("连接后会在 ", "Connecting adds hooks to ") + agent.settingsURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
                             + L(" 里添加 hooks（修改前自动备份），断开时只移除 LidGlow 添加的部分。", " (backed up first). Disconnecting removes only the parts LidGlow added."))
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 关于

private struct AboutPage: View {
    @EnvironmentObject private var c: LightController
    @State private var languageChanged = false

    var body: some View {
        Form {
            Section {
                LabeledContent(L("版本", "Version"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? L("开发版", "Development build"))
            }
            Section {
                Picker(L("语言", "Language"), selection: Binding(
                    get: { UserDefaults.standard.string(forKey: "LidGlowLanguage") ?? "system" },
                    set: { v in
                        if v == "system" { UserDefaults.standard.removeObject(forKey: "LidGlowLanguage") }
                        else { UserDefaults.standard.set(v, forKey: "LidGlowLanguage") }
                        languageChanged = true
                    })) {
                    Text(L("跟随系统", "System")).tag("system")
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                }
                if languageChanged {
                    Footnote(L("重新打开 LidGlow 后生效。", "Takes effect after you reopen LidGlow."))
                }
            }
            Section {
                Toggle(L("记录调试日志", "Record debug log"), isOn: $c.debugLogging)
                Button(L("在 Finder 中显示日志", "Show log in Finder")) { c.revealDebugLog() }
            } header: {
                Text(L("排查问题", "Troubleshooting"))
            } footer: {
                Footnote(L("灯效不对劲时打开，日志会记录每次灯效开始、结束和收到的提醒，保存在 ~/Library/Logs/LidGlow.log（超过 1 MB 自动清空）。反馈问题时可以附上它。", "Turn this on when effects misbehave. The log records every effect start and stop and every reminder received, saved at ~/Library/Logs/LidGlow.log (cleared above 1 MB). Attach it when reporting a problem."))
            }
            Section(L("免责声明", "Disclaimer")) {
                Footnote(L("""
                LidGlow 是非官方工具，与 Apple 无关。它使用 macOS 未公开的接口来控制 logo 灯，并会修改系统 CoreBrightness 保存的 logo 亮度设置（修改前自动备份，可随时恢复）。系统更新后可能失效或行为异常。使用风险自负。

                如果 logo 表现异常：在「通用」里选择「跟随系统」，或运行 scripts/restore.sh，再调一下屏幕亮度。
                """, """
                LidGlow is an unofficial tool, not affiliated with Apple. It uses undocumented macOS interfaces to control the logo light and modifies the logo brightness settings stored by CoreBrightness (backed up first and restorable at any time). It may break or misbehave after a macOS update. Use at your own risk.

                If the logo misbehaves: choose Follow system in General, or run scripts/restore.sh, then nudge the screen brightness.
                """))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 通用组件

/// 系统设置风格的图标块：纯色圆角方块 + 白色图标
struct IconBadge: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// 分组标题：小图标块 + 标题
private struct SectionTitle: View {
    let symbol: String
    let tint: Color
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            IconBadge(symbol: symbol, tint: tint, size: 18)
            Text(title)
        }
    }
}

/// 标题 + 一行小字说明
private struct RowText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range).frame(minWidth: 200)
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
            }
        }
    }
}

private struct CommandRow: View {
    let command: String

    var body: some View {
        HStack {
            Text(command)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(2)
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help(L("复制", "Copy"))
        }
    }
}

extension Text {
    func settingsFootnote() -> some View {
        self.font(.caption).foregroundStyle(.secondary)
    }
}
