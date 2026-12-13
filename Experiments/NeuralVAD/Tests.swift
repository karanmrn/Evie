import Foundation

@main
struct Tests {
    static func main() {
        let decisions = [
            Decision(expected: true, confidence: 0.5),
            Decision(expected: true, confidence: 0.49),
            Decision(expected: false, confidence: 0.9),
            Decision(expected: false, confidence: 0),
            Decision(expected: false, confidence: 0.2)
        ]
        let counts = Counts(decisions: decisions, threshold: 0.5)
        precondition(counts.tp == 1 && counts.fn == 1 && counts.fp == 1 && counts.tn == 2)
        precondition(counts.accuracy == 0.6 && counts.recall == 0.5 && counts.specificity == 2.0 / 3)
        let empty = Counts(decisions: [], threshold: 0.5)
        precondition(empty.accuracy == nil && empty.recall == nil && empty.specificity == nil)
        let speech = 1.0..<3.0
        precondition(expectedSpeech(in: 0..<1, speech: speech) == false)
        precondition(expectedSpeech(in: 1..<2, speech: speech) == true)
        precondition(expectedSpeech(in: 0.5..<1.5, speech: speech) == nil)
        precondition(expectedSpeech(in: 0..<4, speech: speech) == nil)
        precondition(expectedSpeech(in: 2.5..<3.5, speech: speech) == nil)
        precondition(expectedSpeech(in: 3..<4, speech: speech) == false)
        precondition(expectedSpeech(in: 0..<1, speech: nil) == false)
        print("NeuralVAD scoring tests passed")
    }
}
