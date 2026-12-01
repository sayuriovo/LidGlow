import XCTest
@testable import LidGlowKit

final class CalibrationTests: XCTestCase {
    // 本机读出的校准表：尼特 10…1000 对应 1%…100%
    let cal = Calibration(nits: [10, 20, 50, 100, 200, 500, 600, 1000],
                          percents: [1, 2, 5, 10, 20, 50, 60, 100])

    func testRoundTrip() {
        for f in stride(from: 0.0, through: 1.0, by: 0.05) {
            XCTAssertEqual(cal.fraction(forNits: cal.nits(forFraction: f)), f, accuracy: 1e-9)
        }
    }

    func testKnownPoints() {
        XCTAssertEqual(cal.nits(forFraction: 0), 0)
        XCTAssertEqual(cal.nits(forFraction: 0.5), 500, accuracy: 1e-9)
        XCTAssertEqual(cal.nits(forFraction: 1), 1000, accuracy: 1e-9)
        XCTAssertEqual(cal.nits(forFraction: 2), 1000, accuracy: 1e-9)   // 超出范围会被夹住
        XCTAssertEqual(cal.fraction(forNits: 163), 0.163, accuracy: 1e-9)
    }

    func testMapTableKeepsXAndReplacesY() {
        let table: NSArray = [[0, 0], [0.1, 12.5], [600, 1000]] as NSArray
        let flat = SystemControl.mapTable(table) { x in x == 0 ? 0 : 300 }
        XCTAssertEqual(((flat[0] as! NSArray)[1] as! NSNumber).doubleValue, 0)
        // 数字统一存成 Float（和系统原表一致），所以 0.1 会变成 0.1 的 Float 精度
        XCTAssertEqual(((flat[1] as! NSArray)[0] as! NSNumber).doubleValue, 0.1, accuracy: 1e-6)
        XCTAssertEqual(((flat[2] as! NSArray)[1] as! NSNumber).doubleValue, 300)
    }

    func testFloatTableKeepsValues() {
        // 模拟从备份文件读回来的 Double 表
        let backup: NSArray = [[0.0, 0.0], [0.1, 12.5], [16.84, 12.5], [3.402823e38, 1000.0]] as NSArray
        let restored = SystemControl.floatTable(backup)
        XCTAssertEqual(restored.count, backup.count)
        for (r, b) in zip(restored, backup) {
            let rp = r as! NSArray, bp = b as! NSArray
            XCTAssertEqual(Float((rp[0] as! NSNumber).doubleValue), Float((bp[0] as! NSNumber).doubleValue))
            XCTAssertEqual(Float((rp[1] as! NSNumber).doubleValue), Float((bp[1] as! NSNumber).doubleValue))
        }
    }
}
