//
//  NativeTextViewCoordinator+Autocorrect.swift
//  MarkdownEngine
//
//  Created by Luca Chen on 16.03.26.
//
//  Toggles AppKit's auto-correct, spell-check, grammar-check and quote
//  substitution off when the caret enters tokens where those features are
//  unwanted (code blocks, LaTeX, links). The decision is cached so it only
//  fires when the state actually changes.
//

import AppKit
import MarkdownEngineCore

extension NativeTextViewCoordinator {
    func updateAutocorrectSettings(
        _ textView: NSTextView,
        caretLocation: Int,
        codeTokens: [MarkdownToken]? = nil,
        latexTokens: [MarkdownToken]? = nil,
        allTokens: [MarkdownToken]? = nil
    ) {
        if configuration.editingMode == .source {
            let hadAutomaticChecking = textView.isAutomaticSpellingCorrectionEnabled
                || textView.isContinuousSpellCheckingEnabled
                || textView.isGrammarCheckingEnabled
                || textView.isAutomaticQuoteSubstitutionEnabled
                || textView.isAutomaticDataDetectionEnabled
            textView.isAutomaticSpellingCorrectionEnabled = false
            textView.isContinuousSpellCheckingEnabled = false
            textView.isGrammarCheckingEnabled = false
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDataDetectionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            cachedSpellingDisabled = true
            if hadAutomaticChecking {
                markdownEditorLogger.debug("Source mode automatic text checking disabled")
            }
            return
        }

        // Prefer precomputed tokens to avoid the expensive textView.string bridge on long docs.
        let fallbackParsed: ParsedDocument? = (codeTokens == nil || latexTokens == nil || allTokens == nil)
            ? parsedDocument(for: textView.string)
            : nil

        let inCode: Bool
        if let codeTokens = codeTokens {
            inCode = MarkdownDetection.isInsideCodeBlock(location: caretLocation, codeTokens: codeTokens)
        } else {
            inCode = fallbackParsed.map {
                MarkdownDetection.isInsideCodeBlock(location: caretLocation, markup: $0.markup)
            } ?? false
        }
        let inLatex: Bool
        if let latexTokens = latexTokens {
            inLatex = MarkdownDetection.isInsideLatex(location: caretLocation, latexTokens: latexTokens)
        } else {
            inLatex = fallbackParsed.map {
                MarkdownDetection.isInsideLatex(location: caretLocation, markup: $0.markup)
            } ?? false
        }
        let inSpellcheckSuppressedToken: Bool
        if let allTokens = allTokens {
            inSpellcheckSuppressedToken = allTokens.contains { token in
                (token.kind == .wikiLink || token.kind == .link || token.kind == .image || token.kind == .imageEmbed)
                    && NSLocationInRange(caretLocation, token.range)
            }
        } else {
            inSpellcheckSuppressedToken = (fallbackParsed?.tokens ?? []).contains { token in
                (token.kind == .wikiLink || token.kind == .link || token.kind == .image || token.kind == .imageEmbed)
                    && NSLocationInRange(caretLocation, token.range)
            }
        }
        let shouldDisableSpelling = inCode || inLatex || inSpellcheckSuppressedToken

        let desiredAutomaticCheckingEnabled = !shouldDisableSpelling
        if cachedSpellingDisabled == shouldDisableSpelling,
           textView.isAutomaticSpellingCorrectionEnabled == desiredAutomaticCheckingEnabled,
           textView.isContinuousSpellCheckingEnabled == desiredAutomaticCheckingEnabled,
           textView.isGrammarCheckingEnabled == desiredAutomaticCheckingEnabled,
           textView.isAutomaticQuoteSubstitutionEnabled == desiredAutomaticCheckingEnabled,
           textView.isAutomaticDataDetectionEnabled == desiredAutomaticCheckingEnabled {
            return
        }
        cachedSpellingDisabled = shouldDisableSpelling

        textView.isAutomaticSpellingCorrectionEnabled = desiredAutomaticCheckingEnabled
        textView.isContinuousSpellCheckingEnabled = desiredAutomaticCheckingEnabled
        textView.isGrammarCheckingEnabled = desiredAutomaticCheckingEnabled
        textView.isAutomaticQuoteSubstitutionEnabled = desiredAutomaticCheckingEnabled
        textView.isAutomaticDataDetectionEnabled = desiredAutomaticCheckingEnabled
        textView.isAutomaticDashSubstitutionEnabled = false
    }

    func isInsideCode(range: NSRange, in text: String) -> Bool {
        let parsed = parsedDocument(for: text)
        return MarkdownDetection.isInsideCodeBlock(range: range, codeTokens: parsed.codeTokens)
    }

    func isInsideLatex(location: Int, in text: String) -> Bool {
        let parsed = parsedDocument(for: text)
        if MarkdownDetection.isInsideLatex(location: location, latexTokens: parsed.latexTokens) {
            return true
        }
        return MarkdownDetection.isInsideLatex(location: location, latexTokens: parsed.blockLatexTokens)
    }

    func isInsideSpellcheckSuppressedToken(location: Int, in text: String) -> Bool {
        let parsed = parsedDocument(for: text)
        return parsed.tokens.contains { token in
            guard token.kind == .wikiLink || token.kind == .link || token.kind == .image || token.kind == .imageEmbed else {
                return false
            }
            return NSLocationInRange(location, token.range)
        }
    }

    func isInsideSpellcheckSuppressedToken(range: NSRange, in text: String) -> Bool {
        let parsed = parsedDocument(for: text)
        return parsed.tokens.contains { token in
            guard token.kind == .wikiLink || token.kind == .link || token.kind == .image || token.kind == .imageEmbed else {
                return false
            }
            return NSIntersectionRange(token.range, range).length > 0
        }
    }
}
