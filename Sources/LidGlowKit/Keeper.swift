import Foundation

/// 让灯保持在指定状态。
/// 系统在屏幕亮度或环境光变化时会重新写 logo 亮度（DEVLOG 第 2 阶段实测），
/// 所以这里每隔一小段时间读一次寄存器：发现和我们写的不一样，就重新写回去。
public struct Keeper {
    public enum Target: Equatable {
        case brightness(Double)
        case off
    }

    public let light: LogoLight
    public let target: Target
    /// 检查间隔（秒）。越短，被系统改掉后改回来越快，闪得越轻。
    /// 0.1 秒时用户实测闪得很严重，现在默认改成约一帧（0.015 秒）
    public var interval: Double = 0.015
    public var isCancelled: () -> Bool = { false }

    public init(light: LogoLight, target: Target, isCancelled: @escaping () -> Bool = { false }) {
        self.light = light
        self.target = target
        self.isCancelled = isCancelled
    }

    public func apply() throws {
        switch target {
        case .brightness(let f): try light.setBrightness(f)
        case .off: try light.turnOff()
        }
    }

    /// 一直运行，直到被取消。每次重新写入后调用 onReassert（参数是累计次数）
    public func run(onReassert: (Int) -> Void = { _ in }) throws {
        try apply()
        var expected = light.state
        var count = 0
        while !isCancelled() {
            Thread.sleep(forTimeInterval: interval)
            let now = light.state
            if now != expected {
                try apply()
                expected = light.state
                count += 1
                onReassert(count)
            }
        }
    }
}
