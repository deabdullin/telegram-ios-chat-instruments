import Foundation
import OpusBinding
import AudioWaveform
import ChatPresentationInterfaceState

/// A melody rendered as a voice message: OGG/Opus data, its duration and its waveform, the way the voice recorder
/// produces them.
public struct InstrumentMelody {
    public let data: Data
    public let duration: Double
    public let waveform: Data?
}

/// Renders a played melody offline with the same synth the keys play live, so the message sounds as it did.
///
/// The voice encoder (`TGOggOpusWriter`) takes 48 kHz mono 16-bit PCM in frames of 960 samples, as the recorder feeds
/// it. Runs on any thread; a minute of melody takes a moment, so call it off the main thread.
public enum InstrumentMelodyRenderer {
    public static let sampleRate: Double = 48000.0
    private static let frameSampleCount = 960

    /// The melody's samples, from its first note to the end of its last note's release.
    public static func renderPCM(notes: [InstrumentNote], kind: ChatInstrumentKind, sampleRate: Double = InstrumentMelodyRenderer.sampleRate) -> [Int16] {
        if notes.isEmpty {
            return []
        }
        var end: Double = 0.0
        for note in notes {
            end = max(end, note.start + note.duration)
        }
        let totalCount = Int(((end + instrumentReleaseTail(kind: kind)) * sampleRate).rounded(.up))

        enum EventKind {
            case on
            case off
        }
        var events: [(sample: Int, kind: EventKind, pitch: Int)] = []
        for note in notes {
            let onSample = max(0, Int((note.start * sampleRate).rounded()))
            let offSample = max(onSample + 1, Int(((note.start + note.duration) * sampleRate).rounded()))
            events.append((onSample, .on, note.pitch))
            events.append((offSample, .off, note.pitch))
        }
        // At one moment, a note's end goes before another's start, so a key struck again restarts cleanly.
        events.sort(by: { lhs, rhs in
            if lhs.sample != rhs.sample {
                return lhs.sample < rhs.sample
            }
            if case .off = lhs.kind, case .on = rhs.kind {
                return true
            }
            return false
        })

        if kind == .piano {
            // The message must sound as the keys did: with the recorded piano, never its stand-in.
            PianoSampleBank.shared.loadSynchronously()
        }
        let synth = makeInstrumentVoice(kind: kind, sampleRate: sampleRate)
        var floatSamples = [Float](repeating: 0.0, count: totalCount)
        var position = 0
        var eventIndex = 0
        floatSamples.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else {
                return
            }
            while position < totalCount {
                while eventIndex < events.count && events[eventIndex].sample <= position {
                    let event = events[eventIndex]
                    switch event.kind {
                    case .on:
                        synth.noteOn(pitch: event.pitch)
                    case .off:
                        synth.noteOff(pitch: event.pitch)
                    }
                    eventIndex += 1
                }
                var chunkEnd = totalCount
                if eventIndex < events.count {
                    chunkEnd = min(chunkEnd, max(position + 1, events[eventIndex].sample))
                }
                synth.render(into: base.advanced(by: position), frameCount: chunkEnd - position)
                position = chunkEnd
            }
        }

        var result = [Int16](repeating: 0, count: totalCount)
        for i in 0 ..< totalCount {
            let value = max(-1.0, min(1.0, floatSamples[i]))
            result[i] = Int16(value * 32767.0)
        }
        return result
    }

    public static func render(notes: [InstrumentNote], kind: ChatInstrumentKind) -> InstrumentMelody? {
        let samples = InstrumentMelodyRenderer.renderPCM(notes: notes, kind: kind)
        if samples.isEmpty {
            return nil
        }

        let dataItem = TGDataItem()
        let writer = TGOggOpusWriter()
        if !writer.begin(with: dataItem) {
            return nil
        }
        let frameSampleCount = InstrumentMelodyRenderer.frameSampleCount
        var frame = [Int16](repeating: 0, count: frameSampleCount)
        var offset = 0
        while offset < samples.count {
            let count = min(frameSampleCount, samples.count - offset)
            for i in 0 ..< frameSampleCount {
                frame[i] = i < count ? samples[offset + i] : 0
            }
            let written = frame.withUnsafeMutableBytes { bytes -> Bool in
                guard let base = bytes.baseAddress else {
                    return false
                }
                return writer.writeFrame(base.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(frameSampleCount * 2))
            }
            if !written {
                return nil
            }
            offset += count
        }
        if !writer.writeFrame(nil, frameByteCount: 0) {
            return nil
        }
        guard let data = dataItem.data(), !data.isEmpty else {
            return nil
        }
        return InstrumentMelody(data: data, duration: writer.encodedDuration(), waveform: InstrumentMelodyRenderer.waveform(samples: samples))
    }

    /// The voice message's waveform: 100 peaks scaled to 5 bits, computed as the voice recorder computes it.
    static func waveform(samples: [Int16]) -> Data? {
        if samples.isEmpty {
            return nil
        }
        let bucketCount = 100
        var buckets = [Int16](repeating: 0, count: bucketCount)
        for i in 0 ..< samples.count {
            var sample = samples[i]
            if sample == Int16.min {
                sample = Int16.max
            } else if sample < 0 {
                sample = -sample
            }
            let index = i * bucketCount / samples.count
            if buckets[index] < sample {
                buckets[index] = sample
            }
        }
        var sum: Int64 = 0
        for value in buckets {
            sum += Int64(value)
        }
        var calculatedPeak = UInt16(clamping: Int64(Double(sum) * 1.8 / Double(bucketCount)))
        if calculatedPeak < 2500 {
            calculatedPeak = 2500
        }
        var scaled = [Int16](repeating: 0, count: bucketCount)
        for i in 0 ..< bucketCount {
            let minPeak = min(Int64(buckets[i]), Int64(calculatedPeak))
            scaled[i] = Int16(clamping: min(31, minPeak * 31 / Int64(calculatedPeak)))
        }
        let samplesData = scaled.withUnsafeBufferPointer { Data(buffer: $0) }
        let bitstream = AudioWaveform(samples: samplesData, peak: 31).makeBitstream()
        return AudioWaveform(bitstream: bitstream, bitsPerSample: 5).makeBitstream()
    }
}
