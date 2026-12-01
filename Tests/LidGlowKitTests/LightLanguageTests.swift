import XCTest
@testable import LidGlowKit

/// 灯语的规则和曲线：不碰硬件，任何 Mac 上都能跑
final class LightLanguageTests: XCTestCase {
    typealias LL = LightLanguage

    // MARK: 提醒

    func testReminderUrgencyOrder() {
        XCTAssertGreaterThan(LL.Reminder.needYou, LL.Reminder.finished)
        XCTAssertEqual([LL.Reminder.finished, .needYou].max(), .needYou)
    }

    func testIntervalNeverShorterThanPattern() {
        // "完成了"一次亮起 1.4 秒，间隔至少 1.9 秒
        XCTAssertEqual(LL.Reminder.finished.interval(requested: 1), 1.9, accuracy: 1e-9)
        XCTAssertEqual(LL.Reminder.finished.interval(requested: 6), 6)
        XCTAssertEqual(LL.Reminder.needYou.interval(requested: 0.5), 1.2, accuracy: 1e-9)
    }

    func testGlowStartsAndEndsAtBase() {
        XCTAssertEqual(LL.glowLevel(base: 0.2, peak: 1, progress: 0), 0.2, accuracy: 1e-9)
        XCTAssertEqual(LL.glowLevel(base: 0.2, peak: 1, progress: 0.5), 1, accuracy: 1e-9)
        XCTAssertEqual(LL.glowLevel(base: 0.2, peak: 1, progress: 1), 0.2, accuracy: 1e-6)
        // 底层比峰值还亮时不会变暗
        XCTAssertEqual(LL.glowLevel(base: 0.9, peak: 0.5, progress: 0.5), 0.9, accuracy: 1e-9)
    }

    // MARK: 状态优先级

    func testSourcePriority() {
        func r(quiet: Bool = false, reminding: Bool = false, meeting: Bool = false,
               agent: Bool = false, music: Bool = false, breathing: Bool = false) -> LL.Source {
            LL.resolveSource(quiet: quiet, reminding: reminding, meeting: meeting,
                             agentWorking: agent, music: music, breathing: breathing)
        }
        XCTAssertEqual(r(), .steady)
        XCTAssertEqual(r(breathing: true), .breathe)
        XCTAssertEqual(r(music: true, breathing: true), .music)
        XCTAssertEqual(r(agent: true, music: true, breathing: true), .agent)
        XCTAssertEqual(r(meeting: true, agent: true, music: true), .meeting)
        // 提醒时状态先停下（会议除外：会议中提醒排队）
        XCTAssertEqual(r(reminding: true, agent: true, breathing: true), .steady)
        XCTAssertEqual(r(reminding: true, meeting: true), .meeting)
        // 夜间 / 合盖安静时什么都不显示
        XCTAssertEqual(r(quiet: true, meeting: true, agent: true), .steady)
    }

    // MARK: 曲线

    func testBreathePhaseMatchesCurrentLevelOnRisingSide() {
        let (lo, hi) = LL.breatheRange(agent: true, manualMax: 0.5)
        for f in [0.05, 0.1, 0.3, 0.5] {
            let p = LL.breathePhase(matching: f, lo: lo, hi: hi)
            XCTAssertLessThanOrEqual(p, 0.5)   // 在变亮的那半段
            XCTAssertEqual(Curves.breathePerceptual(phase: p, min: lo, max: hi), f, accuracy: 1e-6)
        }
        // 超出范围时夹到两端
        XCTAssertEqual(LL.breathePhase(matching: 0.9, lo: lo, hi: hi), 0.5, accuracy: 1e-9)
        XCTAssertEqual(LL.breathePhase(matching: 0, lo: lo, hi: hi), 0, accuracy: 1e-9)
    }

    func testAgentBreathingNeverFullyDark() {
        let (lo, hi) = LL.breatheRange(agent: true, manualMax: 0.5)
        XCTAssertGreaterThan(lo, 0)
        XCTAssertEqual(hi, 0.6)
        XCTAssertEqual(LL.breatheRange(agent: false, manualMax: 0.7).lo, 0)
    }

    func testMeetingBlinksOncePerPeriod() {
        XCTAssertEqual(LL.meetingLevel(brightness: 0.6, clock: 1), 0.6)
        XCTAssertEqual(LL.meetingLevel(brightness: 0.6, clock: 4.7), 0.6)
        XCTAssertLessThan(LL.meetingLevel(brightness: 0.6, clock: 5.4), 0.6)    // 眨眼中
        XCTAssertEqual(LL.meetingLevel(brightness: 0.6, clock: 6.0), 0.6, accuracy: 1e-6)
    }

    func testAckDarknessShape() {
        XCTAssertEqual(LL.ackDarkness(elapsed: 0, total: 5), 0)
        XCTAssertEqual(LL.ackDarkness(elapsed: 2, total: 5), 1)         // 中间完全熄灭
        XCTAssertLessThan(LL.ackDarkness(elapsed: 4.8, total: 5), 1)    // 结尾开始淡回
        XCTAssertEqual(LL.ackDarkness(elapsed: 5, total: 5), 0)
    }
}
