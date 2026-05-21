//
//  MarkdownTableToolbar.swift
//  MarkdownEngineAppKit
//
//  Floating table editing controls for AppKit hosts.
//

import Foundation
import MarkdownEngineCore
import SwiftUI

public struct MarkdownTableToolbar: View {
    public let selection: TableSelection
    public let availableWidth: CGFloat?
    public let onCommand: (MarkdownTableEditCommand) -> Void
    public let onResize: (_ columnCount: Int, _ bodyRowCount: Int) -> Void

    @State private var scrollTarget: ToolbarScrollTarget = .counts
    @State private var contentWidth: CGFloat = 0
    @State private var viewportWidth: CGFloat = 0
    private static let contentHeight: CGFloat = 34
    private static let dividerHeight: CGFloat = 24

    public init(
        selection: TableSelection,
        availableWidth: CGFloat? = nil,
        onCommand: @escaping (MarkdownTableEditCommand) -> Void,
        onResize: @escaping (_ columnCount: Int, _ bodyRowCount: Int) -> Void
    ) {
        self.selection = selection
        self.availableWidth = availableWidth
        self.onCommand = onCommand
        self.onResize = onResize
    }

    public var body: some View {
        toolbarSurface {
            if let maximumWidth = maximumToolbarWidth {
                constrainedToolbar(maximumWidth: maximumWidth)
            } else {
                toolbarContent
            }
        }
    }

    private var toolbarContent: some View {
        HStack(spacing: 6) {
            countControls
                .id(ToolbarScrollTarget.counts)
            toolbarDivider
            commandButton("plus.rectangle.on.rectangle", "Insert Row Above", .insertRowAbove)
            commandButton("plus.rectangle", "Insert Row Below", .insertRowBelow)
            commandButton("minus.rectangle", "Delete Row", .deleteRow)
            commandButton("arrow.up", "Move Row Up", .moveRowUp)
            commandButton("arrow.down", "Move Row Down", .moveRowDown)
                .id(ToolbarScrollTarget.rows)
            toolbarDivider
            commandButton("plus.square.on.square", "Insert Column Before", .insertColumnBefore)
            commandButton("plus.square", "Insert Column After", .insertColumnAfter)
            commandButton("minus.square", "Delete Column", .deleteColumn)
            commandButton("arrow.left", "Move Column Left", .moveColumnLeft)
            commandButton("arrow.right", "Move Column Right", .moveColumnRight)
                .id(ToolbarScrollTarget.columns)
            toolbarDivider
            alignmentButton("text.alignleft", "Align Left", .left, .alignColumnLeft)
            alignmentButton("text.aligncenter", "Align Center", .center, .alignColumnCenter)
            alignmentButton("text.alignright", "Align Right", .right, .alignColumnRight)
            alignmentButton("text.justify.leading", "No Alignment", .none, .alignColumnNone)
                .id(ToolbarScrollTarget.alignment)
        }
        .frame(height: Self.contentHeight, alignment: .center)
        .fixedSize(horizontal: true, vertical: true)
    }

    private var maximumToolbarWidth: CGFloat? {
        availableWidth.map { max(144, $0) }
    }

    private var shouldShowScrollButtons: Bool {
        toolbarOverflows(contentWidth: contentWidth, viewportWidth: viewportWidth)
    }

    private func toolbarOverflows(contentWidth: CGFloat, viewportWidth: CGFloat) -> Bool {
        guard let maximumToolbarWidth else { return false }
        let effectiveViewportWidth = viewportWidth > 0 ? viewportWidth : maximumToolbarWidth
        return contentWidth > effectiveViewportWidth + 1
            || contentWidth > maximumToolbarWidth + 1
    }

    private func constrainedToolbar(maximumWidth: CGFloat) -> some View {
        ScrollViewReader { proxy in
            HStack(spacing: 4) {
                if shouldShowScrollButtons {
                    scrollButton("chevron.left", "Scroll Table Toolbar Left", "markdown-table-toolbar-scroll-left") {
                        moveScrollTarget(by: -1, proxy: proxy)
                    }
                    .disabled(scrollTarget == ToolbarScrollTarget.allCases.first)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    toolbarContent
                        .background(WidthReaderPreference())
                        .onPreferenceChange(TableToolbarContentWidthKey.self) { width in
                            contentWidth = width
                            resetScrollTargetIfNeeded(proxy: proxy, contentWidth: width, viewportWidth: viewportWidth)
                        }
                }
                .frame(maxWidth: max(96, maximumWidth - (shouldShowScrollButtons ? 64 : 0)))
                .frame(height: Self.contentHeight, alignment: .center)
                .background(ViewportWidthReaderPreference())
                .onPreferenceChange(TableToolbarViewportWidthKey.self) { width in
                    viewportWidth = width
                    resetScrollTargetIfNeeded(proxy: proxy, contentWidth: contentWidth, viewportWidth: width)
                }

                if shouldShowScrollButtons {
                    scrollButton("chevron.right", "Scroll Table Toolbar Right", "markdown-table-toolbar-scroll-right") {
                        moveScrollTarget(by: 1, proxy: proxy)
                    }
                    .disabled(scrollTarget == ToolbarScrollTarget.allCases.last)
                }
            }
            .frame(maxWidth: maximumWidth, alignment: .leading)
            .frame(height: Self.contentHeight, alignment: .center)
        }
        .frame(height: Self.contentHeight, alignment: .center)
    }

    private func toolbarSurface<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(radius: 6, y: 2)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("markdown-table-toolbar")
    }

    private var toolbarDivider: some View {
        Divider()
            .frame(height: Self.dividerHeight)
    }

    private func moveScrollTarget(by delta: Int, proxy: ScrollViewProxy) {
        let targets = ToolbarScrollTarget.allCases
        guard let currentIndex = targets.firstIndex(of: scrollTarget) else { return }
        let nextIndex = min(max(currentIndex + delta, targets.startIndex), targets.index(before: targets.endIndex))
        let nextTarget = targets[nextIndex]
        scrollTarget = nextTarget
        withAnimation(.easeInOut(duration: 0.18)) {
            proxy.scrollTo(nextTarget, anchor: delta < 0 ? .leading : .trailing)
        }
    }

    private func resetScrollTargetIfNeeded(
        proxy: ScrollViewProxy,
        contentWidth: CGFloat,
        viewportWidth: CGFloat
    ) {
        guard !toolbarOverflows(contentWidth: contentWidth, viewportWidth: viewportWidth),
              scrollTarget != .counts else {
            return
        }
        scrollTarget = .counts
        proxy.scrollTo(ToolbarScrollTarget.counts, anchor: .leading)
    }

    private var countControls: some View {
        HStack(spacing: 4) {
            resizeButton("tablecells.badge.ellipsis", "Remove Column", "markdown-table-remove-column") {
                onResize(max(1, selection.columnCount - 1), selection.bodyRowCount)
            }
            TextField(
                "Columns",
                value: Binding(
                    get: { selection.columnCount },
                    set: { onResize(max(1, $0), selection.bodyRowCount) }
                ),
                formatter: Self.countFormatter
            )
            .font(.caption.monospacedDigit())
            .textFieldStyle(.roundedBorder)
            .frame(width: 40)
            .accessibilityIdentifier("markdown-table-column-count")
            Text("x")
                .font(.caption.monospacedDigit())
            resizeButton("tablecells", "Add Column", "markdown-table-add-column") {
                onResize(selection.columnCount + 1, selection.bodyRowCount)
            }
            resizeButton("rectangle.compress.vertical", "Remove Row", "markdown-table-remove-row") {
                onResize(selection.columnCount, max(1, selection.bodyRowCount - 1))
            }
            TextField(
                "Rows",
                value: Binding(
                    get: { selection.bodyRowCount },
                    set: { onResize(selection.columnCount, max(1, $0)) }
                ),
                formatter: Self.countFormatter
            )
            .font(.caption.monospacedDigit())
            .textFieldStyle(.roundedBorder)
            .frame(width: 40)
            .accessibilityIdentifier("markdown-table-row-count")
            resizeButton("rectangle.expand.vertical", "Add Row", "markdown-table-add-row") {
                onResize(selection.columnCount, selection.bodyRowCount + 1)
            }
        }
    }

    private static var countFormatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = 1
        formatter.maximum = 999
        return formatter
    }

    private func resizeButton(
        _ systemName: String,
        _ label: String,
        _ identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .accessibilityLabel(label)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityIdentifier(identifier)
    }

    private func scrollButton(
        _ systemName: String,
        _ label: String,
        _ identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.caption.weight(.semibold))
                .frame(width: 24, height: 24)
                .accessibilityLabel(label)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityIdentifier(identifier)
    }

    private func commandButton(
        _ systemName: String,
        _ label: String,
        _ command: MarkdownTableEditCommand
    ) -> some View {
        Button {
            onCommand(command)
        } label: {
            Image(systemName: systemName)
                .accessibilityLabel(label)
        }
        .buttonStyle(.borderless)
        .disabled(!selection.availability.canApply(command))
        .help(label)
        .accessibilityIdentifier("markdown-table-\(command.rawValue)")
    }

    private func alignmentButton(
        _ systemName: String,
        _ label: String,
        _ alignment: MarkdownTableAlignment,
        _ command: MarkdownTableEditCommand
    ) -> some View {
        Button {
            onCommand(command)
        } label: {
            Image(systemName: systemName)
                .accessibilityLabel(label)
                .padding(3)
                .background(selection.currentColumnAlignment == alignment ? Color.accentColor.opacity(0.18) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.borderless)
        .disabled(!selection.availability.canApply(command))
        .help(label)
        .accessibilityIdentifier("markdown-table-\(command.rawValue)")
    }
}

private enum ToolbarScrollTarget: Int, CaseIterable, Hashable {
    case counts
    case rows
    case columns
    case alignment
}

private struct WidthReaderPreference: View {
    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(key: TableToolbarContentWidthKey.self, value: proxy.size.width)
        }
    }
}

private struct ViewportWidthReaderPreference: View {
    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(key: TableToolbarViewportWidthKey.self, value: proxy.size.width)
        }
    }
}

private struct TableToolbarContentWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TableToolbarViewportWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
