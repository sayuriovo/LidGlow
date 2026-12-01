import Foundation
import CoreMediaIO
import CoreAudio
import CoreGraphics
import CoreServices
import IOKit

/// 读系统状态的小工具。全部只读，不需要额外权限（DEVLOG 2026-12-01 已验证）。
enum SystemStatus {
    /// 有没有任何摄像头正在被使用（不读取画面，只看"是否在用"）
    static var cameraInUse: Bool {
        var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == 0, size > 0 else { return false }
        var ids = [CMIODeviceID](repeating: 0, count: Int(size) / MemoryLayout<CMIODeviceID>.size)
        var used: UInt32 = 0
        CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &ids)
        return ids.contains { id in
            var running: UInt32 = 0
            var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var u: UInt32 = 0
            CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &u, &running)
            return running != 0
        }
    }

    /// 有没有任何麦克风正在被使用（不录音，只看"是否在用"）
    static var microphoneInUse: Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == 0, size > 0 else { return false }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)
        return ids.contains { id in
            var sa = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var ss: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &sa, 0, nil, &ss)
            guard ss > 0 else { return false }   // 没有输入流，不是麦克风
            var running: UInt32 = 0
            var rs = UInt32(MemoryLayout<UInt32>.size)
            var ra = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectGetPropertyData(id, &ra, 0, nil, &rs, &running)
            return running != 0
        }
    }

    /// 距离上次键盘 / 触摸板 / 鼠标操作过了多少秒（只有一个数字，不知道你按了什么）
    static var secondsSinceLastInput: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// 盖子是否合上
    static var lidClosed: Bool {
        let pm = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(pm) }
        let v = IORegistryEntryCreateCFProperty(pm, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (v as? Bool) ?? false
    }
}

/// 监视文件夹：有新文件写完（大小连续几秒不再变化）时回调。
/// 用来发现"视频导出完成""渲染完成"——不管用的是哪个软件，只要文件输出到这些文件夹就能发现。
final class FolderWatcher {
    var onFileFinished: (URL) -> Void = { _ in }

    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "lidglow.folderwatch")
    private var pending: [String: (size: Int64, stableFor: Double)] = [:]
    private var reported: Set<String> = []
    private var pollTimer: DispatchSourceTimer?
    private var extensions: Set<String> = []
    /// 文件大小连续多少秒不变，才算写完
    private let settleSeconds: Double = 5

    func start(folders: [URL], extensions: [String]) {
        stop()
        let exts = Set(extensions.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }.filter { !$0.isEmpty })
        let paths = folders.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        guard !paths.isEmpty, !exts.isEmpty else { return }
        queue.async { self.extensions = exts }

        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
            guard let info else { return }
            let me = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String] ?? []
            me.noticed(paths.prefix(count).map { $0 })
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(nil, callback, &context, paths as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags) else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        FSEventStreamStart(s)
        stream = s

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.poll(dt: 1) }
        timer.resume()
        pollTimer = timer
    }

    func stop() {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
        pollTimer?.cancel()
        pollTimer = nil
        queue.async { self.pending.removeAll() }
    }

    /// 在 queue 上调用
    private func noticed(_ paths: [String]) {
        for p in paths {
            let url = URL(fileURLWithPath: p)
            let name = url.lastPathComponent
            // 跳过隐藏文件、临时文件
            if name.hasPrefix(".") || ["tmp", "part", "download", "crdownload"].contains(url.pathExtension.lowercased()) { continue }
            guard extensions.contains(url.pathExtension.lowercased()), !reported.contains(p) else { continue }
            pending[p] = (size: -1, stableFor: 0)
        }
    }

    private func poll(dt: Double) {
        for (path, state) in pending {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value else {
                pending.removeValue(forKey: path)   // 文件没了（被移动或删除）
                continue
            }
            if size > 0, size == state.size {
                let stable = state.stableFor + dt
                if stable >= settleSeconds {
                    pending.removeValue(forKey: path)
                    reported.insert(path)
                    let url = URL(fileURLWithPath: path)
                    DispatchQueue.main.async { self.onFileFinished(url) }
                } else {
                    pending[path] = (size, stable)
                }
            } else {
                pending[path] = (size, 0)
            }
        }
    }
}
