import Foundation

@main enum FrameTests {
  static func main() {
    for filtered in [false, true] {
      var gate = FrameGate(filtered: filtered)
      let quiet = [Float](repeating: 0, count: 320)
      let tone = (0..<320).map { Float(sin(Double($0) * 0.4) * 0.15) }
      for _ in 0..<500 { precondition(gate.push(quiet) == nil) }
      for _ in 0..<2 {
        for _ in 0..<15 { precondition(gate.push(tone) == nil) }
        for _ in 0..<19 { precondition(gate.push(quiet) == nil) }
        let turn = (gate.push(quiet) ?? gate.push(quiet))!
        precondition(turn.drop(while: { $0 == 0 }).prefix(319).elementsEqual(tone.dropFirst()))
      }
      for _ in 0..<600 { precondition(gate.push(tone) == nil) }
      for _ in 0..<30 { precondition(gate.push(quiet) == nil) }
      precondition(gate.dropped == 1)
    }
    print("PASS: silence, pre-roll, rearming and sustained noise")
  }
}
