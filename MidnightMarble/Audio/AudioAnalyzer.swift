import Foundation
import AVFoundation
import Accelerate

enum AudioAnalysisError: LocalizedError {
    case cannotOpen
    case cannotConvert
    case tooShort
    case noRhythm

    var errorDescription: String? {
        switch self {
        case .cannotOpen:
            return "That audio file couldn't be opened."
        case .cannotConvert:
            return "That audio format couldn't be analysed."
        case .tooShort:
            return "That track is too short to build a marble course."
        case .noRhythm:
            return "I couldn't find enough rhythm in that track."
        }
    }
}

/// Offline percussive / melodic analysis. The machine is choreographed from
/// detected note onsets, so the marble strikes its instruments on the beat.
final class AudioAnalyzer {

    static let analysisRate: Double = 11025
    static let maximumSeconds: Double = 360

    static func analyze(url: URL) throws -> (events: [HitEvent], duration: Double) {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw AudioAnalysisError.cannotOpen
        }
        let sourceFormat = file.processingFormat
        guard sourceFormat.sampleRate > 0 else { throw AudioAnalysisError.cannotConvert }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: analysisRate,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioAnalysisError.cannotConvert
        }
        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw AudioAnalysisError.cannotConvert
        }

        let chunkFrames: AVAudioFrameCount = 8192
        guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: chunkFrames) else {
            throw AudioAnalysisError.cannotConvert
        }

        var samples: [Float] = []
        samples.reserveCapacity(Int(min(Double(file.length) / sourceFormat.sampleRate, maximumSeconds) * analysisRate) + 4096)
        let maxSamples = Int(maximumSeconds * analysisRate)

        while samples.count < maxSamples {
            do {
                try file.read(into: inputBuffer, frameCount: chunkFrames)
            } catch {
                break
            }
            let frames = inputBuffer.frameLength
            if frames == 0 { break }

            let ratio = targetFormat.sampleRate / sourceFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(frames) * ratio) + 128
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
                throw AudioAnalysisError.cannotConvert
            }

            var conversionError: NSError?
            var supplied = false
            let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
                if supplied {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return inputBuffer
            }
            if status == .error {
                if let error = conversionError {
                    throw error
                }
                throw AudioAnalysisError.cannotConvert
            }
            if let channel = outputBuffer.floatChannelData?[0], outputBuffer.frameLength > 0 {
                samples.append(contentsOf: UnsafeBufferPointer(
                    start: channel,
                    count: Int(outputBuffer.frameLength)
                ))
            }
        }

        if samples.count < 2048 { throw AudioAnalysisError.tooShort }

        // Normalise quiet exports without changing their shape.
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
        if peak > 0.0001 && peak < 0.9 {
            var scale = 0.9 / peak
            var normalised = [Float](repeating: 0, count: samples.count)
            vDSP_vsmul(samples, 1, &scale, &normalised, 1, vDSP_Length(samples.count))
            samples = normalised
        }

        let duration = Double(samples.count) / analysisRate
        let events = detectEvents(samples: samples)
        if events.count < 6 { throw AudioAnalysisError.noRhythm }
        return (events, duration)
    }

    // MARK: - Onset detection

    private static func detectEvents(samples: [Float]) -> [HitEvent] {
        let fftSize = 1024
        let hop = 256
        guard samples.count > fftSize else { return [] }
        let log2n = vDSP_Length(round(log2(Double(fftSize))))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return [] }
        defer { vDSP_destroy_fftsetup(setup) }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        var real = [Float](repeating: 0, count: fftSize / 2)
        var imag = [Float](repeating: 0, count: fftSize / 2)
        var windowed = [Float](repeating: 0, count: fftSize)
        var magnitudes = [Float](repeating: 0, count: fftSize / 2)
        var previous = [Float](repeating: 0, count: fftSize / 2)

        let frameCount = max(0, (samples.count - fftSize) / hop + 1)
        guard frameCount > 2 else { return [] }

        var flux = [Float](repeating: 0, count: frameCount)
        var lowRatio = [Float](repeating: 0, count: frameCount)
        var highRatio = [Float](repeating: 0, count: frameCount)
        var centroid = [Float](repeating: 0, count: frameCount)
        var peakFrequency = [Float](repeating: 0, count: frameCount)
        var loudness = [Float](repeating: 0, count: frameCount)

        let binHz = Float(analysisRate) / Float(fftSize)
        let nyquistBin = fftSize / 2

        for frame in 0..<frameCount {
            let start = frame * hop
            for i in 0..<fftSize {
                windowed[i] = samples[start + i] * window[i]
            }

            var localFlux: Float = 0
            var lowEnergy: Float = 0
            var midEnergy: Float = 0
            var highEnergy: Float = 0
            var sumMagnitude: Float = 0
            var weightedFrequency: Float = 0
            var strongestFrequency: Float = 0
            var strongestMagnitude: Float = 0

            real.withUnsafeMutableBufferPointer { realPointer in
                imag.withUnsafeMutableBufferPointer { imagPointer in
                    guard let realBase = realPointer.baseAddress,
                          let imagBase = imagPointer.baseAddress else { return }
                    var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                    windowed.withUnsafeBytes { raw in
                        guard let complex = raw.bindMemory(to: DSPComplex.self).baseAddress else { return }
                        vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(fftSize / 2))
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))

                    for bin in 1..<nyquistBin {
                        let re = realBase[bin]
                        let im = imagBase[bin]
                        let magnitude = sqrt(re * re + im * im)
                        magnitudes[bin] = magnitude
                        let delta = magnitude - previous[bin]
                        if delta > 0 { localFlux += delta }
                        let frequency = Float(bin) * binHz
                        let energy = magnitude * magnitude
                        if frequency < 180 {
                            lowEnergy += energy
                        } else if frequency < 2000 {
                            midEnergy += energy
                        } else {
                            highEnergy += energy
                        }
                        sumMagnitude += magnitude
                        weightedFrequency += magnitude * frequency
                        if frequency > 70 && frequency < 3200 && magnitude > strongestMagnitude {
                            strongestMagnitude = magnitude
                            strongestFrequency = frequency
                        }
                    }
                }
            }
            magnitudes[0] = 0
            previous = magnitudes

            let totalEnergy = lowEnergy + midEnergy + highEnergy
            flux[frame] = localFlux / Float(fftSize)
            lowRatio[frame] = totalEnergy > 0 ? lowEnergy / totalEnergy : 0
            highRatio[frame] = totalEnergy > 0 ? highEnergy / totalEnergy : 0
            centroid[frame] = sumMagnitude > 0 ? weightedFrequency / sumMagnitude : 0
            loudness[frame] = sumMagnitude / Float(fftSize / 2)
            if strongestFrequency > 0 {
                // Parabolic interpolation around the peak for a more stable pitch.
                peakFrequency[frame] = strongestFrequency
            } else {
                peakFrequency[frame] = 0
            }
        }

        // Adaptive onset threshold from a local average of the spectral flux.
        var prefix = [Float](repeating: 0, count: frameCount + 1)
        for i in 0..<frameCount {
            prefix[i + 1] = prefix[i] + flux[i]
        }
        let radius = Int(0.55 * analysisRate / Double(hop))
        var isPeak = [Bool](repeating: false, count: frameCount)
        let minimumGap = Int(0.115 * analysisRate / Double(hop))

        for i in 1..<(frameCount - 1) {
            let lo = max(0, i - radius)
            let hi = min(frameCount - 1, i + radius)
            let local = (prefix[hi + 1] - prefix[lo]) / Float(hi - lo + 1)
            let threshold = local * 1.55 + 0.0004
            if flux[i] <= threshold { continue }
            if flux[i] < flux[i - 1] || flux[i] < flux[i + 1] { continue }
            if loudness[i] < 0.0015 { continue }
            isPeak[i] = true
            var j = i
            while j > 0 && i - j < minimumGap {
                if isPeak[j - 1] { isPeak[i] = false; break }
                j -= 1
            }
        }

        var peaks: [(index: Int, strength: Float)] = []
        for i in 0..<frameCount where isPeak[i] {
            if i >= frameCount - 1 { continue }
            let threshold = 0.0004 + (flux[max(0, i - 2)] + flux[min(frameCount - 1, i + 2)]) * 0.5
            let strength = min(1.0, max(0.25, flux[i] / max(0.0008, threshold)))
            peaks.append((i, strength))
        }

        // Keep the performance readable: no more than about 2.4 strikes a second.
        if peaks.count > 8 {
            let maxEvents = max(8, Int(Double(samples.count) / analysisRate * 2.45))
            if peaks.count > maxEvents {
                let strongest = peaks.sorted { $0.strength > $1.strength }.prefix(maxEvents)
                let keep = Set(strongest.map { $0.index })
                peaks = peaks.filter { keep.contains($0.index) }
            }
            var filtered: [(index: Int, strength: Float)] = []
            let spacing = max(1, Int(0.13 * analysisRate / Double(hop)))
            for peak in peaks.sorted(by: { $0.index < $1.index }) {
                if let last = filtered.last, peak.index - last.index < spacing {
                    if peak.strength > last.strength {
                        filtered[filtered.count - 1] = peak
                    }
                } else {
                    filtered.append(peak)
                }
            }
            peaks = filtered
        }

        var events: [HitEvent] = []
        events.reserveCapacity(peaks.count)
        for (n, peak) in peaks.enumerated() {
            let i = peak.index
            let time = Double(i * hop) / analysisRate + 0.008
            let frequency = peakFrequency[i]
            var midi = 60
            if frequency > 40 {
                let note = 69.0 + 12.0 * log2(Double(frequency) / 440.0)
                midi = Int(round(note))
            }
            midi = quantizePitch(midi)
            let family = chooseFamily(
                index: n,
                centroid: centroid[i],
                low: lowRatio[i],
                high: highRatio[i],
                midi: midi
            )
            events.append(HitEvent(
                t: time,
                family: family,
                pitch: min(96, max(28, midi)),
                velocity: peak.strength
            ))
        }
        return events
    }

    private static func quantizePitch(_ midi: Int) -> Int {
        let scale = [0, 2, 3, 5, 7, 9, 10]
        var best = midi
        var bestDistance = Int.max
        let octave = midi / 12
        for octaveOffset in -1...1 {
            for note in scale {
                let candidate = (octave + octaveOffset) * 12 + note
                let distance = abs(candidate - midi)
                if distance < bestDistance {
                    bestDistance = distance
                    best = candidate
                }
            }
        }
        return best
    }

    private static func chooseFamily(
        index: Int,
        centroid: Float,
        low: Float,
        high: Float,
        midi: Int
    ) -> InstrumentFamily {
        if midi < 42 || (low > 0.48 && centroid < 700) {
            return index % 9 == 0 ? .gong : .drum
        }
        if centroid > 2900 || high > 0.36 {
            return index % 3 == 0 ? .disc : (index % 3 == 1 ? .keys : .shaker)
        }
        if index % 17 == 0 { return .horn }
        if index % 13 == 0 { return .strings }
        if index % 11 == 0 { return .shaker }
        if index % 19 == 5 { return .gong }
        if index % 7 == 3 { return .keys }
        if midi > 78 && index % 2 == 0 { return .keys }
        return .marimba
    }
}
