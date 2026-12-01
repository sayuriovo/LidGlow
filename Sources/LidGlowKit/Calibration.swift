import Foundation

/// 亮度（0 到 1）和尼特之间的换算。
/// 数据来自设备自带的校准表：nits-to-pwm-percentage-part1（尼特）和 part2（百分比），
/// 这台机器上是 10→1%、20→2%、…、1000→100%。两点之间按直线插值。
public struct Calibration: Equatable {
    /// 尼特，从小到大
    public let nits: [Double]
    /// 对应的亮度（0 到 1）
    public let fractions: [Double]

    public init(nits: [Double], percents: [Double]) {
        let n = min(nits.count, percents.count)
        // 在最前面补上 (0 尼特, 0%)，让很暗的部分也能换算
        var ns = [0.0], fs = [0.0]
        for i in 0..<n where nits[i] > (ns.last ?? 0) {
            ns.append(nits[i])
            fs.append(percents[i] / 100)
        }
        self.nits = ns
        self.fractions = fs
    }

    /// 校准表缺失时的保底：1000 尼特 = 100%，按直线换算
    public static let linear = Calibration(nits: [1000], percents: [100])

    public func nits(forFraction f: Double) -> Double {
        Self.interpolate(f, from: fractions, to: nits)
    }

    public func fraction(forNits n: Double) -> Double {
        Self.interpolate(n, from: nits, to: fractions)
    }

    static func interpolate(_ x: Double, from xs: [Double], to ys: [Double]) -> Double {
        guard xs.count >= 2 else { return ys.first ?? 0 }
        if x <= xs[0] { return ys[0] }
        for i in 1..<xs.count where x <= xs[i] {
            let t = (x - xs[i - 1]) / (xs[i] - xs[i - 1])
            return ys[i - 1] + t * (ys[i] - ys[i - 1])
        }
        return ys[ys.count - 1]
    }
}

extension LogoLight {
    /// 这台设备的校准表；读不到就用直线换算
    public var calibration: Calibration {
        guard let n = Registry.fixedArray(service, "nits-to-pwm-percentage-part1"),
              let p = Registry.fixedArray(service, "nits-to-pwm-percentage-part2"),
              !n.isEmpty, n.count == p.count else { return .linear }
        return Calibration(nits: n, percents: p)
    }
}
