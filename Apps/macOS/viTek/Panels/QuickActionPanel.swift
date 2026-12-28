import AppKit
import Observation
import SwiftUI
import VitekSession

@MainActor
@Observable
final class QuickActionPanelState {
    var sourcePreview = ""
    var hasSourceText = false
    var replacesSelection = false
    var searchQuery = ""
    var actions: [QuickActionPanel.ActionItem] = []
    var selectedIndex = 0
    var runningActionID: String?
    var errorMessage: String?
}

/// Minimal, Spotlight-style Liquid Glass Quick Text & AI Action Palette (`⌃⌥A`).
/// Backed by `@Observable` state so arrow navigation (`↑`/`↓`), hover, and live search incur
/// zero panel resizes or view rebuilds.
@MainActor
enum QuickActionPanel {
    struct ActionItem: Identifiable {
        enum Execution {
            case deterministic(TextConverter.LegacyEncoding)
            case aiNormalizeTeencode
            case aiAutoPunctuate
            case aiRestoreDiacritics
            case aiProofreadHomophones
            case aiPolishProfessional
        }

        let id: String
        let title: String
        let keywords: String
        let isAI: Bool
        let execution: Execution
    }

    private static let state = QuickActionPanelState()
    private static var glass: GlassPanel<QuickActionPopupView>?
    private static var allActions: [ActionItem] = []
    private static var sourceText = ""
    private static var lastCaret: NSRect = .zero
    private static var onApply: (@MainActor (String) -> Void)?
    private static var runningTask: Task<Void, Never>?
    private static var outsideClickMonitor: Any?
    private static let maxDeterministicBytes = 256 * 1024
    private static let fixedPanelSize = NSSize(width: 368, height: 424)
    private(set) static var isVisible = false

    static func toggle(
        caret: NSRect,
        sourceText: String,
        replacesSelection: Bool,
        onApply: @escaping @MainActor (String) -> Void
    ) {
        if isVisible {
            hide()
            return
        }
        show(caret: caret, sourceText: sourceText, replacesSelection: replacesSelection, onApply: onApply)
    }

    static func show(
        caret: NSRect,
        sourceText: String,
        replacesSelection: Bool,
        onApply: @escaping @MainActor (String) -> Void
    ) {
        runningTask?.cancel()
        runningTask = nil
        lastCaret = caret
        let clean = sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : sourceText
        self.sourceText = clean
        self.onApply = onApply

        state.sourcePreview = previewText(for: clean)
        state.hasSourceText = !clean.isEmpty
        state.replacesSelection = replacesSelection
        state.searchQuery = ""
        allActions = buildActions()
        state.actions = allActions
        state.selectedIndex = 0
        state.runningActionID = nil
        state.errorMessage = nil

        presentAtCaret()
    }

    static func hide() {
        runningTask?.cancel()
        runningTask = nil
        removeOutsideClickMonitor()
        sourceText = ""
        allActions = []
        state.sourcePreview = ""
        state.hasSourceText = false
        state.searchQuery = ""
        state.runningActionID = nil
        state.errorMessage = nil
        state.actions = []
        isVisible = false
        onApply = nil
        glass?.hide()
    }

    static func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard isVisible else { return false }
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])

        if event.keyCode == 0x35 { // Escape
            if !state.searchQuery.isEmpty {
                state.searchQuery = ""
                applyFilter()
            } else if runningTask != nil {
                runningTask?.cancel()
                runningTask = nil
                state.runningActionID = nil
            } else {
                hide()
            }
            return true
        }

        // Never freeze typing while an AI or large deterministic action runs: cancel/dismiss and let
        // normal keystrokes reach the focused document.
        if state.runningActionID != nil {
            return false
        }

        if event.keyCode == 0x7E || (mods == [.control] && event.keyCode == 0x23) { // Up or ⌃P
            if !state.actions.isEmpty {
                state.selectedIndex = (state.selectedIndex - 1 + state.actions.count) % state.actions.count
            }
            return true
        }
        if event.keyCode == 0x7D || (mods == [.control] && event.keyCode == 0x2D) { // Down or ⌃N
            if !state.actions.isEmpty {
                state.selectedIndex = (state.selectedIndex + 1) % state.actions.count
            }
            return true
        }

        if event.keyCode == 0x24 || event.keyCode == 0x4C { // Return / Enter
            if state.actions.indices.contains(state.selectedIndex) {
                trigger(at: state.selectedIndex)
            } else {
                hide()
            }
            return true
        }

        let digitCodes: [UInt16] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]
        if (mods == [.command] || (mods.isEmpty && state.searchQuery.isEmpty)),
           let digitIdx = digitCodes.firstIndex(of: event.keyCode),
           state.actions.indices.contains(digitIdx) {
            trigger(at: digitIdx)
            return true
        }

        if event.keyCode == 0x33 { // Backspace
            if !state.searchQuery.isEmpty {
                state.searchQuery.removeLast()
                applyFilter()
            }
            return true
        }

        if mods.intersection([.command, .control, .option]).isEmpty,
           let chars = event.characters, !chars.isEmpty,
           chars.allSatisfy({ !$0.isNewline && $0 != "\t" }) {
            state.searchQuery.append(chars)
            applyFilter()
            return true
        }

        return false
    }

    private static func applyFilter() {
        let trimmed = state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            state.actions = allActions
        } else {
            let foldedQuery = TextConverter.stripVietnameseAccents(TextConverter.lowercaseVietnamese(trimmed))
            state.actions = allActions.filter { item in
                let foldedTitle = TextConverter.stripVietnameseAccents(TextConverter.lowercaseVietnamese(item.title))
                if foldedTitle.contains(foldedQuery) { return true }
                return item.keywords.contains(foldedQuery)
            }
        }
        state.selectedIndex = 0
        state.errorMessage = nil
    }

    private static func buildActions() -> [ActionItem] {
        var list: [ActionItem] = []
        if #available(macOS 26.0, *), WritingSuggestion.readiness().canGenerate {
            list.append(ActionItem(id: "ai.teencode", title: "Dịch ngược teencode theo ngữ cảnh", keywords: "ai teencode chat dich viet tat", isAI: true, execution: .aiNormalizeTeencode))
            list.append(ActionItem(id: "ai.punctuate", title: "Tự động thêm dấu câu & viết hoa", keywords: "ai dau cau cham phay viet hoa punctuate", isAI: true, execution: .aiAutoPunctuate))
            list.append(ActionItem(id: "ai.restore", title: "Khôi phục dấu chữ tiếng Việt", keywords: "ai khoi phuc them dau khong dau diacritics", isAI: true, execution: .aiRestoreDiacritics))
            list.append(ActionItem(id: "ai.proofread", title: "Sửa chính tả đồng âm", keywords: "ai chinh ta dong am proofread loi", isAI: true, execution: .aiProofreadHomophones))
            list.append(ActionItem(id: "ai.polish", title: "Chuẩn hoá lịch sự công sở", keywords: "ai lich su cong so email polish chuyen nghiep", isAI: true, execution: .aiPolishProfessional))
        }
        list.append(ActionItem(id: "conv.polish", title: "Hoàn thiện câu tiếng Việt (Ngoại tuyến)", keywords: "hoan thien cau chinh ta dau cau teencode polish offline", isAI: false, execution: .deterministic(.polishVietnameseSentence)))
        list.append(ActionItem(id: "conv.proofread", title: "Sửa lỗi chính tả đồng âm (Ngoại tuyến)", keywords: "sua chinh ta dong am loi proofread offline", isAI: false, execution: .deterministic(.proofreadSpelling)))
        list.append(ActionItem(id: "conv.teencode", title: "Dịch ngược teencode → tiếng Việt", keywords: "teencode chat viet tat dich ko dc", isAI: false, execution: .deterministic(.normalizeTeencode)))
        list.append(ActionItem(id: "conv.retro", title: "Chuyển Telex/VNI gõ nhầm → tiếng Việt", keywords: "telex vni go nham retro chuyen lai", isAI: false, execution: .deterministic(.retroConvertTelexVNI)))
        list.append(ActionItem(id: "conv.punctuate", title: "Thêm dấu câu & viết hoa nhanh", keywords: "dau cau cham phay hoi viet hoa", isAI: false, execution: .deterministic(.autoPunctuate)))
        list.append(ActionItem(id: "conv.diacritics", title: "Khôi phục dấu tiếng Việt (Ngoại tuyến)", keywords: "khoi phuc them dau offline khong dau", isAI: false, execution: .deterministic(.restoreDiacriticsOffline)))
        list.append(ActionItem(id: "conv.clean", title: "Dọn định dạng PDF / Web", keywords: "don dep dinh dang pdf web khoang trang", isAI: false, execution: .deterministic(.cleanFormatting)))
        list.append(ActionItem(id: "conv.numbers", title: "Đọc số thành chữ tiếng Việt", keywords: "doc so thanh chu tien vnd number", isAI: false, execution: .deterministic(.numberToVietnameseWords)))
        list.append(ActionItem(id: "conv.toneModern", title: "Chuẩn hoá dấu kiểu mới (hoà, thuý)", keywords: "kieu moi hoa thuy khoe dat dau modern", isAI: false, execution: .deterministic(.modernToneStyle)))
        list.append(ActionItem(id: "conv.toneTraditional", title: "Chuẩn hoá dấu kiểu cũ (hòa, thúy)", keywords: "kieu cu hoa thuy khoe dat dau traditional", isAI: false, execution: .deterministic(.traditionalToneStyle)))
        list.append(ActionItem(id: "conv.slug", title: "Tạo URL slug không dấu", keywords: "url slug duong dan seo khong dau gach ngang", isAI: false, execution: .deterministic(.urlSlug)))
        list.append(ActionItem(id: "conv.unicode", title: "Sửa font cũ → Unicode NFC", keywords: "font cu vni tcvn3 abc unicode nfc", isAI: false, execution: .deterministic(.autoToUnicode)))
        list.append(ActionItem(id: "conv.strip", title: "Bỏ dấu tiếng Việt", keywords: "bo dau xoa dau khong dau strip ascii", isAI: false, execution: .deterministic(.stripAccents)))
        list.append(ActionItem(id: "conv.title", title: "Viết Hoa Đầu Từ", keywords: "viet hoa dau tu title case", isAI: false, execution: .deterministic(.titleCase)))
        list.append(ActionItem(id: "conv.upper", title: "CHỮ HOA TIẾNG VIỆT", keywords: "chu hoa in hoa uppercase", isAI: false, execution: .deterministic(.uppercase)))
        return list
    }

    private static func trigger(at index: Int) {
        guard state.actions.indices.contains(index) else { return }
        guard !sourceText.isEmpty else {
            state.errorMessage = "Hãy bôi đen văn bản hoặc sao chép trước."
            return
        }
        state.selectedIndex = index
        let action = state.actions[index]
        let input = sourceText
        let apply = onApply

        switch action.execution {
        case .deterministic(let mode):
            if input.utf8.count > maxDeterministicBytes {
                state.errorMessage = "Văn bản vượt quá giới hạn 256 KB."
                return
            }
            state.runningActionID = action.id
            state.errorMessage = nil
            runningTask = Task { @MainActor in
                let converted = await Task.detached(priority: .userInitiated) {
                    TextConverter.convert(input, mode: mode)
                }.value
                guard !Task.isCancelled, isVisible else { return }
                hide()
                apply?(converted)
            }

        case .aiNormalizeTeencode, .aiAutoPunctuate, .aiRestoreDiacritics, .aiProofreadHomophones, .aiPolishProfessional:
            guard #available(macOS 26.0, *) else { return }
            let taskMode: WritingTaskMode = switch action.execution {
            case .aiNormalizeTeencode: .normalizeTeencode
            case .aiAutoPunctuate: .autoPunctuate
            case .aiRestoreDiacritics: .restoreDiacritics
            case .aiProofreadHomophones: .proofreadHomophones
            case .aiPolishProfessional: .polishProfessional
            case .deterministic: .proofreadHomophones
            }
            state.runningActionID = action.id
            state.errorMessage = nil
            runningTask = Task { @MainActor in
                do {
                    let output = try await WritingSuggestion.runTask(mode: taskMode, input: input)
                    guard !Task.isCancelled, isVisible else { return }
                    hide()
                    apply?(output.text)
                } catch {
                    guard !Task.isCancelled, isVisible else { return }
                    state.runningActionID = nil
                    runningTask = nil
                    state.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private static func presentAtCaret() {
        if glass == nil {
            let view = QuickActionPopupView(
                state: state,
                onTriggerIndex: { idx in trigger(at: idx) },
                onClearSearch: {
                    state.searchQuery = ""
                    applyFilter()
                },
                onOpenStudio: {
                    let draft = sourceText
                    hide()
                    if #available(macOS 26.0, *) {
                        WritingWindow.show(draft: draft)
                    } else {
                        SettingsWindow.show(page: .clipboard)
                    }
                }
            )
            glass = GlassPanel(view, cornerStyle: .rounded(16), acceptsMouseEvents: true)
        }

        guard let glass else { return }
        let size = fixedPanelSize
        let screen = (lastCaret != .zero
            ? NSScreen.screens.first { $0.frame.contains(lastCaret.origin) }?.visibleFrame
            : nil)
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        var origin: NSPoint
        if lastCaret != .zero {
            origin = NSPoint(x: lastCaret.minX, y: lastCaret.minY - size.height - 8)
            if origin.y < screen.minY + 10 {
                origin.y = min(screen.maxY - size.height - 10, lastCaret.maxY + 8)
            }
        } else {
            origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        }
        origin.x = min(max(origin.x, screen.minX + 10), screen.maxX - size.width - 10)
        origin.y = min(max(origin.y, screen.minY + 10), screen.maxY - size.height - 10)

        isVisible = true
        glass.show(at: NSRect(origin: origin, size: size))
        installOutsideClickMonitor()
    }

    private static func installOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            MainActor.assumeIsolated {
                guard isVisible else { return }
                let mouse = NSEvent.mouseLocation
                if let frame = glass?.panel.frame, !frame.contains(mouse) {
                    hide()
                }
            }
        }
    }

    private static func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private static func previewText(for raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return "Chưa có văn bản" }
        return collapsed.count <= 56 ? collapsed : String(collapsed.prefix(56)) + "…"
    }
}

private struct QuickActionPopupView: View {
    let state: QuickActionPanelState
    let onTriggerIndex: @MainActor (Int) -> Void
    let onClearSearch: @MainActor () -> Void
    let onOpenStudio: @MainActor () -> Void
    @State private var hoveredIndex: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Compact source preview header
            HStack(spacing: 6) {
                Text(state.replacesSelection ? "Đang chọn:" : "Clipboard:")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Text(state.sourcePreview)
                    .font(.system(size: 12))
                    .foregroundStyle(state.hasSourceText ? .primary : .tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if #available(macOS 26.0, *) {
                    Button {
                        onOpenStudio()
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Mở khung AI Viết")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Live accent-insensitive action filter
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if state.searchQuery.isEmpty {
                    Text("Lọc công cụ chữ / AI…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(state.searchQuery)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if !state.searchQuery.isEmpty {
                    Button(action: onClearSearch) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Compact scrollable single-line action rows inside fixed frame (zero resize jitter)
            Group {
                if state.actions.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 20))
                            .foregroundStyle(.tertiary)
                        Text("Không khớp “\(state.searchQuery)”")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 2) {
                                ForEach(Array(state.actions.enumerated()), id: \.element.id) { idx, item in
                                    let isSelected = idx == state.selectedIndex
                                    let isHovered = hoveredIndex == idx
                                    let isRunning = state.runningActionID == item.id

                                    HStack(spacing: 8) {
                                        Text(idx < 9 ? "\(idx + 1)" : "·")
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(isSelected ? .white : .secondary)
                                            .frame(width: 19, height: 19)
                                            .background(
                                                isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            )

                                        Text(item.title)
                                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .padding(.vertical, 1)

                                        Spacer(minLength: 4)

                                        if isRunning {
                                            ProgressView().controlSize(.small)
                                        } else if item.isAI {
                                            Text("AI")
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundStyle(.indigo)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Color.indigo.opacity(0.12), in: Capsule())
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .frame(height: 28)
                                    .id(item.id)
                                    .background {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected
                                                  ? Color.accentColor.opacity(0.16)
                                                  : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
                                    }
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .opacity((!state.hasSourceText || state.runningActionID != nil) ? 0.5 : 1)
                                    .onTapGesture {
                                        guard state.hasSourceText, state.runningActionID == nil else { return }
                                        onTriggerIndex(idx)
                                    }
                                    .onHover { inside in
                                        hoveredIndex = inside ? idx : (hoveredIndex == idx ? nil : hoveredIndex)
                                        if inside, state.runningActionID == nil { state.selectedIndex = idx }
                                    }
                                }
                            }
                        }
                        .onChange(of: state.selectedIndex) { _, newIdx in
                            if state.actions.indices.contains(newIdx) {
                                proxy.scrollTo(state.actions[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let error = state.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
            }

            // Minimal footer
            HStack(spacing: 6) {
                Text("↵ Áp dụng")
                Text("·").foregroundStyle(.quaternary)
                Text(state.actions.isEmpty ? "Esc xoá lọc" : "1–\(min(state.actions.count, 9)) nhanh")
                Text("·").foregroundStyle(.quaternary)
                Text("Esc đóng")
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
        }
        .padding(12)
        .frame(width: 368, height: 424)
        .floatingSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
