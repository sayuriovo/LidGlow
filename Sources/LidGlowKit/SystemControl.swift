import Foundation
import ObjectiveC

/// 通过系统自己（CoreBrightness）来控制 logo 亮度：不跟系统抢，所以不闪，而且程序退出后系统仍会维持。
///
/// 原理（DEVLOG 测试 7、8）：系统按"屏幕尼特 → logo 尼特"的对照表算出 logo 亮度，
/// 再按环境光限制在一个范围内。我们把对照表改成平坦的（不管屏幕多亮都是同一个值），
/// 再把环境光限制放宽到 0 ~ 1000 尼特，系统就会自己把 logo 维持在我们想要的亮度。
/// 对照表给 0 时系统会直接关灯。
///
/// 修改前会把三张原始表备份到 ~/Library/Application Support/LidGlow/system-tables-backup.plist，
/// restore() 会写回并逐一核对，成功后才删除备份。
public final class SystemControl {
    public static let mappingKey = "LEPWMBrightnessNitsMapping"
    public static let minKey = "LEPWMLuxToMinNitsRestrictionMapping"
    public static let maxKey = "LEPWMLuxToMaxNitsRestrictionMapping"
    public static let tableKeys = [mappingKey, minKey, maxKey]

    static let frameworkPath = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
    static let className = "BrightnessSystemClient"
    /// 在 macOS 27.2.1 上看到的方法签名
    static let expectedSignatures: [String: String] = [
        "copyPropertyForKey:": "@24@0:8@16",
        "setProperty:forKey:": "B32@0:8@16@24",
    ]

    public static var backupURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LidGlow/system-tables-backup.plist")
    }

    private let cls: NSObject.Type
    private let client: NSObject

    /// 检查类和方法签名（只读，不创建对象）
    public static func check() -> (available: Bool, details: [String]) {
        guard dlopen(frameworkPath, RTLD_NOW) != nil else { return (false, [L("无法加载 CoreBrightness", "Could not load CoreBrightness")]) }
        guard let cls = NSClassFromString(className) else { return (false, [L("找不到类 \(className)", "Class not found: \(className)")]) }
        var ok = true
        var details: [String] = []
        for (sel, expected) in expectedSignatures.sorted(by: { $0.key < $1.key }) {
            guard let m = class_getInstanceMethod(cls, NSSelectorFromString(sel)) else {
                ok = false; details.append(L("缺少方法 \(sel)", "Missing method \(sel)")); continue
            }
            let actual = method_getTypeEncoding(m).map { String(cString: $0) } ?? "?"
            if actual == expected { details.append(L("\(sel) 签名一致", "\(sel) signature matches")) } else {
                ok = false; details.append(L("\(sel) 签名变了：\(actual)（预期 \(expected)）", "\(sel) signature changed: \(actual) (expected \(expected))"))
            }
        }
        return (ok, details)
    }

    public init?() {
        guard Self.check().available, let c = NSClassFromString(Self.className) as? NSObject.Type else { return nil }
        cls = c
        client = c.init()
        // 三张表都读得到，才算可用
        guard readTables() != nil else { return nil }
    }

    // MARK: 读写系统属性

    func read(_ key: String) -> AnyObject? {
        client.perform(NSSelectorFromString("copyPropertyForKey:"), with: key)?.takeRetainedValue()
    }

    private typealias SetFn = @convention(c) (AnyObject, Selector, AnyObject, AnyObject) -> Bool
    func write(_ value: AnyObject, _ key: String) -> Bool {
        let sel = NSSelectorFromString("setProperty:forKey:")
        guard let m = class_getInstanceMethod(cls, sel) else { return false }
        return unsafeBitCast(method_getImplementation(m), to: SetFn.self)(client, sel, value, key as NSString)
    }

    public func readTables() -> [String: NSArray]? {
        var result: [String: NSArray] = [:]
        for k in Self.tableKeys {
            guard let t = read(k) as? NSArray, t.count > 0 else { return nil }
            result[k] = t
        }
        return result
    }

    /// 系统当前实际给 logo 的亮度（尼特）
    public var appliedNits: Double? {
        ((read("LEPWMState") as? NSDictionary)?["AppliedNits"] as? NSNumber)?.doubleValue
    }

    /// 系统的 logo 模式（官方关灯命令写的是 0；默认看到的是 2）
    public var backlightMode: Int? {
        (read("LEBacklightMode") as? NSNumber)?.intValue
    }

    // MARK: 备份

    public static func loadBackup() -> [String: NSArray]? {
        guard let data = try? Data(contentsOf: backupURL),
              let obj = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: NSArray],
              tableKeys.allSatisfy({ obj[$0] != nil }) else { return nil }
        return obj
    }

    static func saveBackup(_ tables: [String: NSArray]) throws {
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: tables as NSDictionary, format: .xml, options: 0)
        try data.write(to: backupURL, options: .atomic)
    }

    /// 系统的表是不是被我们改过（有备份，且当前的表和备份不一样）
    public var isModified: Bool {
        guard let backup = Self.loadBackup(), let now = readTables() else { return false }
        return Self.tableKeys.contains { !(now[$0]?.isEqual(backup[$0]!) ?? false) }
    }

    // MARK: 控制

    /// 让系统把 logo 维持在 nits 尼特；0 = 关灯。
    /// 注意：系统要等下一次重新计算（例如屏幕亮度变化）才会按新表调整，
    /// 所以调用方最好再直接写一次 PWM，让 logo 立刻到位。
    public func apply(nits: Double) throws {
        if Self.loadBackup() == nil {
            guard let current = readTables() else { throw LogoLightError.systemControlFailed(L("读不到系统的对照表", "Could not read the system tables")) }
            try Self.saveBackup(current)
        }
        guard let backup = Self.loadBackup() else { throw LogoLightError.systemControlFailed(L("备份失败", "Backup failed")) }
        let target = max(0, min(nits, 1000))
        let changes: [(String, NSArray)] = [
            (Self.minKey, Self.mapTable(backup[Self.minKey]!) { _ in 0 }),
            (Self.maxKey, Self.mapTable(backup[Self.maxKey]!) { _ in 1000 }),
            // 屏幕全黑（0 尼特）时 logo 也灭，和系统原本的行为一致
            (Self.mappingKey, Self.mapTable(backup[Self.mappingKey]!) { x in x == 0 ? 0 : target }),
        ]
        for (key, table) in changes where !write(table, key) {
            throw LogoLightError.systemControlFailed(L("系统拒绝修改 \(key)", "The system refused to change \(key)"))
        }
    }

    /// 把三张表写回备份里的原值，逐一核对，全部一致后删除备份
    public func restore() throws {
        guard let backup = Self.loadBackup() else { return }   // 没备份说明没改过
        var failed: [String] = []
        for k in Self.tableKeys {
            let ok = write(Self.floatTable(backup[k]!), k)
            let same = (read(k) as? NSArray)?.isEqual(backup[k]!) ?? false
            if !ok || !same { failed.append(k) }
        }
        if failed.isEmpty {
            try? FileManager.default.removeItem(at: Self.backupURL)
        } else {
            throw LogoLightError.systemControlFailed(L("这些表没能恢复：", "These tables could not be restored: ") + failed.joined(separator: ", ") + L("。备份仍保存在 ", ". The backup is still at ") + Self.backupURL.path)
        }
    }

    /// 把一张 [(x, y)] 表的 y 全部换成 f(x)，保留原来的 x。
    /// 系统原表里的数字是 Float；备份文件读回来会变成 Double，所以这里统一转回 Float，保持和原表同一种类型。
    static func mapTable(_ table: NSArray, _ f: (Double) -> Double) -> NSArray {
        table.map { item -> NSArray in
            let pair = item as! NSArray
            let x = (pair[0] as! NSNumber).doubleValue
            return [NSNumber(value: Float(x)), NSNumber(value: Float(f(x)))] as NSArray
        } as NSArray
    }

    /// 原样复制一张表，只把数字类型统一成 Float（恢复原表时用）
    static func floatTable(_ table: NSArray) -> NSArray {
        mapTable(table) { x in
            // 找到这一行原来的 y
            for item in table {
                let pair = item as! NSArray
                if (pair[0] as! NSNumber).doubleValue == x { return (pair[1] as! NSNumber).doubleValue }
            }
            return 0
        }
    }
}
