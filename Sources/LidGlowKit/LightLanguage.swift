import Foundation

/// LidGlow 的"灯语"：提醒、状态的定义和所有灯效曲线。
/// 都是纯函数，不碰硬件，方便单元测试；菜单栏 App 的渲染循环调用它们。
///
///   提醒  需要你  两下短促的柔和脉冲（默认每 2.5 秒）       明亮、有节奏，重复到你碰一下电脑
///         完成了  一次缓慢明亮的亮起（默认每 6 秒）
///   状态  会议中 > AI 工作中 > 音乐律动 > 呼吸               柔和、持续，同时只显示最靠前的一个
///   底色  跟随系统 / 由程序控制                              什么都没发生时
public enum LightLanguage {

    // MARK: 提醒

    /// 提醒的种类（数字越大越紧急）
    public enum Reminder: Int, Comparable {
        case finished = 0   // 完成了：AI 做完、导出完成、脚本 alert
        case needYou = 1    // 需要你：AI 等你批准或回复

        public static func < (a: Reminder, b: Reminder) -> Bool { a.rawValue < b.rawValue }

        /// 一次提醒由几段光晕组成
        public var pattern: [Glow] {
            switch self {
            case .needYou: return [Glow(peak: 0.9, duration: 0.35), Glow(peak: 0.9, duration: 0.35)]
            case .finished: return [Glow(peak: 1.0, duration: 1.4)]
            }
        }
        public var patternDuration: Double { pattern.reduce(0) { $0 + $1.duration } }
        public var defaultInterval: Double { self == .needYou ? 2.5 : 6 }
        public var title: String { self == .needYou ? L("需要你", "Needs you") : L("完成了", "Finished") }

        /// 实际使用的间隔：至少比一次灯效长 0.5 秒，避免连成一片
        public func interval(requested: Double) -> Double { max(requested, patternDuration + 0.5) }
    }

    /// 一段柔和光晕：亮度按 sin² 从底层亮度升到 peak 再回到底层亮度
    public struct Glow: Equatable {
        public let peak: Double
        public let duration: Double
        public var elapsed: Double = 0
        public init(peak: Double, duration: Double) { self.peak = peak; self.duration = duration }
    }

    /// 光晕在某个进度（0～1）时的亮度
    public static func glowLevel(base: Double, peak: Double, progress: Double) -> Double {
        let s = pow(sin(Double.pi * min(1, max(0, progress))), 2)
        let baseL = Curves.perceivedLightness(base)
        let peakL = max(baseL, Curves.perceivedLightness(peak))
        return Curves.linearFromLightness(baseL + (peakL - baseL) * s)
    }

    // MARK: 状态

    public enum Source: Equatable { case meeting, agent, music, breathe, steady }

    /// 现在应该显示哪个状态。提醒正在播放或等待时，状态先停在平时的亮度，避免两种节奏叠在一起。
    public static func resolveSource(quiet: Bool, reminding: Bool, meeting: Bool,
                                     agentWorking: Bool, music: Bool, breathing: Bool) -> Source {
        if quiet { return .steady }
        if meeting { return .meeting }          // 会议中优先级最高，提醒会排队
        if reminding { return .steady }
        if agentWorking { return .agent }
        if music { return .music }
        if breathing { return .breathe }
        return .steady
    }

    /// 呼吸范围：AI 工作中是"不会全暗的轻呼吸"（和手动呼吸区分开），手动呼吸从全暗到最亮
    public static func breatheRange(agent: Bool, manualMax: Double) -> (lo: Double, hi: Double) {
        agent ? (0.04, 0.6) : (0, manualMax)
    }

    /// 找到呼吸曲线上"正好是这个亮度、并且正在变亮"的相位，让呼吸从当前亮度自然接上
    public static func breathePhase(matching fraction: Double, lo: Double, hi: Double) -> Double {
        let loL = Curves.perceivedLightness(lo), hiL = Curves.perceivedLightness(hi)
        guard hiL > loL else { return 0 }
        let x = min(1, max(0, (Curves.perceivedLightness(fraction) - loL) / (hiL - loL)))
        return acos(1 - 2 * x) / (2 * Double.pi)
    }

    /// 会议中：常亮，但每 6 秒有一次约 1.2 秒的轻微"眨眼"（暗到 65% 再回来），和平时的常亮区分开。
    /// clock：0～6 秒循环。
    public static func meetingLevel(brightness: Double, clock: Double) -> Double {
        let period = 6.0, blink = 1.2
        let t = clock.truncatingRemainder(dividingBy: period)
        guard t > period - blink else { return brightness }
        let s = pow(sin(Double.pi * (t - (period - blink)) / blink), 2)
        return Curves.linearFromLightness(Curves.perceivedLightness(brightness) * (1 - 0.35 * s))
    }

    /// 确认提醒后的熄灭程度（0～1）：0.3 秒淡出 → 保持熄灭 → 最后 0.8 秒淡回
    public static func ackDarkness(elapsed t: Double, total: Double) -> Double {
        guard t < total else { return 0 }
        let fadeIn = 0.3, fadeOut = min(0.8, total / 2)
        func smooth(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        if t < fadeIn { return smooth(t / fadeIn) }
        if t > total - fadeOut { return smooth((total - t) / fadeOut) }
        return 1
    }
}
