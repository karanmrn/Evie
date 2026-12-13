import Foundation

struct Stream {
  var samples = [Float](repeating: 0, count: 16000)
  var labels = [(String, Int, Int)]()
  var energy: Double = 0
  var total = 0

  mutating func append(_ kind: String, _ audio: [Float]) {
    let end = samples.count + audio.lastIndex(where: { abs($0) > 0.005 })! + 1
    energy += Double(rms(audio) * rms(audio)) * Double(audio.count)
    total += audio.count
    samples += audio
    samples += [Float](repeating: 0, count: 19200 + 320 - samples.count % 320)
    labels.append((kind, end, samples.count))
  }

  func replay(_ key: String, seed: UInt64, decode: ([Float]) -> String) {
    let base = Float(sqrt(energy / Double(total)))
    let reference = [Float](repeating: base, count: samples.count)
    let noise = mix(reference, db: 6, seed: seed)
    let audio =
      key.hasSuffix(",6") ? samples.indices.map { samples[$0] + noise[$0] - base } : samples
    let gain = 0.95 / audio.map(abs).max()!
    for (name, duration) in [
      ("raw", 400), ("filtered", 400), ("fast", 260), ("patient", 600), ("adaptive", 600),
    ] {
      var gate = FrameGate(filtered: name == "filtered", silence: duration)
      var preview = FrameGate(filtered: false, silence: 260)
      var committed = false
      var offset = 0
      for (kind, end, limit) in labels {
        var results = [String]()
        var delay = -1
        var ms = 0.0
        while offset < limit {
          let block = audio[offset..<(offset + 320)].map { $0 * gain }
          offset += 320
          if name == "adaptive", let early = preview.push(block), !committed {
            let start = ContinuousClock.now
            let text = decode(early).trimmingCharacters(in: .whitespacesAndNewlines)
            let cost = start.duration(to: .now) / .milliseconds(1)
            if let tail = voiceTurn(text, match: wakeCommand([text]), armed: false),
              tail.split(whereSeparator: { $0.isWhitespace }).count >= 4
            {
              committed = true
              ms += cost
              results.append(score(text))
              delay = (offset - end) / 16
            }
          }
          guard let turn = gate.push(block) else { continue }
          if committed {
            committed = false
            continue
          }
          let start = ContinuousClock.now
          let transcript = decode(turn)
          ms += start.duration(to: .now) / .milliseconds(1)
          results.append(score(transcript))
          delay = (offset - end) / 16
        }
        let result =
          results.contains("full") ? "full" : results.contains("wake") ? "wake" : "reject"
        print(
          "\(name),\(key),\(kind),\(results.count),\(result),\(delay),\(ms)")
      }
      precondition(gate.dropped == 0 && preview.dropped == 0 && !committed)
    }
  }
}
