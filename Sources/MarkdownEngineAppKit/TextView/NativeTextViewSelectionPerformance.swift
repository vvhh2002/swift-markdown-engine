//
//  NativeTextViewSelectionPerformance.swift
//  MarkdownEngine
//
//  Small helpers for avoiding redundant AppKit selection churn.
//

import AppKit

enum SelectionSetResult: Equatable {
    case applied
    case skippedSameRange
}

extension NSTextView {
    @discardableResult
    func setSelectedRangeIfNeeded(_ range: NSRange) -> SelectionSetResult {
        let current = selectedRange()
        guard current.location != range.location || current.length != range.length else {
            return .skippedSameRange
        }
        setSelectedRange(range)
        return .applied
    }
}

struct PerformancePhaseTimer {
    private let start: CFAbsoluteTime
    private var phaseStart: CFAbsoluteTime
    private let phaseThresholdMS: Double
    private(set) var phaseTimings: [String] = []

    init(phaseThresholdMS: Double = 5) {
        let now = CFAbsoluteTimeGetCurrent()
        start = now
        phaseStart = now
        self.phaseThresholdMS = phaseThresholdMS
    }

    var totalMS: Double {
        (CFAbsoluteTimeGetCurrent() - start) * 1_000
    }

    var currentPhaseElapsedMS: Double {
        (CFAbsoluteTimeGetCurrent() - phaseStart) * 1_000
    }

    mutating func mark(_ name: String) {
        let now = CFAbsoluteTimeGetCurrent()
        let elapsedMS = (now - phaseStart) * 1_000
        if elapsedMS > phaseThresholdMS {
            phaseTimings.append("\(name)=\(String(format: "%.1f", elapsedMS))")
        }
        phaseStart = now
    }

    mutating func measure<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        let phaseStartBeforeMeasure = phaseStart
        phaseStart = CFAbsoluteTimeGetCurrent()
        defer {
            mark(name)
            phaseStart = max(phaseStart, phaseStartBeforeMeasure)
        }
        return try work()
    }

    func phaseSummary() -> String {
        phaseTimings.isEmpty ? "none" : phaseTimings.joined(separator: ",")
    }

    func shouldLog(diagnosticsActive: Bool = false, thresholdMS: Double = 20) -> Bool {
        diagnosticsActive || totalMS > thresholdMS
    }
}
