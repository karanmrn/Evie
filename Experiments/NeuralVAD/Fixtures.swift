import AVFoundation
import Foundation
import os

struct Fixture {
    let url: URL
    let duration: Double
    let speech: Range<Double>?
    var name: String { url.deletingPathExtension().lastPathComponent }
}

struct ExperimentError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct RenderState {
    var samples: [Float] = []
    var rate: Double?
    var finished = false
    var invalidFormat = false
}

private func synthesize(_ text: String) throws -> (samples: [Float], rate: Double) {
    let synthesizer = AVSpeechSynthesizer()
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
    guard utterance.voice != nil else { throw ExperimentError("No installed en-US speech voice") }
    let state = OSAllocatedUnfairLock(initialState: RenderState())
    synthesizer.write(utterance) { buffer in
        guard let pcm = buffer as? AVAudioPCMBuffer else {
            state.withLock { $0.invalidFormat = true }
            return
        }
        guard pcm.frameLength > 0 else {
            state.withLock { $0.finished = true }
            return
        }
        guard pcm.format.channelCount == 1, let channel = pcm.floatChannelData?[0] else {
            state.withLock { $0.invalidFormat = true }
            return
        }
        let rate = pcm.format.sampleRate
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength)))
        state.withLock {
            guard $0.rate == nil || $0.rate == rate else {
                $0.invalidFormat = true
                return
            }
            $0.rate = rate
            $0.samples.append(contentsOf: samples)
        }
    }

    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(8)
    while clock.now < deadline {
        if let result = state.withLock({ $0.finished || $0.invalidFormat ? $0 : nil }) {
            let audible: (Float) -> Bool = { abs($0) >= 0.005 }
            guard !result.invalidFormat, let rate = result.rate,
                  let start = result.samples.firstIndex(where: audible),
                  let end = result.samples.lastIndex(where: audible) else {
                throw ExperimentError("Speech synthesis returned no usable mono Float32 audio")
            }
            return (Array(result.samples[start...end]), rate)
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
    }
    synthesizer.stopSpeaking(at: .immediate)
    throw ExperimentError("Speech synthesis timed out")
}

func makeFixtures(in directory: URL) throws -> [Fixture] {
    let phrases = [
        "The morning train arrives at the station shortly after seven.",
        "Please put the blue notebook beside the lamp before you go."
    ]
    let speechClips = try phrases.map(synthesize)
    let rate = speechClips[0].rate
    guard speechClips.allSatisfy({ $0.rate == rate }),
          let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
        throw ExperimentError("Could not establish a common fixture format")
    }
    let leads = [1.25, 1.42].map { Int(rate * $0) }
    let frames = zip(leads, speechClips).map { lead, clip in lead + clip.samples.count }.max()! + Int(rate * 1.25)
    let silence = [Float](repeating: 0, count: frames)
    var seed: UInt32 = 23
    let noise = silence.map { _ -> Float in
        seed = 1_664_525 &* seed &+ 1_013_904_223
        return 0.08 * (2 * (Float(seed >> 8) / 16_777_216) - 1)
    }
    let tones = silence.indices.map { frame -> Float in
        let t = Double(frame) / rate
        return Float(0.10 * sin(2 * .pi * 440 * t) + 0.07 * sin(2 * .pi * 997 * t))
    }
    let notes: [Double] = [261.63, 329.63, 392, 523.25, 440, 392, 329.63, 293.66]
    let melody = silence.indices.map { frame -> Float in
        let beat = Double(frame) / rate * 4
        let note = Int(beat)
        let phase = beat - Double(note)
        let angle = 2 * Double.pi * notes[note % notes.count] * phase / 4
        return Float(0.2 * sin(.pi * phase) * (sin(angle) + 0.25 * sin(2 * angle)))
    }

    func write(_ name: String, _ samples: [Float], speech: Range<Double>? = nil) throws -> Fixture {
        let url = directory.appendingPathComponent("\(name).wav")
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else {
            throw ExperimentError("Could not allocate fixture PCM buffer")
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: frames) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return Fixture(url: url, duration: Double(frames) / rate, speech: speech)
    }

    var fixtures = try [write("silence", silence), write("white-noise", noise),
                        write("tones", tones), write("melody", melody)]
    for (index, clip) in speechClips.enumerated() {
        let lead = leads[index]
        let active = Double(lead) / rate..<Double(lead + clip.samples.count) / rate
        for (suffix, background) in [("clean", silence), ("noisy", noise)] {
            var mixed = background
            for (frame, sample) in clip.samples.enumerated() {
                mixed[lead + frame] = min(1, max(-1, sample + mixed[lead + frame]))
            }
            fixtures.append(try write("speech-\(index + 1)-\(suffix)", mixed, speech: active))
        }
    }
    return fixtures
}
