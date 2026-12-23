import Foundation

/// Pure-Swift stereo 16-bit PCM WAV synthesizer so every built-in radio station
/// and demo track plays real, pleasant music offline with full AVPlayer seeking and lock-screen controls.
actor StudioAudioSynthesizer {
    static let shared = StudioAudioSynthesizer()
    private var cache: [String: URL] = [:]

    func urlForTrack(_ track: Track) -> URL? {
        if let existing = cache[track.id], FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }

        guard track.isDemo, let rawProfile = track.synthProfile else { return nil }
        // Persisted profiles could contain NaN / infinity / absurd values;
        // Int() conversion of those would crash.
        let p = SynthProfile(
            bpm: rawProfile.bpm.isFinite ? min(max(rawProfile.bpm, 40), 220) : 96,
            rootHz: rawProfile.rootHz.isFinite ? min(max(rawProfile.rootHz, 55), 880) : 261.63,
            scale: rawProfile.scale.filter { (-24...36).contains($0) },
            mood: rawProfile.mood,
            duration: rawProfile.duration.isFinite ? rawProfile.duration : 36
        )
        let sampleRate = 22050
        let duration = min(max(p.duration, 24), 40)
        let numSamples = Int(Double(sampleRate) * duration)

        var data = Data(capacity: 44 + numSamples * 4)
        appendASCII("RIFF", to: &data)
        appendUInt32(UInt32(36 + numSamples * 4), to: &data)
        appendASCII("WAVE", to: &data)
        appendASCII("fmt ", to: &data)
        appendUInt32(16, to: &data)
        appendUInt16(1, to: &data) // PCM
        appendUInt16(2, to: &data) // Stereo
        appendUInt32(UInt32(sampleRate), to: &data)
        appendUInt32(UInt32(sampleRate * 4), to: &data)
        appendUInt16(4, to: &data)
        appendUInt16(16, to: &data)
        appendASCII("data", to: &data)
        appendUInt32(UInt32(numSamples * 4), to: &data)

        let beatSec = 60.0 / max(60.0, p.bpm)
        let chords: [[Int]] = [
            [0, 4, 7, 11],
            [5, 9, 12, 16],
            [7, 11, 14, 17],
            [2, 5, 9, 12]
        ]
        let scale = p.scale.isEmpty ? [0, 2, 4, 7, 9, 12] : p.scale
        let twoPi = 2.0 * Double.pi
        let invRate = 1.0 / Double(sampleRate)

        func semi(_ n: Int) -> Double {
            p.rootHz * pow(2.0, Double(n) / 12.0)
        }

        var pcm = [Int16](repeating: 0, count: numSamples * 2)
        for i in 0..<numSamples {
            if i % 4096 == 0 && Task.isCancelled { return nil }
            let t = Double(i) * invRate
            let beatPos = t / beatSec
            let barIdx = Int(beatPos / 4.0) % chords.count
            let chord = chords[barIdx]
            let barPhase = (beatPos.truncatingRemainder(dividingBy: 4.0)) / 4.0

            // Warm stereo glass pad
            var padL = 0.0
            var padR = 0.0
            let padEnv = sin(min(1.0, barPhase * 4.0) * Double.pi * 0.5) * (1.0 - 0.25 * barPhase)
            for (cIdx, note) in chord.enumerated() {
                let freq = semi(note) * 0.5
                let detune = (cIdx % 2 == 0) ? 1.0025 : 0.9975
                padL += sin(twoPi * freq * t) * 0.065 * padEnv
                padR += sin(twoPi * freq * detune * t + 0.4) * 0.065 * padEnv
            }

            // Crystalline arpeggio pluck
            let stepDur = beatSec * 0.5
            let stepIdx = Int(beatPos * 2.0)
            let stepT = t.truncatingRemainder(dividingBy: stepDur)
            let arpNote = scale[(stepIdx * 3 + barIdx) % scale.count] + ((stepIdx % 8 == 7) ? 12 : 0)
            let arpFreq = semi(arpNote)
            let arpEnv = exp(-stepT * (p.mood == "lofi" ? 6.5 : 8.5))
            let arpWave = (sin(twoPi * arpFreq * t) + 0.30 * sin(twoPi * 2.0 * arpFreq * t)) * 0.14 * arpEnv
            let pan = 0.5 + 0.34 * sin(Double(stepIdx) * 0.9)

            // Soft kick & warm sub bass
            let kickT = t.truncatingRemainder(dividingBy: beatSec)
            let kickEnv = exp(-kickT * 24.0)
            let kickGain = (p.mood == "lofi") ? 0.13 : 0.21
            let kick = kickGain * sin(twoPi * (46.0 + 95.0 * exp(-kickT * 38.0)) * kickT) * kickEnv

            let bassFreq = semi(chord[0]) * 0.25
            let bass = 0.13 * sin(twoPi * bassFreq * t) * (0.65 + 0.35 * cos(twoPi * (t / beatSec)))

            let fadeIn = min(1.0, t / 0.8)
            let fadeOut = min(1.0, (duration - t) / 1.2)
            let master = 0.88 * fadeIn * fadeOut

            let lSample = tanh((padL + arpWave * (1.0 - pan * 0.5) + kick + bass) * master)
            let rSample = tanh((padR + arpWave * (0.5 + pan * 0.5) + kick + bass) * master)

            pcm[i * 2] = Int16(max(-1.0, min(1.0, lSample)) * 32767.0)
            pcm[i * 2 + 1] = Int16(max(-1.0, min(1.0, rSample)) * 32767.0)
        }

        pcm.withUnsafeBufferPointer { buf in
            data.append(UnsafeBufferPointer(
                start: UnsafeRawPointer(buf.baseAddress!).assumingMemoryBound(to: UInt8.self),
                count: buf.count * MemoryLayout<Int16>.size
            ))
        }

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(PlaybackRules.stableID(prefix: "lm", parts: [track.id]) + ".wav")
        do { try data.write(to: fileURL, options: .atomic) } catch { return nil }
        cache[track.id] = fileURL
        return fileURL
    }

    private func appendASCII(_ s: String, to data: inout Data) {
        data.append(contentsOf: s.utf8)
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }
}
