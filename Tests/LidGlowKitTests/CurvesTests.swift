import XCTest
@testable import LidGlowKit

/// 只测纯计算，不碰硬件，所以在任何 Mac 上都能跑
final class CurvesTests: XCTestCase {
    func testDutyUnits() {
        XCTAssertEqual(Duty.units(0.5), 2_147_483_648)   // 测试 3/6 里验证过的 50%
        XCTAssertEqual(Duty.units(0), 0)
        XCTAssertEqual(Duty.units(-1), 0)                // 小于 0 会被夹到 0
        XCTAssertEqual(Duty.units(2), 4_294_967_296)     // 大于 1 会被夹到 1
        XCTAssertEqual(Duty.fraction(2_147_483_648), 0.5, accuracy: 1e-12)
    }

    func testBreatheStartsAtMinAndPeaksAtMax() {
        // 每分钟 10 次 → 一个周期 6 秒，第 3 秒最亮
        XCTAssertEqual(Curves.breathe(t: 0, perMinute: 10, min: 0.1, max: 0.6), 0.1, accuracy: 1e-9)
        XCTAssertEqual(Curves.breathe(t: 3, perMinute: 10, min: 0.1, max: 0.6), 0.6, accuracy: 1e-9)
        XCTAssertEqual(Curves.breathe(t: 6, perMinute: 10, min: 0.1, max: 0.6), 0.1, accuracy: 1e-9)
    }

    func testBreatheStaysInRange() {
        for i in 0..<600 {
            let v = Curves.breathe(t: Double(i) * 0.05, perMinute: 17, min: 0.02, max: 0.5)
            XCTAssertGreaterThanOrEqual(v, 0.02 - 1e-12)
            XCTAssertLessThanOrEqual(v, 0.5 + 1e-12)
        }
    }

    func testPerceptualBreatheEndpointsAndOrder() {
        XCTAssertEqual(Curves.breathePerceptual(phase: 0, min: 0, max: 0.5), 0, accuracy: 1e-12)
        XCTAssertEqual(Curves.breathePerceptual(phase: 0.5, min: 0, max: 0.5), 0.5, accuracy: 1e-9)
        // 前半个周期一路变亮，不会倒退
        var last = -1.0
        for i in 0...50 {
            let v = Curves.breathePerceptual(phase: Double(i) / 100, min: 0, max: 0.5)
            XCTAssertGreaterThanOrEqual(v, last)
            last = v
        }
    }

    func testLightnessRoundTrip() {
        for y in [0.0, 0.001, 0.008, 0.01, 0.1, 0.5, 1.0] {
            XCTAssertEqual(Curves.linearFromLightness(Curves.perceivedLightness(y)), y, accuracy: 1e-9)
        }
    }

    func testPWMStateFraction() {
        XCTAssertEqual(PWMState(high: 480, low: 480).fraction, 0.5)
        XCTAssertEqual(PWMState(high: 0, low: 0).fraction, 0)  // 不会除以 0
    }
}
