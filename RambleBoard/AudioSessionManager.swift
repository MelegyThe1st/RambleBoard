import AVFoundation
import Foundation

public enum AudioCaptureError: LocalizedError {
    case permissionDenied
    case sessionNotActive
    case converterUnavailable
    case recordingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone permission is required. Enable it in iOS Settings -> RambleBoard."
        case .sessionNotActive:
            return "Audio session is not active. Start a Ramble Session first."
        case .converterUnavailable:
            return "Could not configure the audio converter for the current microphone."
        case .recordingFailed(let detail):
            return "Recording failed: \(detail)"
        }
    }
}

public struct RecordedAudioClip: Sendable {
    public let data: Data
    public let mimeType: String
    public let durationSeconds: Double
}

/// Manages a sanctioned iOS background audio session (AVAudioSession + AVAudioEngine)
/// so the user can start a Ramble Session and dictate from the custom keyboard extension
/// without leaving the app they are typing in.
///
/// Privacy guarantee: When the session is armed (`isSessionRunning == true`) but not actively
/// recording (`isCapturing == false`), incoming audio buffers are immediately discarded and
/// never written to disk or sent over the network.
public final class AudioSessionManager {
    public var onMeterLevel: (([Float]) -> Void)?
    public var onSessionInterrupted: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let writerQueue = DispatchQueue(label: "com.rambleboard.audio.writer", qos: .userInitiated)
    private let targetFormat: AVAudioFormat

    private var isTapInstalled = false
    private var isCapturing = false
    private var outputFile: AVAudioFile?
    private var outputURL: URL?
    private var converter: AVAudioConverter?
    private var captureStartDate: Date?

    private var recentLevels: [Float] = Array(repeating: 0.08, count: 16)
    private var lastMeterPublishTime: CFTimeInterval = 0

    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?

    public private(set) var isSessionRunning = false

    public init() {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ) else {
            fatalError("Failed to create 16 kHz mono PCM format")
        }
        self.targetFormat = format
        registerNotifications()
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
        stopSession()
    }

    // MARK: - Permissions

    public var hasMicrophonePermission: Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    public func requestMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await AVAudioApplication.requestRecordPermission()
        @unknown default:
            return false
        }
    }

    // MARK: - Background Session Lifecycle

    public func startSession() throws {
        guard hasMicrophonePermission else {
            throw AudioCaptureError.permissionDenied
        }
        if isSessionRunning, engine.isRunning {
            return
        }

        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
        )
        try audioSession.setActive(true, options: [])

        installInputTapIfNeeded()
        engine.prepare()
        try engine.start()
        isSessionRunning = true
    }

    public func stopSession() {
        writerQueue.sync {
            self.isCapturing = false
            self.outputFile = nil
            self.converter = nil
            if let url = self.outputURL {
                try? FileManager.default.removeItem(at: url)
                self.outputURL = nil
            }
        }

        if isTapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            isTapInstalled = false
        }
        if engine.isRunning {
            engine.stop()
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isSessionRunning = false
    }

    // MARK: - Active Capture

    public func beginCapture() throws {
        if !isSessionRunning || !engine.isRunning {
            try startSession()
        }

        let inputFormat = engine.inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioCaptureError.recordingFailed("No active microphone input format detected.")
        }

        guard let audioConverter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioCaptureError.converterUnavailable
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ramble_\(UUID().uuidString).wav")

        let file = try AVAudioFile(
            forWriting: tempURL,
            settings: targetFormat.settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )

        writerQueue.sync {
            self.converter = audioConverter
            self.outputFile = file
            self.outputURL = tempURL
            self.captureStartDate = Date()
            self.recentLevels = Array(repeating: 0.08, count: 16)
            self.isCapturing = true
        }
    }

    public func finishCapture() throws -> RecordedAudioClip {
        var capturedURL: URL?
        var duration: Double = 0

        writerQueue.sync {
            self.isCapturing = false
            self.outputFile = nil
            self.converter = nil
            capturedURL = self.outputURL
            self.outputURL = nil
            if let start = self.captureStartDate {
                duration = Date().timeIntervalSince(start)
            }
            self.captureStartDate = nil
        }

        guard let fileURL = capturedURL else {
            throw AudioCaptureError.recordingFailed("No recording was in progress.")
        }
        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }

        let data = try Data(contentsOf: fileURL)
        return RecordedAudioClip(
            data: data,
            mimeType: "audio/wav",
            durationSeconds: max(0.1, duration)
        )
    }

    public func cancelCapture() {
        writerQueue.sync {
            self.isCapturing = false
            self.outputFile = nil
            self.converter = nil
            self.captureStartDate = nil
            if let url = self.outputURL {
                try? FileManager.default.removeItem(at: url)
                self.outputURL = nil
            }
        }
    }

    // MARK: - Engine Tap & Audio Conversion

    private func installInputTapIfNeeded() {
        let inputNode = engine.inputNode
        if isTapInstalled {
            inputNode.removeTap(onBus: 0)
            isTapInstalled = false
        }

        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { return }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.handleInputBuffer(buffer)
        }
        isTapInstalled = true
    }

    private func handleInputBuffer(_ buffer: AVAudioPCMBuffer) {
        writerQueue.async { [weak self] in
            guard let self, self.isCapturing,
                  let converter = self.converter,
                  let outputFile = self.outputFile else {
                // Idle armed session: discard audio immediately without storing anything.
                return
            }

            let level = self.computeNormalizedRMS(buffer: buffer)
            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastMeterPublishTime >= 0.08 {
                self.lastMeterPublishTime = now
                self.recentLevels.removeFirst()
                self.recentLevels.append(level)
                let snapshot = self.recentLevels
                DispatchQueue.main.async {
                    self.onMeterLevel?(snapshot)
                }
            }

            let ratio = self.targetFormat.sampleRate / buffer.format.sampleRate
            let capacity = max(1, AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
            guard let converted = AVAudioPCMBuffer(
                pcmFormat: self.targetFormat,
                frameCapacity: capacity
            ) else {
                return
            }

            var provided = false
            var convError: NSError?
            let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return buffer
            }

            let status = converter.convert(to: converted, error: &convError, withInputFrom: inputBlock)
            if status != .error, convError == nil, converted.frameLength > 0 {
                try? outputFile.write(from: converted)
            }
        }
    }

    private func computeNormalizedRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.08 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0.08 }

        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameLength))
        let db = 20 * log10(max(rms, 0.0001))
        // Map -55 dB ... -8 dB into 0.08 ... 1.0
        let normalized = (db + 55.0) / 47.0
        return min(1.0, max(0.08, normalized))
    }

    // MARK: - Audio Session Notifications

    private func registerNotifications() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
                return
            }
            if type == .began {
                self.cancelCapture()
                self.stopSession()
                self.onSessionInterrupted?("Ramble Session paused because another app or call used the microphone.")
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, self.isSessionRunning,
                  let info = notification.userInfo,
                  let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else {
                return
            }
            if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable {
                // Reinstall tap cleanly when AirPods or headphones connect/disconnect.
                if !self.isCapturing {
                    self.installInputTapIfNeeded()
                    if !self.engine.isRunning {
                        try? self.engine.start()
                    }
                }
            }
        }
    }
}
