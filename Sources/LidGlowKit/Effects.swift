import Foundation

/// 灯效曲线：输入时间，输出亮度（0 到 1）。纯函数，方便测试，菜单栏 App 也能复用。
public enum Curves {
    /// 呼吸：从 min 慢慢亮到 max 再暗回 min。
    /// 先算出 0→1→0 的余弦波，再平方一下，让暗的部分停留更久，人眼看起来更自然。
    public static func breathe(t: Double, perMinute: Double, min lo: Double, max hi: Double) -> Double {
        breathe(phase: t * perMinute / 60, min: lo, max: hi)
    }

    /// 按"相位"计算呼吸亮度：相位每增加 1 就是一次完整的呼吸。
    /// App 里速度可以随时调，用相位累加可以避免改速度时亮度突然跳变。
    public static func breathe(phase: Double, min lo: Double, max hi: Double) -> Double {
        let x = (1 - cos(2 * Double.pi * phase)) / 2
        return lo + (hi - lo) * x * x
    }

    /// 更自然的呼吸：先让"人眼感觉到的明暗"按余弦平滑变化，再换算成 LED 实际要输出的亮度。
    /// 人眼对暗处的变化特别敏感：亮度从 1% 到 2% 看起来变化很大，从 50% 到 51% 几乎看不出来。
    /// 所以按 CIE L*（感知明度）来换算，暗部会走得更慢、更细，整体看起来匀速。
    public static func breathePerceptual(phase: Double, min lo: Double, max hi: Double) -> Double {
        let lightness = (1 - cos(2 * Double.pi * phase)) / 2           // 感觉上的明暗：0 → 1 → 0
        let loL = perceivedLightness(lo), hiL = perceivedLightness(hi)
        return linearFromLightness(loL + (hiL - loL) * lightness)
    }

    /// CIE L*：实际亮度 Y（0 到 1）→ 感知明度 L（0 到 1）
    public static func perceivedLightness(_ y: Double) -> Double {
        let y = Swift.max(0, Swift.min(1, y))
        return y <= 216.0 / 24389 ? y * 24389 / 27 / 100 : (116 * cbrt(y) - 16) / 100
    }

    /// CIE L* 的反函数：感知明度 L（0 到 1）→ 实际亮度 Y（0 到 1）
    public static func linearFromLightness(_ l: Double) -> Double {
        let l = Swift.max(0, Swift.min(1, l)) * 100
        return l <= 8 ? l * 27 / 24389 : pow((l + 16) / 116, 3)
    }
}

/// 播放灯效。用阻塞循环实现，适合命令行；isCancelled 返回 true 时提前结束。
public struct EffectPlayer {
    public let light: LogoLight
    public var fps: Double = 60
    /// true：感知均匀的曲线 + 暗部降低 PWM 频率（更顺滑）；false：旧算法（用来对比）
    public var smooth = true
    public var isCancelled: () -> Bool = { false }

    public init(light: LogoLight, isCancelled: @escaping () -> Bool = { false }) {
        self.light = light
        self.isCancelled = isCancelled
    }

    /// 呼吸。duration 为 nil 时一直运行，直到被取消。
    public func breathe(perMinute: Double, min lo: Double, max hi: Double, duration: Double? = nil) throws {
        let start = Date()
        let frame = 1 / fps
        var next = start
        while !isCancelled() {
            let t = Date().timeIntervalSince(start)
            if let d = duration, t >= d { break }
            let phase = t * perMinute / 60
            if smooth {
                try light.setBrightness(Curves.breathePerceptual(phase: phase, min: lo, max: hi), dynamicFrequency: true)
            } else {
                try light.setBrightness(Curves.breathe(phase: phase, min: lo, max: hi))
            }
            // 按固定节拍睡眠，而不是每次睡固定时长，避免误差累积导致节奏不稳
            next = next.addingTimeInterval(frame)
            let wait = next.timeIntervalSinceNow
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { next = Date() }
        }
    }

    /// 闪烁 count 次：亮 onTime 秒，暗 offTime 秒
    public func pulse(count: Int, on: Double = 1.0, onTime: Double = 0.12, offTime: Double = 0.15) throws {
        for _ in 0..<max(count, 0) {
            if isCancelled() { break }
            try light.setBrightness(on)
            Thread.sleep(forTimeInterval: onTime)
            try light.setBrightness(light.range.lowerBound)
            Thread.sleep(forTimeInterval: offTime)
        }
    }
}
