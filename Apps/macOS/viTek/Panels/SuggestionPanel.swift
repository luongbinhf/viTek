import AppKit
import SwiftUI
import VitekSession

/// The suggestion bar: completions of the word being typed, or predictions of the next word.
/// Uses a non-activating panel so clicking a candidate commits it directly without stealing focus
/// from the host application; `⌥1`–`⌥5` also choose via keyboard (see `VitekInputController`).
///
/// It must not hide text. At the end of a line, the usual place to type, it sits on the line right
/// after the caret, where there is nothing to cover. Inside a line it goes below the line.
@MainActor
enum SuggestionPanel {
    private static var glass: GlassPanel<SuggestionBar>?
    private static var lastCandidates: [WordCandidate] = []
    private static var lastCaret: NSRect = .zero
    private static var lastSelectedIndex = 0
    private static var lastPrimaryKeyBadge = "⇥"
    private static var isVisible = false

    /// `caret` is the caret's line as the client reports it. `fromAccessibility` marks a box read
    /// through the Accessibility API, which covers the whole line rather than hanging below it.
    static func show(
        _ candidates: [WordCandidate],
        completing: Bool,
        caret: NSRect,
        inline: Bool,
        selectedIndex: Int = 0,
        primaryKeyBadge: String = "⇥",
        fromAccessibility: Bool = false,
        onSelect: @escaping @MainActor (Int) -> Void = { _ in }
    ) {
        guard !candidates.isEmpty, caret != .zero else { return hide() }
        let clampedSelected = min(max(0, selectedIndex), candidates.count - 1)
        if isVisible,
           candidates == lastCandidates,
           caret == lastCaret,
           clampedSelected == lastSelectedIndex,
           primaryKeyBadge == lastPrimaryKeyBadge { return }
        lastCandidates = candidates
        lastCaret = caret
        lastSelectedIndex = clampedSelected
        lastPrimaryKeyBadge = primaryKeyBadge
        isVisible = true
        let bar = SuggestionBar(
            candidates: candidates,
            completing: completing,
            selectedIndex: clampedSelected,
            primaryKeyBadge: primaryKeyBadge,
            onSelect: onSelect
        )
        let glass = glass ?? GlassPanel(bar, acceptsMouseEvents: true)
        self.glass = glass
        let size = glass.update(bar)
        let screen = NSScreen.screens.first { $0.frame.contains(caret.origin) }?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? .zero

        // Clients report the caret's line from its top to about the font size; the middle of the
        // glyphs sits around its lower edge (measured in Notes and TextEdit: 1–6 pt below it).
        let textMiddle = fromAccessibility ? caret.midY : caret.minY - 3
        var origin = NSPoint(x: caret.maxX + 10, y: textMiddle - size.height / 2)
        if !inline || origin.x + size.width > screen.maxX - 4 {
            let gap = max(8, caret.height * 0.6) + 4
            origin = NSPoint(x: caret.minX - 6, y: caret.minY - size.height - gap)
            if origin.y < screen.minY + 4 { origin.y = caret.maxY + 6 }
        }
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        glass.show(at: NSRect(origin: origin, size: size))
    }

    static func hide() {
        isVisible = false
        lastCandidates = []
        lastCaret = .zero
        lastSelectedIndex = 0
        lastPrimaryKeyBadge = "⇥"
        glass?.hide()
    }
}

struct SuggestionBar: View {
    let candidates: [WordCandidate]
    let completing: Bool
    let selectedIndex: Int
    let primaryKeyBadge: String
    let onSelect: @MainActor (Int) -> Void
    @State private var hoveredIndex: Int?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(candidates.enumerated()), id: \.offset) { index, candidate in
                let isSelected = index == selectedIndex
                Button {
                    onSelect(index)
                } label: {
                    HStack(spacing: 4) {
                        if isSelected {
                            Text(primaryKeyBadge)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.accentColor)
                        } else {
                            Text("\(index + 1)")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.tertiary)
                        }
                        switch candidate.source {
                        case .calculation:
                            Text("=")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.teal)
                        case .correction:
                            Image(systemName: "sparkles")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.orange)
                        default:
                            EmptyView()
                        }
                        Text(candidate.text)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background {
                        if hoveredIndex == index {
                            Capsule().fill(Color.accentColor.opacity(0.28))
                        } else if isSelected {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.22))
                                .overlay(
                                    Capsule().strokeBorder(Color.accentColor.opacity(0.38), lineWidth: 0.5)
                                )
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    hoveredIndex = inside ? index : (hoveredIndex == index ? nil : hoveredIndex)
                }
            }
        }
        .padding(3)
        .floatingSurface(in: Capsule())
        .fixedSize()
    }
}
