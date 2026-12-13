struct Decision {
    let expected: Bool
    let confidence: Double
}

struct Counts {
    private(set) var tp = 0, fn = 0, fp = 0, tn = 0

    init(decisions: [Decision], threshold: Double) {
        for decision in decisions {
            switch (decision.expected, decision.confidence >= threshold) {
            case (true, true): tp += 1
            case (true, false): fn += 1
            case (false, true): fp += 1
            case (false, false): tn += 1
            }
        }
    }

    var accuracy: Double? { ratio(tp + tn, tp + fn + fp + tn) }
    var recall: Double? { ratio(tp, tp + fn) }
    var specificity: Double? { ratio(tn, fp + tn) }

    private func ratio(_ numerator: Int, _ denominator: Int) -> Double? {
        denominator == 0 ? nil : Double(numerator) / Double(denominator)
    }
}

// Exclude mixed boundary windows from accuracy, but not from onset measurements.
func expectedSpeech(in window: Range<Double>, speech: Range<Double>?) -> Bool? {
    guard let speech, window.overlaps(speech) else { return false }
    if window.lowerBound >= speech.lowerBound && window.upperBound <= speech.upperBound {
        return true
    }
    return nil
}
