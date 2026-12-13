import AVFoundation
import Foundation
import SoundAnalysis
import os

private struct Window {
    let range: Range<Double>
    let score: Double
    let receivedAt: ContinuousClock.Instant
}

private struct Observation {
    var windows: [Window] = []
    var failure: (any Error)?
    var completed = false
}

private final class Observer: NSObject, SNResultsObserving {
    let state = OSAllocatedUnfairLock(initialState: Observation())

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        let receivedAt = ContinuousClock.now
        guard let classification = result as? SNClassificationResult else { return }
        let start = classification.timeRange.start.seconds
        let end = classification.timeRange.end.seconds
        guard start.isFinite, end.isFinite, start < end else { return }
        // Read the exact speech label, not the top prediction or every kind of vocal sound.
        let score = classification.classification(forIdentifier: "speech")?.confidence ?? 0
        state.withLock { $0.windows.append(Window(range: start..<end, score: score, receivedAt: receivedAt)) }
    }

    func request(_ request: any SNRequest, didFailWithError error: any Error) {
        state.withLock { $0.failure = error }
    }

    func requestDidComplete(_ request: any SNRequest) {
        state.withLock { $0.completed = true }
    }
}

private func milliseconds(_ duration: Duration) -> Double {
    let (seconds, attoseconds) = duration.components
    return Double(seconds) * 1_000 + Double(attoseconds) / 1e15
}

private func analyze(_ fixture: Fixture, windowSeconds: Double) throws
    -> (windows: [Window], setup: Double, firstResult: Double, elapsed: Double) {
    let setupStart = ContinuousClock.now
    let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
    guard request.knownClassifications.contains("speech") else {
        throw ExperimentError("The built-in classifier has no speech label")
    }
    request.windowDuration = CMTime(seconds: windowSeconds, preferredTimescale: 16_000)
    request.overlapFactor = 0.5
    let analyzer = try SNAudioFileAnalyzer(url: fixture.url)
    let observer = Observer()
    try analyzer.add(request, withObserver: observer)
    let elapsedStart = ContinuousClock.now
    analyzer.analyze()
    let elapsed = milliseconds(elapsedStart.duration(to: .now))
    let result = observer.state.withLock { $0 }
    if let error = result.failure { throw error }
    guard result.completed, let first = result.windows.map(\.receivedAt).min() else {
        throw ExperimentError("Analysis did not complete with classification windows for \(fixture.name)")
    }
    return (result.windows.sorted { $0.range.lowerBound < $1.range.lowerBound },
            milliseconds(setupStart.duration(to: elapsedStart)),
            milliseconds(elapsedStart.duration(to: first)), elapsed)
}

private func number(_ value: Double) -> String { String(format: "%.2f", value) }
private func percent(_ value: Double?) -> String { value.map { number(100 * $0) + "%" } ?? "n/a" }
private func confusion(_ counts: Counts) -> String {
    "TP=\(counts.tp) FN=\(counts.fn) FP=\(counts.fp) TN=\(counts.tn)"
}

private func evaluate(_ fixtures: [Fixture], windowSeconds: Double) throws {
    let threshold = 0.5
    var allDecisions: [Decision] = []
    var excludedTotal = 0
    print("\nRequested window \(windowSeconds)s • 50% overlap • speech confidence >= \(threshold)")
    for fixture in fixtures {
        let result = try analyze(fixture, windowSeconds: windowSeconds)
        let windows = result.windows.filter { $0.range.lowerBound >= 0 && $0.range.upperBound <= fixture.duration }
        let decisions = windows.compactMap { window -> Decision? in
            expectedSpeech(in: window.range, speech: fixture.speech).map {
                Decision(expected: $0, confidence: window.score)
            }
        }
        guard !decisions.isEmpty, fixture.speech == nil || decisions.contains(where: \.expected) else {
            throw ExperimentError("Insufficient scorable windows for \(fixture.name)")
        }
        let excluded = result.windows.count - decisions.count
        excludedTotal += excluded
        allDecisions.append(contentsOf: decisions)
        let counts = Counts(decisions: decisions, threshold: threshold)
        let observedWindow = windows[0].range
        let windowMs = 1_000 * (observedWindow.upperBound - observedWindow.lowerBound)
        let peak = windows.map(\.score).max() ?? 0
        var onset = "n/a"
        if let speech = fixture.speech {
            onset = windows.first { $0.range.overlaps(speech) && $0.score >= threshold }.map {
                number(1_000 * ($0.range.upperBound - speech.lowerBound)) + " ms"
            } ?? "miss"
        }
        print("\(fixture.name): \(confusion(counts)) excluded=\(excluded) peak=\(number(peak)) "
              + "window=\(number(windowMs)) ms onset_audio=\(onset) "
              + "setup=\(number(result.setup)) ms first_result=\(number(result.firstResult)) ms "
              + "analysis=\(number(result.elapsed)) ms (\(number(result.elapsed / fixture.duration)) ms/audio s)")
    }
    let counts = Counts(decisions: allDecisions, threshold: threshold)
    print("Totals: \(confusion(counts)) excluded=\(excludedTotal) accuracy=\(percent(counts.accuracy)) "
          + "recall=\(percent(counts.recall)) specificity=\(percent(counts.specificity))")
}

@main
struct Evaluate {
    static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            guard args.isEmpty || args == ["--keep-fixtures"] else {
                throw ExperimentError("Usage: neural-vad [--keep-fixtures]")
            }
            let fm = FileManager.default
            let directory = fm.temporaryDirectory.appendingPathComponent("evie-neural-vad-\(UUID())", isDirectory: true)
            try fm.createDirectory(at: directory, withIntermediateDirectories: false)
            defer { if args.isEmpty { try? fm.removeItem(at: directory) } }
            if !args.isEmpty { print("WAV fixtures: \(directory.path)") }
            let fixtures = try makeFixtures(in: directory)
            let duration = fixtures.reduce(0) { $0 + $1.duration }
            print("Apple SoundAnalysis .version1 • \(fixtures.count) synthetic WAVs • \(number(duration)) audio seconds")
            for window in [0.5, 1.0] { try evaluate(fixtures, windowSeconds: window) }
        } catch {
            FileHandle.standardError.write(Data("NeuralVAD: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
