import Foundation

/// 中英双语：界面按系统语言自动选择（系统首选语言是中文就显示中文，否则显示英文）。
/// 也可以用环境变量 LIDGLOW_LANG=zh / en，或在 App 的 UserDefaults 里设 LidGlowLanguage 强制指定。
///
/// 用法：L("中文", "English")。两种语言的文字写在同一个地方，改的时候不会漏掉其中一个。
public enum Lang {
    public static let isChinese: Bool = {
        if let forced = ProcessInfo.processInfo.environment["LIDGLOW_LANG"] { return forced.hasPrefix("zh") }
        if let forced = UserDefaults.standard.string(forKey: "LidGlowLanguage") { return forced.hasPrefix("zh") }
        return (Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
    }()
}

/// 返回当前语言的文字
public func L(_ zh: String, _ en: String) -> String {
    Lang.isChinese ? zh : en
}
