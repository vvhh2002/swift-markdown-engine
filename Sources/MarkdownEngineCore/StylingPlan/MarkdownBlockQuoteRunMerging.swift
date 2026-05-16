//
//  MarkdownBlockQuoteRunMerging.swift
//  MarkdownEngineCore
//
//  Platform-neutral blockquote drawing range helpers.
//

import Foundation

public struct MarkdownBlockQuoteRun: Sendable, Equatable {
    public let range: NSRange
    public let level: Int

    public init(range: NSRange, level: Int) {
        self.range = range
        self.level = level
    }
}

public struct MarkdownBlockQuoteBarRun: Sendable, Equatable {
    public let range: NSRange
    public let depth: Int

    public init(range: NSRange, depth: Int) {
        self.range = range
        self.depth = depth
    }
}

public enum MarkdownBlockQuoteRunMerging {
    public static func visualBarRuns(from runs: [MarkdownBlockQuoteRun], in text: String) -> [MarkdownBlockQuoteBarRun] {
        let nsText = text as NSString
        let expandedRuns = runs
            .filter { isValid(range: $0.range, upperBound: nsText.length) && $0.level > 0 }
            .flatMap { run in
                (1...run.level).map { depth in
                    MarkdownBlockQuoteBarRun(range: run.range, depth: depth)
                }
            }
            .sorted {
                if $0.depth != $1.depth {
                    return $0.depth < $1.depth
                }
                return $0.range.location < $1.range.location
            }

        return merge(expandedRuns, in: nsText) { $0.depth == $1.depth } makeRun: { lhs, rhs in
            MarkdownBlockQuoteBarRun(range: mergedRange(lhs.range, rhs.range), depth: lhs.depth)
        }
    }

    private static func merge<Run>(
        _ runs: [Run],
        in text: NSString,
        canMergeRun: (Run, Run) -> Bool,
        makeRun: (Run, Run) -> Run
    ) -> [Run] where Run: BlockQuoteRangeProviding {
        var merged: [Run] = []
        for run in runs {
            guard let last = merged.last else {
                merged.append(run)
                continue
            }

            if canMergeRun(last, run), canMergeRanges(last.range, run.range, in: text) {
                merged[merged.count - 1] = makeRun(last, run)
            } else {
                merged.append(run)
            }
        }
        return merged
    }

    private static func canMergeRanges(_ lhs: NSRange, _ rhs: NSRange, in text: NSString) -> Bool {
        let lhsEnd = NSMaxRange(lhs)
        if rhs.location <= lhsEnd {
            return true
        }

        let gapRange = NSRange(location: lhsEnd, length: rhs.location - lhsEnd)
        guard isValid(range: gapRange, upperBound: text.length) else { return false }
        let gap = text.substring(with: gapRange)
        guard gap.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        let normalizedGap = gap
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lineBreakCount = normalizedGap.reduce(0) { count, character in
            character == "\n" ? count + 1 : count
        }

        if lineBreakCount == 0 {
            return true
        }
        if lineBreakCount == 1 {
            return !rangeEndsWithLineBreak(lhs, in: text)
        }
        return false
    }

    private static func mergedRange(_ lhs: NSRange, _ rhs: NSRange) -> NSRange {
        let location = min(lhs.location, rhs.location)
        let end = max(NSMaxRange(lhs), NSMaxRange(rhs))
        return NSRange(location: location, length: end - location)
    }

    private static func isValid(range: NSRange, upperBound: Int) -> Bool {
        range.location >= 0 && range.length >= 0 && NSMaxRange(range) <= upperBound
    }

    private static func rangeEndsWithLineBreak(_ range: NSRange, in text: NSString) -> Bool {
        let end = NSMaxRange(range)
        guard end > 0, end <= text.length else { return false }
        let character = text.character(at: end - 1)
        return character == 10 || character == 13
    }
}

private protocol BlockQuoteRangeProviding {
    var range: NSRange { get }
}

extension MarkdownBlockQuoteRun: BlockQuoteRangeProviding {}
extension MarkdownBlockQuoteBarRun: BlockQuoteRangeProviding {}
