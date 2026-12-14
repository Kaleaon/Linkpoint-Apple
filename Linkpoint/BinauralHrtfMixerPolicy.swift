// Linkpoint for iOS — software binaural HRTF mixer policy (mirror
// cycle 559).
//
// Translation of Android PR #542 (merge 302396f0, head b704b4e6,
// base 03e2eb6b, 8 files +2410/-60: SpatialAudio.computeSourcePose,
// SoundScene listener/source-pose dispatch, BinauralHrtfMixer DSP,
// Ogg->PCM decode, API 33+ head tracker, stereo AudioTrack backend)
// into iOS parameters — NOT a copy of the Android or macOS shells:
//   * Render target is an AVAudioSourceNode / AVAudioEngine render
//     callback at 44.1 kHz in 256-frame blocks (1024-frame, ~23.2 ms
//     IO buffer), not an Android AudioTrack render thread. The DSP
//     below is pure Swift + Foundation so it compiles under SwiftPM
//     and can run inside the render callback without allocation
//     once wired (fixed delay ring, value-type state).
//   * Head tracking reuses the cycle 553/556 contract
//     (HeadTrackedSpatialAudioPolicy + CMHeadphoneMotionManager
//     probe inputs, credited, not duplicated); this file only
//     validates/normalizes the delta quaternion and applies its
//     inverse in listener ear space, as Android does.
//   * iOS has no system Ogg Vorbis decoder: decode is a bundled /
//     linkpoint-base dependency (allowlisted below), bounded to
//     35 s mono 44.1 kHz PCM with a 48-entry / 24 MB LRU cache.
//     Until it lands the shell uses the stereo fallback, never a
//     silent drop.
//   * Strict iOS lifecycle: backgrounding or an audio-session
//     interruption suspends the mixer (AvAudioSessionCoordinator
//     route/interruption observers credited); it re-decides on
//     foreground. Built-in-speaker routes use stereo fallback —
//     binaural cues assume headphones.
//   * Voice stays VoiceParityPolicy.spatialFrame / HRTFHQ
//     (credited); this file covers in-world sound channels only,
//     complementing HeadTrackedSpatialAudioPolicy (system HRTFHQ
//     path) with the software path for non-spatial routes.
//
// Defects in the Android original deliberately NOT copied:
//   * Non-finite gain/pose/PCM: Android lets NaN flow into gain,
//     azimuth and the IIR filter state (poisoning it until reset).
//     Here every input is sanitized; non-finite pose -> nil,
//     non-finite sample -> 0, samples clamped to [-1, 1].
//   * Voice stealing: Android steals the quietest slot silently
//     (the stolen channel never gets onChannelFinished, so the
//     scene keeps it as playing) and steals even for a silent new
//     source. Admission here reports the stolen channel for
//     notification and rejects a silent newcomer instead.
//   * One-shot tail truncation: Android marks a source finished
//     the block its PCM ends, cutting the ITD delay-ring tail.
//     tailFlushFrames keeps rendering until the tail drains.
//   * Front-collapse fallback: SoundScene substitutes azimuth 0
//     when computeSourcePose returns nil but stereo is audible.
//     stereoFallback derives azimuth from the L/R pan instead.
//   * Unbounded parameters: Android accepts any sampleRateHz /
//     maxSources (delay ring 64 clips ITD above ~48 kHz; 0 sources
//     crashes slot stealing). Rates and counts are clamped here
//     and the delay cap follows the ring size.

import Foundation

enum BinauralHrtfMixerPolicy {
    // MARK: - Constants (Android BinauralHrtfMixer / backend)

    static let sampleRateHz = 44_100
    static let maxSources = 16
    static let blockFrames = 256
    /// 4 blocks ~= 23.2 ms, under the 50 ms latency budget.
    static let targetBufferFrames = blockFrames * 4
    static let delayRingSize = 64
    static let maxDelaySamples: Float = 48
    static let headRadiusMeters: Float = 0.0875
    static let speedOfSoundMps: Float = 343
    /// Brown & Duda (1998) structural head-shadow parameters.
    static let headShadowAlphaMin: Float = 0.1
    static let headShadowThetaMinRad: Float = 150 * Float.pi / 180
    static let pinnaNotchQ: Float = 3.5
    static let nearFieldMeters: Float = 0.5
    static let limiterThreshold: Float = 0.85
    /// SpatialAudio contract constants.
    static let referenceDistance: Float = 1
    static let defaultMaxDistance: Float = 96
    static let silentBelow: Float = 0.002
    /// Decode / PCM cache bounds (Android backend + decoder).
    static let maxDecodedMonoSamples = sampleRateHz * 35
    static let maxPcmCacheEntries = 48
    static let maxPcmCacheBytes = 24 * 1024 * 1024
    static let idlePauseMs = 200

    static func clampedSourceCount(_ requested: Int) -> Int {
        min(maxSources, max(1, requested))
    }

    /// Delay cap for a render rate: the 64-sample ring must hold the
    /// fractional read plus one guard sample, whatever the rate.
    static func delayCapSamples(sampleRateHz rate: Int) -> Float {
        let safeRate = rate > 0 ? rate : sampleRateHz
        let scaled = maxDelaySamples * Float(safeRate) / Float(sampleRateHz)
        return min(Float(delayRingSize - 2), max(0, scaled))
    }

    static func finiteOrZero(_ v: Float) -> Float { v.isFinite ? v : 0 }
    static func clamped01(_ v: Float) -> Float {
        v.isFinite ? min(1, max(0, v)) : 0
    }

    // MARK: - Vec3 (SL Z-up world; credited pattern: cycle 553)

    struct Vec3: Equatable {
        var x: Float
        var y: Float
        var z: Float
        static let zero = Vec3(x: 0, y: 0, z: 0)
        var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
        func sanitized() -> Vec3 { isFinite ? self : .zero }
        var length: Float { sqrt(x * x + y * y + z * z) }
        static func - (a: Vec3, b: Vec3) -> Vec3 {
            Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
        }

        func dot(_ o: Vec3) -> Float { x * o.x + y * o.y + z * o.z }
        func cross(_ o: Vec3) -> Vec3 {
            Vec3(x: y * o.z - z * o.y, y: z * o.x - x * o.z,
                 z: x * o.y - y * o.x)
        }

        func normalizedOrZero() -> Vec3 {
            guard isFinite else { return .zero }
            let len = length
            guard len > 1e-9, len.isFinite else { return .zero }
            return Vec3(x: x / len, y: y / len, z: z / len)
        }

        func normalizedOr(_ fallback: Vec3) -> Vec3 {
            let n = normalizedOrZero()
            return n.length > 1e-6 ? n : fallback
        }
    }

    // MARK: - Source pose (Android SpatialAudio.computeSourcePose)

    /// Azimuth 0 = front, +pi/2 = right, -pi/2 = left, +/-pi = back.
    /// Elevation +pi/2 = up, -pi/2 = down. Gain includes master
    /// volume, inverse-distance rolloff (1 m reference) and the
    /// radius-cube / max-distance fade.
    struct SourcePose: Equatable {
        var position: Vec3
        var gain: Float
        var distance: Float
        var azimuthRad: Float
        var elevationRad: Float
    }

    /// Nil when silent, outside radius/maxDistance, or non-finite.
    static func computeSourcePose(
        listenerPosition: Vec3,
        listenerForward: Vec3,
        listenerUp: Vec3,
        source: Vec3,
        gain: Float,
        radius: Float = 0,
        maxDistance: Float = defaultMaxDistance,
        masterVolume: Float = 1
    ) -> SourcePose? {
        guard source.isFinite, listenerPosition.isFinite,
              gain.isFinite, masterVolume.isFinite else { return nil }
        let to = source - listenerPosition
        let dist = to.length
        guard dist.isFinite else { return nil }
        let g = clamped01(gain) * clamped01(masterVolume)
        if g <= 0 { return nil }

        var fade: Float = 1
        if radius.isFinite, radius > 0 {
            // llSetSoundRadius cube: fade across the outer 10%.
            let edge = max(abs(to.x), max(abs(to.y), abs(to.z)))
            if edge >= radius { return nil }
            let start = radius * 0.9
            if edge > start { fade = (radius - edge) / (radius - start) }
        } else {
            let limit = maxDistance.isFinite && maxDistance > 0
                ? maxDistance : defaultMaxDistance
            if dist >= limit { return nil }
            let start = limit * 0.75
            if dist > start { fade = (limit - dist) / (limit - start) }
        }

        let attenuation = referenceDistance / max(dist, referenceDistance)
        let level = g * attenuation * fade
        if !level.isFinite || level < silentBelow { return nil }

        let fwd = listenerForward.normalizedOr(Vec3(x: 1, y: 0, z: 0))
        let right = fwd.cross(listenerUp.sanitized())
            .normalizedOr(Vec3(x: 0, y: -1, z: 0))
        let trueUp = right.cross(fwd).normalizedOr(Vec3(x: 0, y: 0, z: 1))

        var azimuth: Float = 0
        var elevation: Float = 0
        if dist > 1e-4 {
            let localX = to.dot(right)
            let localY = to.dot(fwd)
            let localZ = to.dot(trueUp)
            var az = atan2(localX, localY)
            if dist < referenceDistance { az *= dist / referenceDistance }
            azimuth = az
            elevation = atan2(localZ, hypot(localX, localY))
        }
        guard azimuth.isFinite, elevation.isFinite else { return nil }
        return SourcePose(position: source, gain: clamped01(level),
                          distance: dist, azimuthRad: azimuth,
                          elevationRad: elevation)
    }

    /// Stereo L/R -> (gain, azimuth) for sources without a pose.
    /// Android applyStereoFallback gain/pan, without front-collapse.
    static func stereoFallback(left: Float, right: Float)
        -> (gain: Float, azimuthRad: Float) {
        let l = clamped01(left)
        let r = clamped01(right)
        let sum = l + r
        guard sum > 1e-6 else { return (0, 0) }
        let gain = min(1, sqrt(0.5 * (l * l + r * r)))
        let pan = min(1, max(-1, (r - l) / sum))
        return (gain, pan * Float.pi / 2)
    }

    // MARK: - DSP coefficients (Android renderSlot, per block)

    struct Coefficients: Equatable {
        var itdSamples: Float
        var delayLeft: Float
        var delayRight: Float
        var headShadowAlphaLeft: Float
        var headShadowAlphaRight: Float
        var hsB0Left: Float
        var hsB1Left: Float
        var hsB0Right: Float
        var hsB1Right: Float
        var hsA1: Float
        var ildLeft: Float
        var ildRight: Float
        var notchFrequencyHz: Float
        var pinnaB0: Float
        var pinnaB1: Float
        var pinnaB2: Float
        var pinnaA1: Float
        var pinnaA2: Float
        var rearGain: Float
    }

    /// Brown-Duda alpha: 2.0 on the ear's own side, alphaMin at and
    /// beyond thetaMin from the ear's outward normal.
    static func headShadowAlpha(cosIncidenceToEar: Float) -> Float {
        let cosI = cosIncidenceToEar.isFinite
            ? min(1, max(-1, cosIncidenceToEar)) : 0
        let theta = acos(cosI)
        let clamped = min(theta, headShadowThetaMinRad)
        let halfMin = headShadowAlphaMin * 0.5
        return (1 + halfMin)
            + (1 - halfMin) * cos(clamped * Float.pi / headShadowThetaMinRad)
    }

    static func coefficients(azimuthRad: Float, elevationRad: Float,
                             distanceMeters: Float,
                             sampleRateHz rate: Int = sampleRateHz)
        -> Coefficients {
        let fs = Float(rate > 0 ? rate : sampleRateHz)
        let az = finiteOrZero(azimuthRad)
        let el = finiteOrZero(elevationRad)
        let dist = distanceMeters.isFinite ? max(0, distanceMeters) : 1
        let sinAz = sin(az)
        let cosAz = cos(az)
        let cosEl = cos(el)
        let sinEl = sin(el)

        // Woodworth-Schlosberg ITD; positive = right ear closer.
        let latSin = min(1, max(-1, sinAz * cosEl))
        let latAngle = asin(latSin)
        let nearScale = dist < nearFieldMeters
            ? dist / nearFieldMeters : 1
        let cap = delayCapSamples(sampleRateHz: rate)
        let itd = min(cap, max(-cap,
                               (headRadiusMeters / speedOfSoundMps)
                                   * (latAngle + latSin) * fs * nearScale))

        // Brown-Duda 1st-order head-shadow shelf, unity DC gain.
        let omegaZero = speedOfSoundMps / headRadiusMeters
        let k = omegaZero / (2 * fs)
        let invOnePlusK = 1 / (1 + k)
        let alphaL = headShadowAlpha(cosIncidenceToEar: -latSin)
        let alphaR = headShadowAlpha(cosIncidenceToEar: latSin)

        // Broadband ILD, constant-power-like.
        let ildPan = min(1, max(-1, latSin * nearScale))
        let sqrt2 = sqrt(Float(2))
        let ildL = sqrt(0.5 * (1 - ildPan * 0.72)) * sqrt2
        let ildR = sqrt(0.5 * (1 + ildPan * 0.72)) * sqrt2

        // Pinna elevation notch + front/back darkening biquad.
        let notchFreq = min(10_500, max(5_500, 7_200 + 2_600 * sinEl))
        let rearFactor = cosAz < 0 ? -cosAz : 0
        let notchDb = -4.5 - 2.5 * rearFactor
        let aAmp = pow(Float(10), notchDb / 40)
        let w0 = 2 * Float.pi * notchFreq / fs
        let cosW0 = cos(w0)
        let alphaBq = sin(w0) / (2 * pinnaNotchQ)
        let a0Inv = 1 / (1 + alphaBq / aAmp)

        return Coefficients(
            itdSamples: itd,
            delayLeft: itd > 0 ? itd : 0,
            delayRight: itd < 0 ? -itd : 0,
            headShadowAlphaLeft: alphaL,
            headShadowAlphaRight: alphaR,
            hsB0Left: (alphaL + k) * invOnePlusK,
            hsB1Left: (k - alphaL) * invOnePlusK,
            hsB0Right: (alphaR + k) * invOnePlusK,
            hsB1Right: (k - alphaR) * invOnePlusK,
            hsA1: (k - 1) * invOnePlusK,
            ildLeft: ildL,
            ildRight: ildR,
            notchFrequencyHz: notchFreq,
            pinnaB0: (1 + alphaBq * aAmp) * a0Inv,
            pinnaB1: (-2 * cosW0) * a0Inv,
            pinnaB2: (1 - alphaBq * aAmp) * a0Inv,
            pinnaA1: (-2 * cosW0) * a0Inv,
            pinnaA2: (1 - alphaBq / aAmp) * a0Inv,
            rearGain: 1 - 0.16 * rearFactor
        )
    }

    /// Soft limiter: linear to 0.85, tanh knee above, |out| < 1.
    static func softLimit(_ x: Float) -> Float {
        guard x.isFinite else { return 0 }
        let ax = abs(x)
        if ax <= limiterThreshold { return x }
        let excess = (ax - limiterThreshold) / (1 - limiterThreshold)
        // Clamp below 1: tanh saturates to exactly 1 in Float for
        // large inputs, which would defeat the limiter ceiling.
        let compressed = min(0.999999, limiterThreshold
            + (1 - limiterThreshold) * tanh(excess))
        return x >= 0 ? compressed : -compressed
    }

    static func pcm16(_ x: Float) -> Int16 {
        let q = Int((softLimit(x) * 32_767).rounded(.towardZero))
        return Int16(min(32_767, max(-32_768, q)))
    }

    /// Frames to keep rendering after PCM ends so the ITD tail and
    /// filter ring-out are not truncated (Android cuts both).
    static func tailFlushFrames(coefficients c: Coefficients) -> Int {
        Int(ceil(max(c.delayLeft, c.delayRight))) + 1
    }

    // MARK: - Head-tracking delta quaternion (ear space)

    struct Quaternion: Equatable {
        var x: Float
        var y: Float
        var z: Float
        var w: Float
        static let identity = Quaternion(x: 0, y: 0, z: 0, w: 1)
        /// Nil for degenerate/non-finite input (caller resets).
        func normalized() -> Quaternion? {
            let norm = sqrt(x * x + y * y + z * z + w * w)
            guard norm.isFinite, norm >= 1e-6 else { return nil }
            let inv = 1 / norm
            return Quaternion(x: x * inv, y: y * inv,
                              z: z * inv, w: w * inv)
        }

        var isEffectivelyIdentity: Bool {
            guard let n = normalized() else { return true }
            return abs(n.w) >= 0.999999
        }
    }

    /// Apply the inverse head rotation to a listener-space vector
    /// (+x right, +y forward, +z up) so the field stays world-fixed.
    static func applyingInverseHeadRotation(_ q: Quaternion,
                                            to v: Vec3) -> Vec3 {
        guard let n = q.normalized(), v.isFinite else { return v.sanitized() }
        let rx = -n.x
        let ry = -n.y
        let rz = -n.z
        let tx = 2 * (ry * v.z - rz * v.y)
        let ty = 2 * (rz * v.x - rx * v.z)
        let tz = 2 * (rx * v.y - ry * v.x)
        return Vec3(
            x: v.x + n.w * tx + (ry * tz - rz * ty),
            y: v.y + n.w * ty + (rz * tx - rx * tz),
            z: v.z + n.w * tz + (rx * ty - ry * tx)
        )
    }

    // MARK: - Voice admission (16 slots, quietest-steal)

    enum Admission: Equatable {
        case reuse(channel: Int)
        case freeSlot
        /// Caller MUST notify the stolen channel as finished.
        case steal(channel: Int)
        case rejectSilent
    }

    static func admission(active: [(channel: Int, gain: Float)],
                          newChannel: Int, newGain: Float,
                          maxSources requested: Int = maxSources)
        -> Admission {
        if active.contains(where: { $0.channel == newChannel }) {
            return .reuse(channel: newChannel)
        }
        if active.count < clampedSourceCount(requested) {
            return .freeSlot
        }
        if clamped01(newGain) <= 0 { return .rejectSilent }
        // Quietest wins; deterministic tie-break on lowest channel.
        var quietest = active[0]
        for entry in active.dropFirst() {
            let g = clamped01(entry.gain)
            let q = clamped01(quietest.gain)
            if g < q || (g == q && entry.channel < quietest.channel) {
                quietest = entry
            }
        }
        return .steal(channel: quietest.channel)
    }

    // MARK: - Decode + PCM cache bounds

    struct DecodePlan: Equatable {
        var monoSamples: Int
        var needsResample: Bool
        var truncated: Bool
    }

    static func decodePlan(durationSeconds: Float,
                           sourceSampleRateHz: Int) -> DecodePlan {
        let rate = sourceSampleRateHz > 0 ? sourceSampleRateHz : sampleRateHz
        let wanted = durationSeconds.isFinite && durationSeconds > 0
            ? Int(durationSeconds * Float(sampleRateHz)) : 0
        return DecodePlan(
            monoSamples: min(maxDecodedMonoSamples, max(0, wanted)),
            needsResample: rate != sampleRateHz,
            truncated: wanted > maxDecodedMonoSamples
        )
    }

    /// LRU eviction: ids to drop (oldest first) until both bounds hold.
    static func cacheEvictions(
        lruOldestFirst: [(id: String, bytes: Int)]
    ) -> [String] {
        var entries = lruOldestFirst.count
        var bytes = lruOldestFirst.reduce(0) { $0 + max(0, $1.bytes) }
        var evict: [String] = []
        for entry in lruOldestFirst {
            if entries <= maxPcmCacheEntries
                && bytes <= maxPcmCacheBytes { break }
            evict.append(entry.id)
            entries -= 1
            bytes -= max(0, entry.bytes)
        }
        return evict
    }

    // MARK: - Backend routing (iOS lifecycle / route parameters)

    enum Route: Equatable {
        case headphones
        case builtInSpeaker
        case other
    }

    enum Mode: Equatable {
        case binaural(headTracking: Bool)
        case stereoFallback
        case suspended
    }

    static func mode(foreground: Bool, interrupted: Bool,
                     route: Route, decoderAvailable: Bool,
                     headTrackingAvailable: Bool) -> Mode {
        if !foreground || interrupted { return .suspended }
        if !decoderAvailable || route == .builtInSpeaker {
            return .stereoFallback
        }
        return .binaural(headTracking: headTrackingAvailable
            && route == .headphones)
    }

    /// SoundScene dispatch order: listener pose first, stops before
    /// plays, source pose after its play/volume, all outside the
    /// scene lock (Android BackendOp ordering).
    enum BackendOpKind: Equatable {
        case listenerPose
        case stop
        case volume
        case play
        case sourcePose
    }

    static let dispatchOrder: [BackendOpKind] = [
        .listenerPose, .stop, .volume, .play, .sourcePose,
    ]

    // MARK: - Per-source renderer (value-type DSP state)

    /// One source's delay ring + filter state. Render mono PCM to
    /// interleaved stereo Float, accumulating into `mix`. Gain and
    /// delay ramp linearly across the block (click-free, Android).
    struct SourceRenderer {
        private(set) var currentGain: Float = 0
        private var delayLeft: Float = 0
        private var delayRight: Float = 0
        private var ring = [Float](repeating: 0, count: delayRingSize)
        private var writeIndex = 0
        private var hsX1L: Float = 0
        private var hsY1L: Float = 0
        private var hsX1R: Float = 0
        private var hsY1R: Float = 0
        private var pX1L: Float = 0
        private var pX2L: Float = 0
        private var pY1L: Float = 0
        private var pY2L: Float = 0
        private var pX1R: Float = 0
        private var pX2R: Float = 0
        private var pY1R: Float = 0
        private var pY2R: Float = 0

        mutating func reset() { self = SourceRenderer() }

        mutating func render(mono: [Float], targetGain: Float,
                             coefficients c: Coefficients,
                             into mix: inout [Float]) {
            let frames = min(mono.count, mix.count / 2)
            guard frames > 0 else { return }
            let goal = clamped01(targetGain)
            let invFrames = 1 / Float(frames)
            var gain = currentGain
            let gainStep = (goal - gain) * invFrames
            var dL = delayLeft
            var dR = delayRight
            let stepL = (c.delayLeft - dL) * invFrames
            let stepR = (c.delayRight - dR) * invFrames
            let mask = delayRingSize - 1
            for i in 0 ..< frames {
                let raw = mono[i]
                let sample = raw.isFinite
                    ? min(1, max(-1, raw)) : 0
                gain += gainStep
                dL += stepL
                dR += stepR
                ring[writeIndex] = sample * gain * c.rearGain
                let delayedL = interpolatedRead(delay: dL, mask: mask)
                let delayedR = interpolatedRead(delay: dR, mask: mask)
                writeIndex = (writeIndex + 1) & mask

                let hsL = c.hsB0Left * delayedL + c.hsB1Left * hsX1L
                    - c.hsA1 * hsY1L
                hsX1L = delayedL
                hsY1L = hsL
                let hsR = c.hsB0Right * delayedR + c.hsB1Right * hsX1R
                    - c.hsA1 * hsY1R
                hsX1R = delayedR
                hsY1R = hsR

                let outL = c.pinnaB0 * hsL + c.pinnaB1 * pX1L
                    + c.pinnaB2 * pX2L - c.pinnaA1 * pY1L
                    - c.pinnaA2 * pY2L
                pX2L = pX1L
                pX1L = hsL
                pY2L = pY1L
                pY1L = outL
                let outR = c.pinnaB0 * hsR + c.pinnaB1 * pX1R
                    + c.pinnaB2 * pX2R - c.pinnaA1 * pY1R
                    - c.pinnaA2 * pY2R
                pX2R = pX1R
                pX1R = hsR
                pY2R = pY1R
                pY1R = outR

                mix[i * 2] += finiteOrZero(outL) * c.ildLeft
                mix[i * 2 + 1] += finiteOrZero(outR) * c.ildRight
            }
            currentGain = goal
            delayLeft = c.delayLeft
            delayRight = c.delayRight
        }

        private func interpolatedRead(delay: Float, mask: Int) -> Float {
            let clamped = min(Float(mask - 1), max(0, finiteOrZero(delay)))
            let whole = Int(clamped)
            let frac = clamped - Float(whole)
            let idx0 = (writeIndex - whole) & mask
            let idx1 = (idx0 - 1) & mask
            return ring[idx0] + (ring[idx1] - ring[idx0]) * frac
        }
    }
}
