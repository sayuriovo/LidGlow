import Foundation
import LidGlowKit
import ScreenCaptureKit
import CoreMedia

/// 音乐律动：用 ScreenCaptureKit 读取系统正在播放的声音（不用麦克风、不保存任何音频），
/// 只取低频（鼓点、贝斯）的音量，给灯效用。
///
/// 处理方式（每个采样点都算，所以输出是连续平滑的，不会一段一段地跳）：
/// 1. 两级低通滤波（约 120 Hz），只留下鼓点和贝斯
/// 2. 包络跟随器 fast：声音变大时 3 毫秒内跟上，变小时约 90 毫秒回落 → 反映"这一下有多响"
/// 3. 慢速平均 slow：约 1.2 秒的平均音量 → 反映"最近整体有多响"
/// 调用方用 fast 和 slow 的比值找出鼓点（瞬间比平时响很多的地方）。
final class MusicCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private let audioQueue = DispatchQueue(label: "lidglow.music.audio")
    private let lock = NSLock()
    private var _fast: Double = 0
    private var _slow: Double = 0
    // 以下只在 audioQueue 上使用
    private var lp1: Float = 0, lp2: Float = 0, env: Float = 0, avg: Float = 0

    private static let sampleRate: Float = 48_000
    private static func coef(seconds: Float) -> Float { 1 - exp(-1 / (seconds * sampleRate)) }
    private static let lowpass: Float = 1 - exp(-2 * Float.pi * 120 / sampleRate)
    private static let attack = coef(seconds: 0.003)
    private static let release = coef(seconds: 0.09)
    private static let slowCoef = coef(seconds: 1.2)

    /// (这一刻的低频响度, 最近约 1.2 秒的平均低频响度)
    var levels: (fast: Double, slow: Double) {
        lock.lock(); defer { lock.unlock() }
        return (_fast, _slow)
    }

    var isRunning: Bool { stream != nil }

    /// 开始抓取。第一次会触发系统的"屏幕与系统录音"权限请求。
    func start() async throws {
        guard stream == nil else { return }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw NSError(domain: "LidGlow", code: 1, userInfo: [NSLocalizedDescriptionKey: L("找不到显示器", "No display found")])
        }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let cfg = SCStreamConfiguration()
        cfg.capturesAudio = true
        cfg.excludesCurrentProcessAudio = true
        cfg.sampleRate = 48_000
        cfg.channelCount = 1
        // 画面我们不需要：设成最小尺寸、每秒 1 帧，几乎不占资源
        cfg.width = 2
        cfg.height = 2
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: audioQueue)
        try await s.startCapture()
        stream = s
    }

    func stop() async {
        guard let s = stream else { return }
        stream = nil
        try? await s.stopCapture()
        resetLevel()
    }

    private func resetLevel() {
        lock.withLock { _fast = 0; _slow = 0 }
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        try? sampleBuffer.withAudioBufferList { list, _ in
            guard let buffer = list.first, let data = buffer.mData else { return }
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            guard count > 0 else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            var a = lp1, b = lp2, e = env, s = avg
            for i in 0..<count {
                a += Self.lowpass * (samples[i] - a)       // 两级低通
                b += Self.lowpass * (a - b)
                let r = abs(b)
                e += (r > e ? Self.attack : Self.release) * (r - e)   // 包络跟随
                s += Self.slowCoef * (e - s)               // 慢速平均
            }
            lp1 = a; lp2 = b; env = e; avg = s
            lock.withLock { _fast = Double(e); _slow = Double(s) }
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        self.stream = nil
        resetLevel()
    }
}
