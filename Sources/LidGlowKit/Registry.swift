import Foundation
import IOKit

/// IORegistry 的小工具：按名字找设备、读属性
enum Registry {
    /// 按名字找设备，例如 "bklb-backlight"。找不到返回 nil。
    static func find(_ name: String) -> io_service_t? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching(name))
        return s == 0 ? nil : s
    }

    static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// 读整数属性。有的属性存成数字，有的存成 4 字节小端的 data（例如 default-hz = <a8610000>）
    static func int(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        switch property(entry, key) {
        case let n as NSNumber:
            return n.intValue
        case let d as Data where d.count >= 4:
            return d.prefix(4).enumerated().reduce(0) { $0 | (Int($1.element) << (8 * $1.offset)) }
        default:
            return nil
        }
    }

    /// 读一串 16.16 定点数（每 4 字节一个，小端），例如 nits-to-pwm-percentage-part1
    static func fixedArray(_ entry: io_registry_entry_t, _ key: String) -> [Double]? {
        guard let d = property(entry, key) as? Data, d.count >= 4 else { return nil }
        let bytes = [UInt8](d)
        return stride(from: 0, to: bytes.count - 3, by: 4).map { i in
            let raw = UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24
            return Double(raw) / 65536
        }
    }

    /// 列出某个类的所有设备名，例如所有 AppleARMPWMDevice
    static func names(ofClass className: String) -> [String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var result: [String] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            var buf = [CChar](repeating: 0, count: 128)
            if IORegistryEntryGetName(entry, &buf) == KERN_SUCCESS {
                result.append(String(cString: buf))
            }
            IOObjectRelease(entry)
        }
        return result
    }
}
