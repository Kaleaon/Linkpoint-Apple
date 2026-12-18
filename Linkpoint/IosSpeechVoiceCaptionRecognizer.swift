// Linkpoint for iOS — concrete on-device SFSpeechRecognizer client for
// incoming WebRTC playout live captions.
//
// Excluded from pure-Swift `Package.swift` `LinkpointCore` so `swift test`
// compiles cleanly on Linux and macOS without `Speech` framework dependencies.
// Always enforces `requiresOnDeviceRecognition = true` so remote voice audio
// never leaves the device.

import Foundation

#if canImport(AVFoundation) && canImport(Speech)
    import AVFoundation
    import Speech

    /// Concrete `VoiceCaptionRecognizerClient` backed by `SFSpeechRecognizer` and
    /// `SFSpeechAudioBufferRecognitionRequest` with strictly on-device recognition
    /// and automatic rolling restarts before Apple's 60-second recognition task limit.
    final class IosSpeechVoiceCaptionRecognizer: VoiceCaptionRecognizerClient, @unchecked Sendable {
        private static let pumpIntervalMs: Int = 40
        private static let maxSourceDrainBytes: Int = 16_384

        private let queue = DispatchQueue(
            label: "app.linkpoint.voice-captions.speech",
            qos: .userInitiated
        )
        private let rollingRestartIntervalSeconds: TimeInterval

        private var isRunning: Bool = false
        private var sessionGeneration: UInt64 = 0
        private var activeRecognizer: SFSpeechRecognizer?
        private var activeRequest: SFSpeechAudioBufferRecognitionRequest?
        private var activeTask: SFSpeechRecognitionTask?
        private var activeRingBuffer: VoiceCaptionPcmRingBuffer?
        private weak var activeDelegate: (any VoiceCaptionRecognizerDelegate)?
        private var pumpTimer: DispatchSourceTimer?
        private var rollingTimer: DispatchSourceTimer?
        private let pcm16kFormat: AVAudioFormat?

        init(rollingRestartIntervalSeconds: TimeInterval = VoiceLiveCaptionController.defaultRollingRestartSeconds) {
            self.rollingRestartIntervalSeconds = max(10.0, rollingRestartIntervalSeconds)
            self.pcm16kFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Double(VoiceCaptionPcmRingBuffer.targetSampleRateHz),
                channels: AVAudioChannelCount(VoiceCaptionPcmRingBuffer.targetChannelCount),
                interleaved: true
            )
        }

        deinit {
            pumpTimer?.cancel()
            rollingTimer?.cancel()
            activeRequest?.endAudio()
            activeTask?.cancel()
        }

        func isOnDeviceSupported(for locale: Locale) -> Bool {
            guard let recognizer = SFSpeechRecognizer(locale: locale) else {
                return false
            }
            return recognizer.supportsOnDeviceRecognition
        }

        func authorizationStatus() -> VoiceCaptionAuthorizationStatus {
            Self.mapAuthorizationStatus(SFSpeechRecognizer.authorizationStatus())
        }

        func requestAuthorization(_ completion: @escaping @Sendable (VoiceCaptionAuthorizationStatus) -> Void) {
            SFSpeechRecognizer.requestAuthorization { status in
                completion(Self.mapAuthorizationStatus(status))
            }
        }

        func start(
            locale: Locale,
            ringBuffer: VoiceCaptionPcmRingBuffer,
            delegate: any VoiceCaptionRecognizerDelegate
        ) {
            queue.async { [weak self] in
                guard let self else { return }
                self.teardownSessionOnQueue()
                self.sessionGeneration &+= 1
                let generation = self.sessionGeneration
                self.isRunning = true
                self.activeRingBuffer = ringBuffer
                self.activeDelegate = delegate

                guard let recognizer = SFSpeechRecognizer(locale: locale),
                      recognizer.supportsOnDeviceRecognition
                else {
                    self.isRunning = false
                    delegate.recognizerDidFail(.languageUnavailable, recoverable: false)
                    return
                }

                guard recognizer.isAvailable else {
                    self.isRunning = false
                    delegate.recognizerDidFail(.unavailable, recoverable: false)
                    return
                }

                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = true
                request.addsPunctuation = true

                self.activeRecognizer = recognizer
                self.activeRequest = request

                let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    guard let self else { return }
                    self.queue.async { [weak self] in
                        guard let self, self.isRunning, self.sessionGeneration == generation else {
                            return
                        }
                        if let result {
                            let transcript = result.bestTranscription.formattedString
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if !transcript.isEmpty {
                                if result.isFinal {
                                    self.activeDelegate?.recognizerDidEmitFinal(transcript)
                                } else {
                                    self.activeDelegate?.recognizerDidEmitPartial(transcript)
                                }
                            }
                            if result.isFinal {
                                self.activeDelegate?.recognizerDidRequestRollingRestart()
                            }
                            return
                        }
                        if let nsError = error as NSError? {
                            let mapped = VoiceCaptionErrorMapper.mapSpeechError(
                                domain: nsError.domain,
                                code: nsError.code
                            )
                            self.activeDelegate?.recognizerDidFail(mapped.error, recoverable: mapped.recoverable)
                            if mapped.recoverable {
                                self.activeDelegate?.recognizerDidRequestRollingRestart()
                            }
                        }
                    }
                }
                self.activeTask = task
                self.startPumpTimerOnQueue(generation: generation)
                self.startRollingRestartTimerOnQueue(generation: generation)
            }
        }

        func stop() {
            queue.async { [weak self] in
                guard let self else { return }
                self.sessionGeneration &+= 1
                self.isRunning = false
                self.teardownSessionOnQueue()
                self.activeRingBuffer = nil
                self.activeDelegate = nil
            }
        }

        func release() {
            stop()
        }

        // MARK: - Queue-confined helpers

        private func startPumpTimerOnQueue(generation: UInt64) {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(
                deadline: .now() + .milliseconds(Self.pumpIntervalMs),
                repeating: .milliseconds(Self.pumpIntervalMs),
                leeway: .milliseconds(10)
            )
            timer.setEventHandler { [weak self] in
                guard let self,
                      self.isRunning,
                      self.sessionGeneration == generation,
                      let ringBuffer = self.activeRingBuffer,
                      let request = self.activeRequest,
                      let format = self.pcm16kFormat
                else {
                    return
                }
                let samples = ringBuffer.drainMono16kHz(maxSourceBytes: Self.maxSourceDrainBytes)
                guard !samples.isEmpty else { return }
                let frameCapacity = AVAudioFrameCount(samples.count)
                guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCapacity),
                      let channelData = pcmBuffer.int16ChannelData
                else {
                    return
                }
                pcmBuffer.frameLength = frameCapacity
                samples.withUnsafeBufferPointer { src in
                    guard let base = src.baseAddress else { return }
                    channelData[0].update(from: base, count: samples.count)
                }
                request.append(pcmBuffer)
            }
            pumpTimer = timer
            timer.resume()
        }

        private func startRollingRestartTimerOnQueue(generation: UInt64) {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            let delayMs = Int((rollingRestartIntervalSeconds * 1000.0).rounded())
            timer.schedule(
                deadline: .now() + .milliseconds(delayMs),
                leeway: .milliseconds(250)
            )
            timer.setEventHandler { [weak self] in
                guard let self, self.isRunning, self.sessionGeneration == generation else {
                    return
                }
                self.activeDelegate?.recognizerDidRequestRollingRestart()
            }
            rollingTimer = timer
            timer.resume()
        }

        private func teardownSessionOnQueue() {
            pumpTimer?.cancel()
            pumpTimer = nil
            rollingTimer?.cancel()
            rollingTimer = nil
            activeRequest?.endAudio()
            activeRequest = nil
            activeTask?.cancel()
            activeTask = nil
            activeRecognizer = nil
        }

        private static func mapAuthorizationStatus(
            _ status: SFSpeechRecognizerAuthorizationStatus
        ) -> VoiceCaptionAuthorizationStatus {
            switch status {
            case .notDetermined:
                return .notDetermined
            case .authorized:
                return .authorized
            case .denied:
                return .denied
            case .restricted:
                return .restricted
            @unknown default:
                return .denied
            }
        }
    }
#else
    /// Fallback no-op recognizer for platforms without Apple `Speech` framework.
    final class IosSpeechVoiceCaptionRecognizer: VoiceCaptionRecognizerClient, @unchecked Sendable {
        func isOnDeviceSupported(for locale: Locale) -> Bool {
            _ = locale
            return false
        }

        func authorizationStatus() -> VoiceCaptionAuthorizationStatus {
            .restricted
        }

        func requestAuthorization(_ completion: @escaping @Sendable (VoiceCaptionAuthorizationStatus) -> Void) {
            completion(.restricted)
        }

        func start(
            locale: Locale,
            ringBuffer: VoiceCaptionPcmRingBuffer,
            delegate: any VoiceCaptionRecognizerDelegate
        ) {
            _ = locale
            _ = ringBuffer
            delegate.recognizerDidFail(.unavailable, recoverable: false)
        }

        func stop() {}

        func release() {}
    }
#endif
