import AppKit
import Combine
import LidGlowKit
import ServiceManagement

/// 菜单栏 App 的"大脑"：持有 LogoLight，处理所有操作，并用一个统一的渲染循环驱动灯效。
///
/// 灯效优先级（同一时间只有一个在控制灯）：
///   闪烁（外部触发 / Claude 需要处理）> 音乐律动 > 呼吸（手动或 Claude 工作中）> 静止
@MainActor
final class LightController: ObservableObject {
    enum Mode: String, CaseIterable {
        case system    // 跟随系统
        case program   // 由程序控制
    }

    // MARK: 状态（界面会显示）

    @Published private(set) var mode: Mode = .system
    /// 由程序控制时的亮度（0 到 1）
    @Published private(set) var brightness: Double = 0.3
    @Published private(set) var isOff = false
    @Published private(set) var breathing = false
    @Published private(set) var agentWorking = false
    @Published private(set) var musicOn = false
    @Published private(set) var animationPaused = false
    @Published private(set) var appliedNits: Double?
    @Published var errorText: String?
    @Published private(set) var available = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginNote: String?
    /// 已安装 hooks 的 AI 助手（按名字），以及每个助手的提示信息
    @Published private(set) var agentInstalled: [String: Bool] = [:]
    @Published private(set) var agentNotes: [String: String] = [:]
    @Published private(set) var musicNote: String?

    // MARK: 设置（自动保存）

    @Published var breathePerMinute: Double { didSet { save("breathePerMinute", breathePerMinute) } }
    @Published var breatheMax: Double { didSet { save("breatheMax", breatheMax) } }
    @Published var agentPerMinute: Double { didSet { save("agentPerMinute", agentPerMinute) } }
    @Published var musicSensitivity: Double { didSet { save("musicSensitivity", musicSensitivity) } }
    @Published var musicMax: Double { didSet { save("musicMax", musicMax) } }
    @Published var musicMin: Double { didSet { save("musicMin", musicMin) } }

    // MARK: 自动化（会议指示灯 / 导出完成提醒 / 夜间时段）

    @Published var meetingEnabled: Bool { didSet { defaults.set(meetingEnabled, forKey: "meetingEnabled"); updateMeetingMonitor() } }
    @Published var meetingIncludesMic: Bool { didSet { defaults.set(meetingIncludesMic, forKey: "meetingIncludesMic") } }
    @Published var meetingBrightness: Double { didSet { save("meetingBrightness", meetingBrightness) } }
    @Published private(set) var meetingActive = false
    private var meetingTimer: DispatchSourceTimer?

    @Published var watchEnabled: Bool { didSet { defaults.set(watchEnabled, forKey: "watchEnabled"); restartWatcher() } }
    @Published var watchFolders: [String] { didSet { defaults.set(watchFolders, forKey: "watchFolders"); restartWatcher() } }
    @Published var watchExtensions: String { didSet { defaults.set(watchExtensions, forKey: "watchExtensions"); restartWatcher() } }
    @Published private(set) var lastFinishedFile: String?
    private let folderWatcher = FolderWatcher()

    @Published var nightEnabled: Bool { didSet { defaults.set(nightEnabled, forKey: "nightEnabled"); evaluateNight() } }
    /// 夜间开始 / 结束时间（从 0 点算起的分钟数）
    @Published var nightStart: Int { didSet { defaults.set(nightStart, forKey: "nightStart"); evaluateNight() } }
    @Published var nightEnd: Int { didSet { defaults.set(nightEnd, forKey: "nightEnd"); evaluateNight() } }
    /// 夜间时段里也不做任何灯效和提醒
    @Published var nightQuietEffects: Bool { didSet { defaults.set(nightQuietEffects, forKey: "nightQuietEffects") } }
    @Published private(set) var nightActive = false
    private var nightTimer: DispatchSourceTimer?

    /// 盖子是否合上（接外接显示器时可以合盖使用）
    @Published private(set) var lidClosed = false
    /// 合盖时也显示提醒和灯效（DEVLOG 测试 9：合盖后硬件仍然可以点亮）
    @Published var lidEffects: Bool { didSet { defaults.set(lidEffects, forKey: "lidEffects"); updateRenderer() } }
    private var lidTimer: DispatchSourceTimer?

    // MARK: 内部

    private var light: LogoLight?
    private let defaults = UserDefaults.standard
    private var commitWork: DispatchWorkItem?
    private var renderTimer: DispatchSourceTimer?
    private var lastTickNanos: UInt64 = 0
    private var breathePhase: Double = 0
    private var meetingClock: Double = 0
    /// 待播放的闪烁步骤：(亮度, 持续秒数)
    /// 跟随系统模式下，灯效开始前的亮度，灯效结束后写回
    private var preAnimationFraction: Double?
    private var screenAsleep = false
    private var sessionInactive = false
    private var observers: [NSObjectProtocol] = []
    private let music = MusicCapture()
    private var musicEnvelope: Double = 0
    private var musicPeak: Double = 0.02

    init() {
        breathePerMinute = defaults.object(forKey: "breathePerMinute") as? Double ?? 10
        breatheMax = defaults.object(forKey: "breatheMax") as? Double ?? 0.5
        agentPerMinute = defaults.object(forKey: "agentPerMinute") as? Double ?? 6
        // 默认值来自用户实测（2026-12-01）：鼓点强度 50%、最亮 70%、最暗 2%
        musicSensitivity = defaults.object(forKey: "musicSensitivity") as? Double ?? 0.5
        musicMax = defaults.object(forKey: "musicMax") as? Double ?? 0.7
        musicMin = defaults.object(forKey: "musicMin") as? Double ?? 0.02
        repeatReminders = defaults.object(forKey: "repeatReminders") as? Bool ?? true
        needYouInterval = defaults.object(forKey: "needYouInterval") as? Double ?? Reminder.needYou.defaultInterval
        finishedInterval = defaults.object(forKey: "finishedInterval") as? Double ?? Reminder.finished.defaultInterval
        reminderStop = ReminderStop(rawValue: defaults.string(forKey: "reminderStop") ?? "") ?? .input
        agentShowWorking = defaults.object(forKey: "agentShowWorking") as? Bool ?? true
        ackDarkSeconds = defaults.object(forKey: "ackDarkSeconds") as? Double ?? 5
        agentShowAttention = defaults.object(forKey: "agentShowAttention") as? Bool ?? true
        agentShowDone = defaults.object(forKey: "agentShowDone") as? Bool ?? true
        meetingEnabled = defaults.bool(forKey: "meetingEnabled")
        meetingIncludesMic = defaults.object(forKey: "meetingIncludesMic") as? Bool ?? true
        meetingBrightness = defaults.object(forKey: "meetingBrightness") as? Double ?? 0.6
        watchEnabled = defaults.bool(forKey: "watchEnabled")
        watchFolders = defaults.stringArray(forKey: "watchFolders") ?? []
        watchExtensions = defaults.string(forKey: "watchExtensions") ?? "mp4, mov, m4v, mkv, mxf, webm, avi, wav, aif, aiff"
        nightEnabled = defaults.bool(forKey: "nightEnabled")
        nightStart = defaults.object(forKey: "nightStart") as? Int ?? 23 * 60
        nightEnd = defaults.object(forKey: "nightEnd") as? Int ?? 7 * 60
        nightQuietEffects = defaults.object(forKey: "nightQuietEffects") as? Bool ?? true
        lidEffects = defaults.object(forKey: "lidEffects") as? Bool ?? true

        do {
            light = try LogoLight()
            available = true
        } catch {
            errorText = "\(error)"
        }
        recoverLeftoverFreeze()
        // 从上次保存的状态恢复界面（"由程序控制"重启后依然有效）
        let s = ControlStore.load()
        if s.controlled {
            mode = .program
            isOff = s.mode == "off"
            if let f = s.fraction { brightness = f }
        } else if let f = light?.state?.fraction {
            brightness = f
        }
        observeSystemEvents()
        observeTriggers()
        refresh()
        startAutomation()
        // 上次开着音乐律动的话，有权限就自动恢复（不主动弹权限请求）
        if defaults.bool(forKey: "musicWanted") {
            musicWanted = true
            startMusicIfPermitted(requestIfNeeded: false)
        }
    }

    private func save(_ key: String, _ value: Double) { defaults.set(value, forKey: key) }

    // MARK: 显示

    /// 菜单栏图标：显示现在最重要的那件事（提醒 > 状态 > 安静 > 底色）
    var menuIcon: String {
        switch reminder {
        case .needYou: return "hand.raised.fill"
        case .finished: return "checkmark.circle.fill"
        case nil: break
        }
        if meetingActive { return "video.fill" }
        if agentWorking && agentShowWorking { return "sparkles" }
        if musicOn { return "music.note" }
        if breathing { return "wind" }
        if nightActive { return "moon.zzz" }
        switch mode {
        case .system: return "laptopcomputer"
        case .program: return isOff ? "moon" : "sun.max"
        }
    }

    // MARK: 设置窗口「概览」用

    private var idlePreviewLevel: Double = 0
    private var idlePreviewTime: UInt64 = 0

    /// logo 此刻的亮度（0 到 1），给设置窗口的实时预览用。
    /// 灯效运行时直接用渲染循环算出的值；没在运行时每 0.5 秒读一次寄存器。不触发界面刷新。
    var previewLevel: Double {
        if renderTimer != nil { return lastOutput }
        let now = DispatchTime.now().uptimeNanoseconds
        if now - idlePreviewTime > 500_000_000 {
            idlePreviewTime = now
            if lidClosed { idlePreviewLevel = 0 }
            else if mode == .program && isOff { idlePreviewLevel = 0 }
            else { idlePreviewLevel = light?.state?.fraction ?? 0 }
        }
        return idlePreviewLevel
    }

    /// 一句话说明 logo 现在在做什么
    var statusSummary: (title: String, detail: String) {
        let base: String
        switch mode {
        case .system: base = L("底色：跟随系统", "Base: follow system")
        case .program: base = isOff ? L("底色：关灯", "Base: off") : L("底色：固定亮度 \(Int(brightness * 100))%", "Base: fixed brightness \(Int(brightness * 100))%")
        }
        let nits = appliedNits.map { L(" · 系统给 logo \(Int($0.rounded())) 尼特", " · system gives the logo \(Int($0.rounded())) nits") } ?? ""
        if nightActive { return (L("夜间时段 · 已关灯", "Night hours · light off"), base) }
        if lidClosed && !lidEffects { return (L("盖子已合上 · 不显示灯效", "Lid closed · no effects"), base) }
        if let r = reminder, let entry = reminders.values.first(where: { $0.kind == r }) {
            return (L("提醒 · \(r.title)", "Reminder · \(r.title)"), entry.reason)
        }
        if meetingActive { return (L("会议中 · 常亮", "In a meeting · steady"), base) }
        if agentWorking && agentShowWorking { return (L("AI 工作中 · 轻呼吸", "AI working · light breathing"), base + nits) }
        if musicOn { return (L("音乐律动", "Music"), base) }
        if breathing { return (L("呼吸", "Breathing"), base) }
        return (L("没有灯效", "No effects"), base + nits)
    }

    /// 内置的 logoctl（打包在 App 里），外部触发和 Claude hooks 用它
    var bundledLogoctl: String? {
        Bundle.main.url(forAuxiliaryExecutable: "logoctl")?.path
    }

    func refresh() {
        appliedNits = SystemControl()?.appliedNits
        launchAtLogin = SMAppService.mainApp.status == .enabled
        for agent in Self.agents { agentInstalled[agent.name] = agent.isInstalled }
    }

    // MARK: 控制方式

    func setMode(_ m: Mode) {
        guard let light, m != mode else { return }
        cancelNightForTonight()
        _ = light
        if m == .system { isOff = false }
        mode = m
        run { try applyBase() }
    }

    /// 把"底色"交给系统维持（由程序控制 → 系统固定在设定亮度；跟随系统 → 写回系统原表）。
    /// 灯效进行中时先只记下来，不动系统：系统一换目标就会渐变好几秒，和正在播的灯效抢，灯就会乱闪
    /// （DEVLOG：切换底色时"闪两下"）。等灯效结束，stopRenderer 会按这里记下的底色写入。
    private func applyBase() throws {
        guard let light else { return }
        if renderTimer != nil {
            switch mode {
            case .program:
                light.takeControl(mode: isOff ? "off" : "set", fraction: isOff ? nil : brightness)
            case .system:
                if let sf = ControlStore.load().systemFraction { preAnimationFraction = sf }
                ControlStore.clear()
            }
            return
        }
        switch mode {
        case .program:
            let r = try light.takeOver(fraction: isOff ? 0 : brightness)
            if r.method == .direct {
                errorText = L("没能通过系统维持，屏幕亮度变化时会被覆盖：", "Could not hand it to the system; screen brightness changes will override it: ") + (r.systemError.map { "\($0)" } ?? "")
            }
        case .system:
            try light.releaseControl()
        }
    }

    // MARK: 亮度

    /// 拖动滑块时：直接写入，立刻看到效果（不改系统表，避免频繁写入系统设置）
    func dragBrightness(_ v: Double) {
        brightness = v
        guard mode == .program, renderTimer == nil else { return }
        try? light?.setBrightness(v)
        scheduleCommit()
    }

    /// 松开滑块后：把最终亮度交给系统维持
    func commitBrightness() {
        commitWork?.cancel()
        guard light != nil, mode == .program, !isOff else { return }
        cancelNightForTonight()
        run { try applyBase() }
    }

    private func scheduleCommit() {
        commitWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commitBrightness() }
        commitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func setOff(_ off: Bool) {
        guard light != nil, mode == .program else { return }
        cancelNightForTonight()
        isOff = off
        run { try applyBase() }
    }

    // MARK: 灯效开关

    func setBreathing(_ on: Bool) {
        breathing = on
        updateRenderer()
    }

    /// 用户希望音乐律动开着（会记住，重新打开 App 后自动恢复）
    @Published private(set) var musicWanted = false

    /// 打开 / 关闭音乐律动。
    /// macOS 的「屏幕与系统录音」权限有个特点：刚授权时，App 必须退出重开才生效。
    /// 所以这里先检查权限：没有权限就只请求一次，并记住"想打开"，App 重开后自动启动。
    func setMusic(_ on: Bool) {
        musicWanted = on
        defaults.set(on, forKey: "musicWanted")
        if on {
            startMusicIfPermitted(requestIfNeeded: true)
        } else {
            musicNote = nil
            guard musicOn else { return }
            musicOn = false
            Task { await music.stop() }
            updateRenderer()
        }
    }

    private func startMusicIfPermitted(requestIfNeeded: Bool) {
        guard !musicOn else { return }
        let permitted = CGPreflightScreenCaptureAccess()
        debugLog("music: permission preflight = \(permitted), \(requestIfNeeded ? "will request" : "won't request")")
        guard permitted else {
            if requestIfNeeded { CGRequestScreenCaptureAccess() }
            musicNote = L("需要「屏幕与系统录音」权限：在系统设置里允许 LidGlow 后，退出并重新打开 LidGlow，音乐律动会自动开启。", "Needs Screen & System Audio Recording permission: allow LidGlow in System Settings, then quit and reopen LidGlow. Music mode will turn on by itself.")
            return
        }
        musicNote = nil
        Task {
            do {
                try await music.start()
                musicOn = true
                musicNote = nil
                debugLog(L("music: 已开始抓取系统声音", "music: started capturing system audio"))
                updateRenderer()
            } catch {
                musicOn = false
                musicNote = L("已有权限，但无法读取系统声音：\(error.localizedDescription)", "Permission granted, but system audio could not be read: \(error.localizedDescription)")
                debugLog(L("music: 启动失败 \(error)", "music: failed to start \(error)"))
            }
        }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: 灯语
    //
    // logo 只说三类话（DEVLOG「灯语」一节有完整说明）：
    //
    //   提醒  需要你  两下短促的柔和脉冲，每 2.5 秒一次        明亮、有节奏
    //         完成了  一次缓慢明亮的亮起，每 6 秒一次          重复到你碰一下电脑
    //   状态  会议中 > AI 工作中 > 音乐律动 > 呼吸             柔和、持续，事情结束就停
    //         （同时发生时只显示最靠前的一个）
    //   底色  跟随系统 / 固定亮度 / 关灯                        什么都没发生时
    //
    // 夜间时段、合盖（可选）时什么都不显示；会议中提醒先排队，会后再显示。
    // 所有切换都是淡入淡出，亮度变化都按人眼感知的明暗计算。

    /// 提醒的种类和灯效定义在核心库 LightLanguage 里（有单元测试）
    typealias Reminder = LightLanguage.Reminder

    /// 一条正在等待的提醒：种类 + 原因（显示在面板上）
    struct ReminderEntry: Equatable {
        let kind: Reminder
        let reason: String
    }

    /// 提醒持续到什么时候
    enum ReminderStop: String, CaseIterable {
        /// 键盘、触摸板或鼠标有任何操作就停（不限时）
        case input
        /// 打开菜单栏面板才停（最多 10 分钟）
        case panel
    }

    /// 正在等待的提醒，按来源分开："agent"（AI 助手）、"export"（导出完成）、"script"（脚本）
    @Published private(set) var reminders: [String: ReminderEntry] = [:]
    /// 现在显示的提醒（最紧急的那个）
    var reminder: Reminder? { reminders.values.map(\.kind).max() }

    @Published var repeatReminders: Bool {
        didSet { defaults.set(repeatReminders, forKey: "repeatReminders") }
    }
    /// 两种提醒各自多久重复一次（秒），用户可调
    @Published var needYouInterval: Double { didSet { save("needYouInterval", needYouInterval) } }
    @Published var finishedInterval: Double { didSet { save("finishedInterval", finishedInterval) } }

    func interval(for kind: Reminder) -> Double {
        kind.interval(requested: kind == .needYou ? needYouInterval : finishedInterval)
    }
    @Published var reminderStop: ReminderStop {
        didSet { defaults.set(reminderStop.rawValue, forKey: "reminderStop") }
    }
    /// AI 助手每个环节的开关
    @Published var agentShowWorking: Bool {
        didSet { defaults.set(agentShowWorking, forKey: "agentShowWorking"); updateRenderer() }
    }
    @Published var agentShowAttention: Bool { didSet { defaults.set(agentShowAttention, forKey: "agentShowAttention") } }
    @Published var agentShowDone: Bool { didSet { defaults.set(agentShowDone, forKey: "agentShowDone") } }

    /// "打开面板才停"模式下最多重复多久（避免一直亮着耗电）
    private let reminderTimeout: Double = 10 * 60
    private var reminderAge: Double = 0
    private var reminderSinceLast: Double = 0
    private var reminderInputCheck: Double = 0
    private var reminderPlayedOnce = false

    // MARK: 外部触发

    func handle(_ action: TriggerAction) {
        debugLog("trigger: \(action.wireString)")
        switch action {
        case .working:
            agentWorking = true
            clearReminder("agent")          // 你回复了 / 批准了，AI 的提醒就算处理了
        case .idle:
            agentWorking = false
            clearReminder("agent")
        case .attention:
            agentWorking = false
            if agentShowAttention { remind(.needYou, key: "agent", reason: L("AI 助手在等你批准或回复", "The AI assistant is waiting for your approval or reply")) }
        case .done:
            agentWorking = false
            if agentShowDone { remind(.finished, key: "agent", reason: L("AI 助手这一轮做完了", "The AI assistant finished this turn")) }
            else { clearReminder("agent") }
        case .alert:
            remind(.finished, key: "script", reason: L("脚本发来的提醒", "Reminder from a script"))
        case .pulse(let n):
            // 脚本要求闪 n 下：用和"需要你"一样的短促柔和脉冲，只播一次
            if !nightQuiet { glows += Array(repeating: Glow(peak: 0.9, duration: 0.35), count: n) }
        }
        updateRenderer()
    }

    /// 设置里的"试一下"
    func demo(_ kind: Reminder) {
        remind(kind, key: "script", reason: L("试一下", "Try it"))
        updateRenderer()
    }

    private func remind(_ kind: Reminder, key: String, reason: String) {
        guard !nightQuiet else { return }
        reminders[key] = ReminderEntry(kind: kind, reason: reason)
        darkHoldTotal = 0
        reminderAge = 0
        reminderSinceLast = 0
        reminderPlayedOnce = false
        // 正在播放的话先放完；没在播放就马上开始
        if glows.isEmpty, !meetingActive, let top = reminder {
            glows = top.pattern
            reminderPlayedOnce = true
        }
    }

    /// 某个来源的提醒已经处理了
    private func clearReminder(_ key: String) {
        guard reminders[key] != nil else { return }
        reminders.removeValue(forKey: key)
        if reminders.isEmpty, glows.count > 0 { glows = []; startQuickFade() }
    }

    /// 你已经看到了（打开了菜单栏面板、碰了键盘或触摸板）：所有提醒马上停。
    /// logo 先熄灭一会儿（相当于"收到了"的回应），再淡回平时的状态。
    func acknowledgeReminder() {
        let wasReminding = !reminders.isEmpty || !glows.isEmpty
        if !reminders.isEmpty { reminders = [:] }
        glows = []
        guard wasReminding, renderTimer != nil else { return }
        if ackDarkSeconds > 0 {
            darkHoldTotal = ackDarkSeconds
            darkHoldElapsed = 0
        } else {
            startQuickFade()
        }
    }

    /// 收到确认后熄灭多久（秒），0 表示不熄灭、直接淡回去
    @Published var ackDarkSeconds: Double { didSet { save("ackDarkSeconds", ackDarkSeconds) } }
    private var darkHoldTotal: Double = 0
    private var darkHoldElapsed: Double = 0
    private var darkHolding: Bool { darkHoldElapsed < darkHoldTotal }

    /// 从当前输出的亮度快速淡到底层亮度
    private func startQuickFade() {
        guard renderTimer != nil else { return }
        blendFromL = Curves.perceivedLightness(lastOutput)
        blendElapsed = 0
        blendDurationOverride = 0.3
    }

    private func darkness(dt: Double) -> Double {
        guard darkHolding else { return 0 }
        darkHoldElapsed += dt
        return LightLanguage.ackDarkness(elapsed: darkHoldElapsed, total: darkHoldTotal)
    }

    /// 每帧调用：检查有没有人碰电脑、到时间了就再提醒一次
    private func tickReminders(dt: Double) {
        guard let kind = reminder else { return }
        reminderAge += dt
        switch reminderStop {
        case .panel:
            if reminderAge > reminderTimeout { acknowledgeReminder(); return }
        case .input:
            // 如果"距离上次操作的秒数"比"提醒开始后经过的秒数"还短，说明提醒开始后有人碰过电脑。
            // 开头留 1.5 秒，避免你正好在打字时刚出现的提醒马上就被停掉。
            reminderInputCheck += dt
            if reminderInputCheck >= 0.1 {
                reminderInputCheck = 0
                if reminderAge > 1.5, SystemStatus.secondsSinceLastInput < reminderAge - 1.5 {
                    acknowledgeReminder()
                    return
                }
            }
        }
        guard glows.isEmpty else { return }
        if reminderPlayedOnce && !repeatReminders { reminders = [:]; return }
        reminderSinceLast += dt
        if !reminderPlayedOnce || reminderSinceLast >= interval(for: kind) - kind.patternDuration {
            glows = kind.pattern
            reminderSinceLast = 0
            reminderPlayedOnce = true
        }
    }

    // MARK: 调试（事件日志 + 调试命令）

    private static let debugLogURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/LidGlow.log")

    /// 是否记录调试日志（设置 › 关于，默认关闭）
    @Published var debugLogging: Bool = UserDefaults.standard.bool(forKey: "debugLogging") {
        didSet { defaults.set(debugLogging, forKey: "debugLogging") }
    }

    func revealDebugLog() {
        if !FileManager.default.fileExists(atPath: Self.debugLogURL.path) { debugLog(L("（日志文件已创建）", "(log file created)")) }
        NSWorkspace.shared.activateFileViewerSelecting([Self.debugLogURL])
    }

    /// 记一行事件日志（~/Library/Logs/LidGlow.log），用来排查灯效问题。只在打开「记录调试日志」时写。
    func debugLog(_ message: String) {
        guard debugLogging else { return }
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
        let line = "\(f.string(from: Date())) \(message)\n"
        let url = Self.debugLogURL
        if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
            try? FileManager.default.removeItem(at: url)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 调试命令（通过分布式通知 app.lidglow.debug 发来），方便自动化测试界面上的操作
    private func handleDebug(_ cmd: String) {
        debugLog("debug: \(cmd)")
        let p = cmd.split(separator: " ").map(String.init)
        switch (p.first, p.count > 1 ? p[1] : "") {
        case ("mode", "program"): setMode(.program)
        case ("mode", "system"): setMode(.system)
        case ("breathe", "on"): setBreathing(true)
        case ("breathe", "off"): setBreathing(false)
        case ("off", "on"): setOff(true)
        case ("off", "off"): setOff(false)
        case ("brightness", let v): if let x = Double(v) { brightness = x; commitBrightness() }
        case ("ack", _): acknowledgeReminder()
        case ("night", "off"): nightEnabled = false
        case ("night", let start) where p.count > 2:
            // night HH:MM HH:MM —— 设置夜间时段并打开（用来模拟测试）
            func minutes(_ t: String) -> Int? {
                let hm = t.split(separator: ":").compactMap { Int($0) }
                return hm.count == 2 ? hm[0] * 60 + hm[1] : nil
            }
            if let a = minutes(start), let b = minutes(p[2]) { nightStart = a; nightEnd = b; nightEnabled = true }
        case ("night", _): evaluateNight()
        case ("music", "on"): setMusic(true)
        case ("music", "off"): setMusic(false)
        default: debugLog(L("debug: 未知命令", "debug: unknown command"))
        }
    }

    /// 打开设置窗口（菜单栏面板之外的入口，例如脚本或调试时用）
    func showSettingsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    private func observeTriggers() {
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("app.lidglow.debug"), object: nil, queue: .main
        ) { [weak self] note in
            guard let cmd = note.object as? String else { return }
            MainActor.assumeIsolated { self?.handleDebug(cmd) }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("app.lidglow.showSettings"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.showSettingsWindow() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: TriggerChannel.notificationName, object: nil, queue: .main
        ) { [weak self] note in
            guard let text = note.object as? String, let action = TriggerAction(text) else { return }
            MainActor.assumeIsolated { self?.handle(action) }
        })
    }

    // MARK: 渲染循环

    typealias Source = LightLanguage.Source
    typealias Glow = LightLanguage.Glow

    private var glows: [Glow] = []
    private var currentSource: Source = .steady
    private var lastOutput: Double = 0
    private var blendFromL: Double?
    private var blendElapsed: Double = 0
    private let blendDuration = 0.6
    /// 下一次淡化用的时长（用一次就清掉）
    private var blendDurationOverride: Double?

    /// AI 助手工作中，并且打开了「工作中」显示
    private var showAgentWorking: Bool { agentWorking && agentShowWorking }

    /// 不做任何灯效的时候：夜间安静时段，或者合盖且没开「合盖时也显示」
    var nightQuiet: Bool { (nightActive && nightQuietEffects) || (lidClosed && !lidEffects) }

    /// 需要持续运行的灯效
    private var needsContinuous: Bool {
        !nightQuiet && (meetingActive || showAgentWorking || musicOn || breathing || !reminders.isEmpty || darkHolding)
    }

    /// 现在应该显示的状态（优先级规则在 LightLanguage.resolveSource）
    private func currentStateSource(reminding: Bool) -> Source {
        LightLanguage.resolveSource(quiet: nightQuiet, reminding: reminding, meeting: meetingActive,
                                    agentWorking: showAgentWorking, music: musicOn, breathing: breathing)
    }

    /// 不做灯效时，灯应该停在哪里
    private var steadyFraction: Double {
        if lidClosed { return 0 }
        switch mode {
        case .program: return isOff ? 0 : brightness
        case .system: return preAnimationFraction ?? lastOutput
        }
    }

    /// 需要灯效时启动 60 帧/秒的渲染循环。停止由 tick() 在淡出完成后自己处理。
    private func updateRenderer() {
        guard renderTimer == nil, needsContinuous || !glows.isEmpty else { return }
        let current = light?.state?.fraction ?? steadyFraction
        preAnimationFraction = current
        debugLog(String(format: "renderer start: mode=%@ register=%.3f", mode.rawValue, current))
        lastOutput = current
        currentSource = .steady
        blendFromL = nil
        lastTickNanos = 0
        freezeSystemIfNeeded()
        // 用 GCD 定时器：菜单打开、拖动滑块时也不会停
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(16_666_667), leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.resume()
        renderTimer = timer
    }

    /// 立刻停止渲染循环（退出、卸载、暂停时用）
    private func stopRenderer() {
        debugLog(String(format: "renderer stop: mode=%@ steady=%.3f preAnimation=%.3f lastOutput=%.3f", mode.rawValue, steadyFraction, preAnimationFraction ?? -1, lastOutput))
        renderTimer?.cancel()
        renderTimer = nil
        if animationPaused { animationPaused = false }
        unfreezeSystem()
        restoreSteadyState()
    }

    // MARK: 灯效期间让系统暂停调整（只在"跟随系统"底色下）
    //
    // "跟随系统"时，系统会随着环境光频繁地写 logo 亮度，和我们的灯效抢，灯就会在两个亮度之间乱跳
    // （DEVLOG：AI 工作中采样到 32、34、8.4、8.5、42、43…）。
    // 所以灯效开始时，用"系统维持"把系统暂时固定在当前亮度（它就不会再来抢），灯效结束后写回系统原表。
    // 修改前会备份；App 意外退出没来得及写回的话，下次启动会自动恢复（见 init）。

    private var systemFrozen = false

    private func freezeSystemIfNeeded() {
        guard !systemFrozen, let light, let sys = SystemControl() else { return }
        let nits = sys.appliedNits ?? light.calibration.nits(forFraction: light.state?.fraction ?? 0.15)
        do {
            try sys.apply(nits: nits)
            systemFrozen = true
        } catch {
            // 冻结失败也不影响灯效，只是可能会被系统抢
            try? sys.restore()
        }
    }

    /// 灯效结束：按现在的底色把系统交回去（跟随系统 → 写回原表；由程序控制 → 固定在设定亮度）
    private func unfreezeSystem() {
        guard systemFrozen else { return }
        systemFrozen = false
        do {
            switch mode {
            case .system: try SystemControl()?.restore()
            case .program: _ = try light?.takeOver(fraction: isOff ? 0 : brightness)
            }
        } catch {
            errorText = L("写回系统设置失败，下次启动 App 时会自动重试：\(error)", "Could not restore system settings; LidGlow will retry next launch: \(error)")
        }
    }

    /// 上次 App 意外退出、灯效期间的临时冻结没来得及写回：现在补上
    private func recoverLeftoverFreeze() {
        let state = ControlStore.load()
        guard SystemControl.loadBackup() != nil else { return }
        if !state.controlled {
            try? SystemControl()?.restore()
        } else if let light, let sys = SystemControl() {
            let f = state.mode == "off" ? 0 : (state.fraction ?? 0.3)
            try? sys.apply(nits: f <= 0 ? 0 : light.calibration.nits(forFraction: f))
        }
    }

    /// 清掉所有提醒和正在播放的灯效（夜间开始、卸载时用）
    private func clearAllEffects() {
        glows = []
        if !reminders.isEmpty { reminders = [:] }
    }

    private func tick() {
        // 用单调时钟计算帧间隔，不受系统时间调整影响
        let now = DispatchTime.now().uptimeNanoseconds
        let dt = lastTickNanos == 0 ? 1.0 / 60 : min(Double(now - lastTickNanos) / 1e9, 0.1)
        lastTickNanos = now

        if shouldPause {
            if !animationPaused {
                animationPaused = true
                restoreSteadyState()
                lastOutput = steadyFraction
            }
            return
        }
        // 注意：只在值真的变化时才赋值。@Published 每次赋值都会通知界面刷新，
        // 每帧都赋值会让界面每秒重绘 60 次，主线程忙不过来就会掉帧。
        if animationPaused { animationPaused = false }

        // 1. 状态层。提醒播放或等待时，状态先停在平时的亮度：
        //    两种节奏叠在一起会互相干扰（例如"完成了"每 6 秒一次，正好和默认呼吸周期一样，看起来像锯齿）。
        let source = currentStateSource(reminding: !reminders.isEmpty || !glows.isEmpty)
        if source != currentSource {
            debugLog(String(format: "source %@ -> %@ (lastOutput=%.3f)", "\(currentSource)", "\(source)", lastOutput))
            blendFromL = Curves.perceivedLightness(lastOutput)
            blendElapsed = 0
            blendDurationOverride = nil
            if source == .agent || source == .breathe { breathePhase = breathePhaseMatching(lastOutput, for: source) }
            currentSource = source
        }
        var level: Double
        switch source {
        case .meeting: level = meetingLevel(dt: dt)
        case .agent, .breathe: level = breatheLevel(dt: dt, for: source)
        case .music: level = musicLevel(dt: dt)
        case .steady: level = steadyFraction
        }

        // 2. 交叉淡化（smoothstep 缓入缓出）
        if let fromL = blendFromL {
            blendElapsed += dt
            let t = min(1, blendElapsed / (blendDurationOverride ?? blendDuration))
            let e = t * t * (3 - 2 * t)
            level = Curves.linearFromLightness(fromL + (Curves.perceivedLightness(level) - fromL) * e)
            if t >= 1 { blendFromL = nil; blendDurationOverride = nil }
        }

        // 3. 提醒层（夜间清空；会议中先排队，不播放）
        if nightQuiet {
            clearAllEffects()
        } else if !meetingActive {
            tickReminders(dt: dt)
            if !glows.isEmpty {
                glows[0].elapsed += dt
                let g = glows[0]
                level = LightLanguage.glowLevel(base: level, peak: g.peak, progress: g.elapsed / g.duration)
                if g.elapsed >= g.duration { glows.removeFirst() }
            }
        }

        // 4. 确认后的熄灭期：把整体亮度压暗到 0，结束时再淡回来
        if darkHolding {
            let d = darkness(dt: dt)
            level = Curves.linearFromLightness(Curves.perceivedLightness(level) * (1 - d))
        }

        lastOutput = level
        try? light?.setBrightness(level, dynamicFrequency: true)

        // 5. 什么都没有了、淡化也完成了，就停下来，并把灯精确地写回平时的状态
        if source == .steady, blendFromL == nil, glows.isEmpty, !needsContinuous {
            stopRenderer()
        }
    }

    private func meetingLevel(dt: Double) -> Double {
        meetingClock = (meetingClock + dt).truncatingRemainder(dividingBy: 6)
        return LightLanguage.meetingLevel(brightness: meetingBrightness, clock: meetingClock)
    }

    private func breatheRange(for source: Source) -> (lo: Double, hi: Double) {
        LightLanguage.breatheRange(agent: source == .agent, manualMax: breatheMax)
    }

    private func breatheLevel(dt: Double, for source: Source) -> Double {
        let speed = source == .agent ? agentPerMinute : breathePerMinute
        breathePhase += dt * speed / 60
        let r = breatheRange(for: source)
        return Curves.breathePerceptual(phase: breathePhase, min: r.lo, max: r.hi)
    }

    private func breathePhaseMatching(_ fraction: Double, for source: Source) -> Double {
        let r = breatheRange(for: source)
        return LightLanguage.breathePhase(matching: fraction, lo: r.lo, hi: r.hi)
    }

    /// 音乐律动（第四版）：整体起伏占 3/4，鼓点占 1/4；亮度在「最暗」和「最亮」之间
    private func musicLevel(dt: Double) -> Double {
        let (fast, slow) = music.levels
        musicPeak = max(fast, musicPeak * pow(0.5, dt / 3), 1e-4)    // 峰值每 3 秒衰减一半
        let body = min(1, fast / musicPeak)
        let onset = max(0, fast / max(slow, 1e-6) - 1)
        let kick = min(1, (0.2 + 0.8 * musicSensitivity) * onset) * body
        let target = min(1, 0.75 * body + 0.25 * kick)
        let speed = target > musicEnvelope ? 40.0 : 6.0
        musicEnvelope += (target - musicEnvelope) * min(1, speed * dt)
        let hiL = Curves.perceivedLightness(musicMax)
        let loL = Curves.perceivedLightness(min(musicMin, musicMax))
        return Curves.linearFromLightness(loL + musicEnvelope * (hiL - loL))
    }

    /// 回到不做灯效时应有的状态（精确写入；"由程序控制"关灯时用 set-enabled = false）
    private func restoreSteadyState() {
        guard let light else { return }
        // 合盖时系统本来就会关灯，灯效结束后也回到关灯，不要让盖子一直亮着
        if lidClosed { try? light.turnOff(); return }
        switch mode {
        case .program:
            if isOff { try? light.turnOff() } else { try? light.setBrightness(brightness) }
        case .system:
            if let f = preAnimationFraction { try? light.setBrightness(f) }
        }
    }

    // MARK: 息屏 / 锁屏 / 低电量时暂停灯效

    private var shouldPause: Bool {
        screenAsleep || sessionInactive || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private func observeSystemEvents() {
        let ws = NSWorkspace.shared.notificationCenter
        let pairs: [(Notification.Name, (LightController) -> Void)] = [
            (NSWorkspace.screensDidSleepNotification, { $0.screenAsleep = true }),
            (NSWorkspace.screensDidWakeNotification, { $0.screenAsleep = false }),
            (NSWorkspace.sessionDidResignActiveNotification, { $0.sessionInactive = true }),
            (NSWorkspace.sessionDidBecomeActiveNotification, { $0.sessionInactive = false }),
        ]
        for (name, action) in pairs {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            })
        }
        // 不管从哪里退出，正在做灯效的话都先把灯恢复正常，避免停在半亮
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.renderTimer != nil else { return }
                self.stopRenderer()
            }
        })
    }

    // MARK: 自动化

    private func startAutomation() {
        lidClosed = SystemStatus.lidClosed
        let lt = DispatchSource.makeTimerSource(queue: .main)
        lt.schedule(deadline: .now() + 1, repeating: 1)
        lt.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.pollLid() } }
        lt.resume()
        lidTimer = lt
        updateMeetingMonitor()
        restartWatcher()
        folderWatcher.onFileFinished = { [weak self] url in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.lastFinishedFile = url.lastPathComponent
                self.remind(.finished, key: "export", reason: L("导出完成：\(url.lastPathComponent)", "Export finished: \(url.lastPathComponent)"))
                self.updateRenderer()
            }
        }
        // 每 30 秒检查一次是否进入 / 离开夜间时段；启动时也检查一次（App 意外退出后能自动恢复）
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: 30)
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.evaluateNight() } }
        t.resume()
        nightTimer = t
    }

    // 合盖：每秒看一次盖子状态

    private func pollLid() {
        let closed = SystemStatus.lidClosed
        guard closed != lidClosed else { return }
        lidClosed = closed
        if closed {
            updateRenderer()
        } else {
            // 打开盖子：系统会自己恢复 logo。等它 1.5 秒；如果灯还是关着（可能是我们合盖时关的），就补一次
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, !self.lidClosed, self.renderTimer == nil, let light = self.light else { return }
                if self.mode == .program {
                    self.restoreSteadyState()
                } else if light.registryEnabled == false, let f = light.state?.fraction {
                    try? light.setBrightness(f)
                }
            }
        }
    }

    // 会议指示灯：每秒看一次摄像头 / 麦克风是否在用

    private func updateMeetingMonitor() {
        meetingTimer?.cancel()
        meetingTimer = nil
        guard meetingEnabled else {
            if meetingActive { meetingActive = false; updateRenderer() }
            return
        }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: 1)
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.pollMeeting() } }
        t.resume()
        meetingTimer = t
    }

    private func pollMeeting() {
        let active = SystemStatus.cameraInUse || (meetingIncludesMic && SystemStatus.microphoneInUse)
        if active != meetingActive {
            meetingActive = active
            updateRenderer()
        }
    }

    // 导出 / 渲染完成提醒：监视文件夹

    private func restartWatcher() {
        folderWatcher.stop()
        guard watchEnabled else { return }
        let exts = watchExtensions.split(whereSeparator: { ",， ".contains($0) }).map(String.init)
        folderWatcher.start(folders: watchFolders.map { URL(fileURLWithPath: $0) }, extensions: exts)
    }

    func addWatchFolders() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.message = L("选择你的视频 / 渲染输出文件夹", "Choose your video / render output folders")
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.map(\.path).filter { !watchFolders.contains($0) }
        watchFolders += new
    }

    func removeWatchFolder(_ path: String) {
        watchFolders.removeAll { $0 == path }
    }

    // 夜间时段：期间关灯（由系统维持），结束后恢复成之前的状态

    private var nightOverridden: Bool {
        get { defaults.bool(forKey: "nightOverridden") }
        set { defaults.set(newValue, forKey: "nightOverridden") }
    }
    private var nightApplied: Bool {
        get { defaults.bool(forKey: "nightApplied") }
        set { defaults.set(newValue, forKey: "nightApplied") }
    }

    private var isNightNow: Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if nightStart == nightEnd { return false }
        return nightStart < nightEnd ? (m >= nightStart && m < nightEnd) : (m >= nightStart || m < nightEnd)
    }

    func evaluateNight() {
        let inWindow = nightEnabled && isNightNow
        if inWindow {
            if !nightApplied && !nightOverridden { enterNight() }
        } else {
            if nightApplied { leaveNight() }
            if nightOverridden { nightOverridden = false }
        }
        let active = inWindow && nightApplied
        if active != nightActive { nightActive = active; updateRenderer() }
    }

    private func enterNight() {
        guard let light else { return }
        debugLog(L("night: 进入夜间时段，记下之前的底色 mode=\(mode.rawValue) off=\(isOff) brightness=\(brightness)", "night: entering night hours, saving base mode=\(mode.rawValue) off=\(isOff) brightness=\(brightness)"))
        defaults.set(mode.rawValue, forKey: "nightPrevMode")
        defaults.set(brightness, forKey: "nightPrevBrightness")
        defaults.set(isOff, forKey: "nightPrevOff")
        if nightQuietEffects {
            clearAllEffects()
            if renderTimer != nil { stopRenderer() }
        }
        run {
            _ = try light.takeOver(fraction: 0)
            mode = .program
            isOff = true
            nightApplied = true
        }
    }

    private func leaveNight() {
        guard let light else { return }
        debugLog(L("night: 离开夜间时段，恢复之前的底色", "night: leaving night hours, restoring the previous base"))
        let prevMode = Mode(rawValue: defaults.string(forKey: "nightPrevMode") ?? "") ?? .system
        let prevBrightness = defaults.object(forKey: "nightPrevBrightness") as? Double ?? brightness
        let prevOff = defaults.bool(forKey: "nightPrevOff")
        run {
            switch prevMode {
            case .system:
                try light.releaseControl()
                mode = .system
                isOff = false
            case .program:
                _ = try light.takeOver(fraction: prevOff ? 0 : prevBrightness)
                mode = .program
                isOff = prevOff
                brightness = prevBrightness
            }
            nightApplied = false
        }
    }

    /// 夜间时段里你手动改了设置：今晚就不再管了，到早上结束时也不会改回去
    private func cancelNightForTonight() {
        guard nightApplied else { return }
        nightApplied = false
        nightOverridden = true
        if nightActive { nightActive = false }
    }

    // MARK: 开机自启

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginNote = nil
        } catch {
            launchAtLoginNote = L("设置失败：\(error.localizedDescription)", "Could not change the setting: \(error.localizedDescription)")
        }
        if SMAppService.mainApp.status == .requiresApproval {
            launchAtLoginNote = L("需要在「系统设置 › 通用 › 登录项」里允许 LidGlow。", "Allow LidGlow in System Settings › General › Login Items.")
        }
        refresh()
    }

    // MARK: AI 助手（Claude Code / Codex）

    static let agents: [AgentHooks] = [.claude, .codex]

    func setAgentHooks(_ agent: AgentHooks, _ on: Bool) {
        let file = agent.settingsURL.lastPathComponent
        do {
            if on {
                guard let path = bundledLogoctl else {
                    agentNotes[agent.name] = L("找不到 App 内置的 logoctl。请用 scripts/build-app.sh 打包后再试。", "Could not find the bundled logoctl. Build the app with scripts/build-app.sh and try again.")
                    return
                }
                let backup = try agent.install(logoctlPath: path)
                agentNotes[agent.name] = L("已添加。原来的 \(file) 备份在：", "Added. The original \(file) was backed up to: ")
                    + (backup?.path ?? L("（原本没有这个文件）", "(the file did not exist before)")) + "\n" + agent.afterInstallNote
            } else {
                let backup = try agent.uninstall()
                agentWorking = false
                updateRenderer()
                agentNotes[agent.name] = backup.map { L("已移除。修改前的备份在：\($0.path)", "Removed. Backup taken before the change: \($0.path)") } ?? L("没有找到需要移除的 hooks。", "No LidGlow hooks to remove.")
            }
        } catch {
            agentNotes[agent.name] = L("操作失败，\(file) 没有被修改：\(error)", "Failed; \(file) was not modified: \(error)")
        }
        refresh()
    }

    func revealBackups(_ agent: AgentHooks) {
        try? FileManager.default.createDirectory(at: agent.backupDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([agent.backupDirectory])
    }

    // MARK: 退出 / 卸载

    /// 退出 App。"由程序控制"的设置由系统保存，退出后仍然有效。
    func quit(restoreSystem: Bool) {
        if restoreSystem, let light {
            do { try light.releaseControl() } catch {
                showAlert(L("恢复失败，App 没有退出", "Restore failed, LidGlow did not quit"), L("\(error)\n\n可以稍后再试，或者运行 scripts/restore.sh。", "\(error)\n\nTry again later, or run scripts/restore.sh."))
                return
            }
        }
        NSApp.terminate(nil)
    }

    /// 卸载：恢复跟随系统、移除 AI 助手 hooks、关闭开机自启，全部成功后才把 App 移到废纸篓。
    func uninstall() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("卸载 LidGlow？", "Uninstall LidGlow?")
        alert.informativeText = L("""
        会依次：
        • 把 logo 恢复成跟随系统（写回系统原来的设置）
        • 移除 LidGlow 添加的 Claude Code / Codex hooks（会先备份）
        • 关闭开机自启
        全部成功后，再把 LidGlow 移到废纸篓。

        如果直接把 App 拖进废纸篓，这些都不会自动恢复。
        """, """
        This will:
        • Return the logo to following the system (restore the original system settings)
        • Remove the Claude Code / Codex hooks added by LidGlow (backed up first)
        • Turn off launch at login
        Only when all of that succeeds is LidGlow moved to the Trash.

        Dragging the app to the Trash does none of this.
        """)
        alert.addButton(withTitle: L("恢复并卸载", "Restore and uninstall"))
        alert.addButton(withTitle: L("取消", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        breathing = false; agentWorking = false; clearAllEffects()
        if musicOn { setMusic(false) }
        if renderTimer != nil { stopRenderer() }
        do {
            if let light { try light.releaseControl() }
            for agent in Self.agents where agent.isInstalled { try agent.uninstall() }
        } catch {
            showAlert(L("恢复失败，没有卸载", "Restore failed, nothing was uninstalled"), L("\(error)\n\n系统原表的备份仍然保留在 \(SystemControl.backupURL.path)。", "\(error)\n\nThe backup of the original system tables is still at \(SystemControl.backupURL.path)."))
            return
        }
        try? SMAppService.mainApp.unregister()
        let supportDir = ControlStore.url.deletingLastPathComponent()
        if (try? FileManager.default.contentsOfDirectory(atPath: supportDir.path))?.isEmpty == true {
            try? FileManager.default.removeItem(at: supportDir)
        }
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" {
            try? FileManager.default.trashItem(at: bundle, resultingItemURL: nil)
        }
        NSApp.terminate(nil)
    }

    // MARK: 工具

    private func run(_ body: () throws -> Void) {
        do {
            errorText = nil
            try body()
        } catch {
            errorText = "\(error)"
        }
        refresh()
    }

    private func showAlert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
