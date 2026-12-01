import Foundation

/// 给 AI 编程助手（Claude Code、Codex）添加 / 移除 hooks，让 logo 显示助手的工作状态。
///
/// 两者的 hooks 格式几乎一样：一个 JSON 文件里有 "hooks"，按事件名分组，每组里是要运行的命令。
/// - Claude Code：~/.claude/settings.json（和其他设置放在同一个文件里）
/// - Codex：~/.codex/hooks.json（专门放 hooks 的文件）
///
/// 每次修改前都会把原文件备份到 ~/Library/Application Support/LidGlow/<名字>-backups/。
/// 我们加的命令末尾都带有标记 `# lidglow-hook`，移除时只删带这个标记的，不碰其他 hooks。
public struct AgentHooks {
    public let name: String
    public let settingsURL: URL
    public let backupDirectory: URL
    public let events: [(event: String, action: TriggerAction, explanation: String)]
    /// 安装后用户还需要做的事（例如 Codex 要在 /hooks 里信任）
    public let afterInstallNote: String

    public static let marker = "# lidglow-hook"

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private static var supportDir: URL { home.appendingPathComponent("Library/Application Support/LidGlow") }

    public static let claude = AgentHooks(
        name: "Claude Code",
        settingsURL: home.appendingPathComponent(".claude/settings.json"),
        backupDirectory: supportDir.appendingPathComponent("claude-settings-backups"),
        events: [
            ("UserPromptSubmit", .working, L("你发出消息、开始工作 → 慢慢呼吸", "You send a message and work starts → light breathing")),
            ("PostToolUse", .working, L("用完一个工具、继续工作（例如你批准之后）→ 慢慢呼吸，停止提醒", "A tool finishes and work continues (e.g. after you approve) → breathing, reminder stops")),
            ("Notification", .attention, L("需要你确认或回复 → 两次柔和亮起，没处理就重复", "Needs your confirmation or reply → two soft pulses, repeats until handled")),
            ("Stop", .done, L("这一轮做完 → 一次缓慢亮起，没处理就重复", "Turn finished → one slow swell, repeats until handled")),
        ],
        afterInstallNote: L("新开的 Claude Code 会话会生效。", "Takes effect in new Claude Code sessions.")
    )

    /// 事件名来自 Codex 官方文档（developers.openai.com/codex/hooks）。
    /// Codex 没有 Notification 事件，最接近的是 PermissionRequest（要请求你批准时）。
    /// 我们的命令不输出任何内容，所以不会替你批准或拒绝，Codex 会照常询问你。
    public static let codex = AgentHooks(
        name: "Codex",
        settingsURL: home.appendingPathComponent(".codex/hooks.json"),
        backupDirectory: supportDir.appendingPathComponent("codex-hooks-backups"),
        events: [
            ("UserPromptSubmit", .working, L("你发出消息、开始工作 → 慢慢呼吸", "You send a message and work starts → light breathing")),
            ("PostToolUse", .working, L("用完一个工具、继续工作（例如你批准之后）→ 慢慢呼吸，停止提醒", "A tool finishes and work continues (e.g. after you approve) → breathing, reminder stops")),
            ("PermissionRequest", .attention, L("要请求你批准 → 两次柔和亮起，没处理就重复", "About to ask for your approval → two soft pulses, repeats until handled")),
            ("Stop", .done, L("这一轮做完 → 一次缓慢亮起，没处理就重复", "Turn finished → one slow swell, repeats until handled")),
        ],
        afterInstallNote: L("Codex 要求新的 hooks 先被信任才会运行：在 Codex 里输入 /hooks 查看并信任 LidGlow 的 hooks。", "Codex only runs new hooks after you trust them: type /hooks in Codex to review and trust LidGlow’s hooks.")
    )

    // MARK: 纯 JSON 操作（方便测试）

    static func command(logoctlPath: String, action: TriggerAction) -> String {
        // 路径用单引号包起来，路径里有空格也没问题；输出丢掉，不干扰助手；
        // 末尾的 & 让命令在后台运行，助手不用等它（PostToolUse 每用一次工具都会触发）
        let quoted = "'" + logoctlPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "\(quoted) trigger \(action.wireString) >/dev/null 2>&1 & \(marker)"
    }

    static func isOurs(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.contains(marker) ?? false
    }

    /// 设置里是否已经有我们加的 hooks
    public static func isInstalled(in settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { groups in
            (groups as? [[String: Any]])?.contains { ($0["hooks"] as? [Any])?.contains(where: isOurs) ?? false } ?? false
        }
    }

    /// 移除我们加的 hooks，其他内容原样保留
    public static func removing(from settings: [String: Any]) -> [String: Any] {
        var result = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return result }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let cleaned: [[String: Any]] = groups.compactMap { group in
                guard let inner = group["hooks"] as? [Any] else { return group }
                let kept = inner.filter { !isOurs($0) }
                if kept.isEmpty { return nil }
                var g = group
                g["hooks"] = kept
                return g
            }
            if cleaned.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = cleaned }
        }
        if hooks.isEmpty { result.removeValue(forKey: "hooks") } else { result["hooks"] = hooks }
        return result
    }

    /// 添加我们的 hooks（先移除旧的，避免重复）
    public func adding(to settings: [String: Any], logoctlPath: String) -> [String: Any] {
        var result = Self.removing(from: settings)
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        for (event, action, _) in events {
            var groups = hooks[event] as? [[String: Any]] ?? []
            groups.append(["hooks": [[
                "type": "command",
                "command": Self.command(logoctlPath: logoctlPath, action: action),
                "timeout": 5,
            ] as [String: Any]]])
            hooks[event] = groups
        }
        result["hooks"] = hooks
        return result
    }

    // MARK: 读写文件

    public func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        let data = try Data(contentsOf: settingsURL)
        if data.isEmpty { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LogoLightError.systemControlFailed(L("\(settingsURL.path) 不是一个 JSON 对象，没有修改它", "\(settingsURL.path) is not a JSON object; it was not modified"))
        }
        return obj
    }

    public var isInstalled: Bool {
        (try? readSettings()).map(Self.isInstalled(in:)) ?? false
    }

    /// 备份当前文件，返回备份位置（文件不存在时返回 nil）
    @discardableResult
    public func backup() throws -> URL? {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return nil }
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let dest = backupDirectory.appendingPathComponent("\(settingsURL.deletingPathExtension().lastPathComponent)-\(f.string(from: Date())).json")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: settingsURL, to: dest)
        return dest
    }

    func write(_ settings: [String: Any]) throws {
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }

    /// 安装：先确认能读懂 → 备份 → 添加 → 写回。返回备份位置。
    @discardableResult
    public func install(logoctlPath: String) throws -> URL? {
        let current = try readSettings()
        let backupURL = try backup()
        try write(adding(to: current, logoctlPath: logoctlPath))
        return backupURL
    }

    /// 移除：备份 → 删掉带标记的 hooks → 写回。返回备份位置。
    @discardableResult
    public func uninstall() throws -> URL? {
        let current = try readSettings()
        guard Self.isInstalled(in: current) else { return nil }
        let backupURL = try backup()
        let cleaned = Self.removing(from: current)
        // Codex 的 hooks.json 如果是我们创建的、移除后什么都不剩，就删掉这个文件
        if cleaned.isEmpty, settingsURL.lastPathComponent == "hooks.json" {
            try FileManager.default.removeItem(at: settingsURL)
        } else {
            try write(cleaned)
        }
        return backupURL
    }
}
