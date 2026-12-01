import Foundation

/// 外部触发：任何脚本都可以通过 `logoctl trigger …` 让 logo 做出反应。
/// 菜单栏 App 在运行时，通过系统的"分布式通知"把指令转给 App，由 App 统一调度灯效。
public enum TriggerAction: Equatable {
    /// 闪 n 次
    case pulse(Int)
    /// Claude Code 开始工作：慢慢呼吸
    case working
    /// 需要你处理：快速闪两下，停止呼吸
    case attention
    /// 完成：快速闪两下，停止呼吸
    case done
    /// 空闲：停止呼吸
    case idle
    /// 醒目提醒：例如视频导出、渲染完成（重复，直到你处理）
    case alert

    /// 从文字解析，例如 "pulse 3"、"working"
    public init?(_ text: String) {
        let parts = text.split(separator: " ").map(String.init)
        switch parts.first {
        case "pulse":
            let n = parts.count > 1 ? Int(parts[1]) ?? 2 : 2
            guard n > 0 else { return nil }
            self = .pulse(min(n, 20))
        case "working": self = .working
        case "attention": self = .attention
        case "done": self = .done
        case "idle": self = .idle
        case "alert": self = .alert
        default: return nil
        }
    }

    /// 转成文字（通过通知发送时用）
    public var wireString: String {
        switch self {
        case .pulse(let n): return "pulse \(n)"
        case .working: return "working"
        case .attention: return "attention"
        case .done: return "done"
        case .idle: return "idle"
        case .alert: return "alert"
        }
    }

    public static let usage = L("pulse [次数] | alert | working | attention | done | idle", "pulse [count] | alert | working | attention | done | idle")
}

public enum TriggerChannel {
    public static let notificationName = Notification.Name("app.lidglow.trigger")
    public static let appBundleID = "app.lidglow.LidGlow"

    /// 发给菜单栏 App（App 没在运行时，这条通知没人接收）
    public static func post(_ action: TriggerAction) {
        DistributedNotificationCenter.default().postNotificationName(
            notificationName, object: action.wireString, userInfo: nil, deliverImmediately: true)
    }
}
