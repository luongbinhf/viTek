import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VitekEngine
import VitekSession

// MARK: Bộ gõ

/// Chrome and Electron apps tell viTek where the caret is only through the Accessibility API; without
/// that permission they get no suggestion bar.
struct CaretAccessRow: View {
    @State private var allowed = AccessibilityCaret.isAllowed

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Quyền Trợ năng (Chrome/VS Code & chốt phím tắt)") {
                if allowed {
                    Label("Đã cấp", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button("Cấp quyền…") { AccessibilityCaret.requestAccess() }
                        .glassButton()
                }
            }
            Footnote("Tuỳ chọn: chỉ dùng để đọc toạ độ con trỏ cho thanh gợi ý trong Chromium/Electron và đếm phím Command (flagsChanged, không đọc phím chữ).")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            allowed = AccessibilityCaret.isAllowed
            if allowed { CommandModifierMonitor.shared.start() }
        }
    }
}

struct TypingPage: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        Form {
            Section("Cơ bản") {
                Picker("Đặt dấu", selection: $settings.toneStyle) {
                    Text("Kiểu mới (hoà, khoẻ, thuý)").tag(ToneStyle.modern)
                    Text("Kiểu cũ (hòa, khỏe, thúy)").tag(ToneStyle.traditional)
                }
                Toggle("Nhớ chế độ Việt / Anh riêng cho từng ứng dụng",
                       isOn: $settings.rememberAppMode)
                Toggle("Hiện chỉ báo khi đổi chế độ",
                       isOn: $settings.showModeSwitchHUD)
                Picker("Vị trí chỉ báo & Clipboard", selection: $settings.overlayPlacement) {
                    Text("Notch & Dynamic Island").tag(SettingsStore.OverlayPlacement.notchIsland)
                    Text("Cạnh con trỏ").tag(SettingsStore.OverlayPlacement.caret)
                }
                Toggle("Gợi ý từ", isOn: $settings.showSuggestions)
                if settings.showSuggestions {
                    Picker("Phím nhận gợi ý", selection: $settings.suggestionAcceptKey) {
                        Text("Tab — 1 phím (Khuyên dùng)").tag(SuggestionAcceptKey.tab)
                        Text("Tab hoặc Space — nhanh cho văn bản").tag(SuggestionAcceptKey.tabOrSpace)
                        Text("⌥ Space — giữ Tab cho ứng dụng").tag(SuggestionAcceptKey.optionSpace)
                    }
                    Footnote(suggestionShortcutNote(for: settings.suggestionAcceptKey))
                    CaretAccessRow()
                }
            }

            Section("Phím tắt nhanh") {
                Picker("Đổi nhanh Việt ↔ Anh", selection: $settings.modeToggleHotkey) {
                    ForEach(SettingsStore.ModeToggleHotkey.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Picker("Dán nhanh Clipboard", selection: $settings.clipboardHotkey) {
                    ForEach(SettingsStore.PaletteHotkey.allCases, id: \.self) { mode in
                        Text(mode.label(for: "V")).tag(mode)
                    }
                }
                Picker("Công cụ chữ & AI nhanh", selection: $settings.quickActionHotkey) {
                    ForEach(SettingsStore.PaletteHotkey.allCases, id: \.self) { mode in
                        Text(mode.label(for: "A")).tag(mode)
                    }
                }
            }

            Section("Chính tả & Phục hồi") {
                Toggle("Kiểm tra chính tả tiếng Việt", isOn: $settings.spellCheck)
                Toggle("Khôi phục phím khi từ không phải tiếng Việt",
                       isOn: $settings.restoreInvalidWords)
                    .disabled(!settings.spellCheck)
                Toggle("Tự sửa đảo phím khi gõ nhanh (tieegns → tiếng)",
                       isOn: $settings.smartTypoRecovery)
                    .disabled(!settings.spellCheck)
                Toggle("Tự học từ tiếng Anh khi nhấn Esc hoàn tác 2 lần",
                       isOn: $settings.autoLearnEnglishOnEscape)
                Toggle("Sửa dấu từ vừa gõ (viêt| + j → việt)", isOn: $settings.editPreviousWord)
                Toggle("Gạch chân chữ đang gõ (tuỳ chọn kiểu bộ gõ truyền thống)", isOn: $settings.underlineComposition)
            }

            Section("Dấu câu thông minh & Teencode") {
                Toggle("Tự viết hoa chữ cái đầu câu (tránh viết tắt TP., TS.)",
                       isOn: $settings.autoCapitalization)
                Toggle("Nhấn đúp dấu cách chèn dấu chấm / dấu hỏi thông minh",
                       isOn: $settings.doubleSpacePeriod)
                Toggle("Tự kéo sát dấu câu khi lỡ gõ cách thừa (chào , → chào,)",
                       isOn: $settings.smartPunctuationSpacing)
                Toggle("Tự chuẩn hoá teencode khi gõ (ko → không, đc → được)",
                       isOn: $settings.autoNormalizeTeencode)
            }

            Section {
                DisclosureGroup("Tuỳ chọn Telex nâng cao") {
                    Toggle("Gõ nhanh iê / yê / uyê bằng w (viw → viê)", isOn: $settings.quickTelexW)
                    Toggle("w đứng riêng gõ ra ư (tw → tư)", isOn: $settings.standaloneW)
                    Toggle("[ và ] gõ ra ơ và ư", isOn: $settings.bracketVowels)
                    Toggle("Gõ tắt phụ âm đầu (cc, gg, kk, nn, pp, qq, tt)",
                           isOn: $settings.quickStartConsonants)
                    Toggle("Gõ tắt phụ âm cuối (g→ng, h→nh, k→ch)",
                           isOn: $settings.quickEndConsonants)
                }
                DisclosureGroup("Bảng phím Telex & VNI") {
                    KeyGuide(method: .telex)
                    Divider()
                    KeyGuide(method: .vni)
                }
                DisclosureGroup("Gói từ vựng chuyên ngành (tuỳ chọn)") {
                    ForEach(DomainVocabularyPack.allCases, id: \.self) { pack in
                        Toggle(isOn: Binding(
                            get: { settings.enabledVocabularyPacks.contains(pack) },
                            set: { enabled in
                                if enabled {
                                    settings.enabledVocabularyPacks.insert(pack)
                                } else {
                                    settings.enabledVocabularyPacks.remove(pack)
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.title)
                                Text("\(pack.summary) · \(pack.entries.count) cụm · \(pack.protectedEnglishTerms.count) thuật ngữ EN")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Footnote("Chạy 100% ngoại tuyến, tự bảo vệ thuật ngữ tiếng Anh chuyên ngành khỏi dấu Telex và đồng bộ qua .vitekbackup.")
                }
            }

            Section("Ứng dụng luôn gõ tiếng Anh") {
                if settings.excludedBundleIDs.isEmpty {
                    Text("Chưa có ứng dụng nào.").foregroundStyle(.secondary)
                } else {
                    ForEach(settings.excludedBundleIDs, id: \.self) { bundleID in
                        HStack {
                            Text(appDisplayName(for: bundleID))
                            Spacer()
                            Button(role: .destructive) {
                                settings.excludedBundleIDs.removeAll { $0 == bundleID }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                Button("Thêm ứng dụng…", action: pickExcludedApp)
            }

            Section {
                DisclosureGroup("Thói quen & Từ vựng đã học") {
                    LabeledContent("Ứng dụng đã học", value: String(settings.typingScores.count))
                    LabeledContent("Chế độ VI/EN theo ứng dụng", value: "\(settings.perAppModes.count) ứng dụng")
                    LabeledContent("Từ/cụm cá nhân đã học", value: String(settings.personalFrequency.totalCount))
                    Toggle("Đồng bộ từ vựng cá nhân qua iCloud", isOn: $settings.syncPersonalVocabularyICloud)
                    HStack {
                        Button("Xoá thói quen ứng dụng", role: .destructive) { settings.forgetTypingHabits() }
                            .disabled(settings.typingScores.isEmpty)
                        if !settings.perAppModes.isEmpty {
                            Button("Đặt lại VI/EN ứng dụng", role: .destructive) { settings.forgetPerAppModes() }
                        }
                        Spacer()
                        Button("Xoá từ đã học", role: .destructive) { settings.forgetPersonalFrequency() }
                            .disabled(settings.personalFrequency.isEmpty)
                    }
                }
            }
        }
        .settingsForm()
    }

    private func suggestionShortcutNote(for mode: SuggestionAcceptKey) -> String {
        switch mode {
        case .tab:
            "Nhấn Tab nhận ngay gợi ý đang chọn, ⌥Tab hoặc ⌃N/⌃P chuyển qua lại các gợi ý, ⌥1…5 chọn nhanh theo số, Esc ẩn thanh gợi ý (khi ẩn, Tab đi thẳng tới ứng dụng)."
        case .tabOrSpace:
            "Nhấn Tab hoặc Space để nhận nhanh khi đang gõ dở, phép tính = hoặc emoji :. Sau dấu cách dùng Tab để không xung đột dấu cách đôi. ⌥Tab hoặc ⌃N/⌃P đổi gợi ý, Shift+Tab luôn thuộc ứng dụng."
        case .optionSpace:
            "Giữ Tab và Space cho ứng dụng. Nhấn ⌥Space nhận gợi ý đang chọn, ⌥Tab hoặc ⌃N/⌃P chuyển qua lại, ⌥1…5 chọn theo số, Esc ẩn thanh gợi ý."
        }
    }

    private func appDisplayName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: url),
              let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String else {
            return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        }
        return name
    }

    private func pickExcludedApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier,
              !settings.excludedBundleIDs.contains(bundleID) else { return }
        settings.excludedBundleIDs.append(bundleID)
    }
}

/// The modifier keys of an input method, in two columns.
struct KeyGuide: View {
    let method: InputMethod

    private var rows: [(keys: String, result: String)] {
        switch method {
        case .telex:
            [("s", "sắc  á"), ("f", "huyền  à"), ("r", "hỏi  ả"), ("x", "ngã  ã"), ("j", "nặng  ạ"),
             ("aa ee oo", "â ê ô"), ("aw ow uw", "ă ơ ư"), ("w", "ư"), ("dd", "đ"), ("z", "xoá dấu")]
        case .vni:
            [("1", "sắc  á"), ("2", "huyền  à"), ("3", "hỏi  ả"), ("4", "ngã  ã"), ("5", "nặng  ạ"),
             ("6", "â ê ô"), ("7", "ơ ư"), ("8", "ă"), ("9", "đ"), ("0", "xoá dấu")]
        }
    }

    var body: some View {
        let half = (rows.count + 1) / 2
        HStack(alignment: .top, spacing: 32) {
            column(rows.prefix(half))
            column(rows.dropFirst(half))
        }
    }

    private func column(_ rows: ArraySlice<(keys: String, result: String)>) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(Array(rows), id: \.keys) { row in
                GridRow {
                    KeyCap(row.keys)
                    Text(row.result)
                }
            }
        }
    }
}

// MARK: Gõ tắt

struct ShortcutsPage: View {
    @Bindable private var settings = SettingsStore.shared
    @State private var addingShortcut = false

    private var smartSuggestions: [SuggestedShortcut] {
        let existingAbbr = Set(settings.shortcuts.map { $0.abbreviation.trimmingCharacters(in: .whitespaces).lowercased() })
        let existingExp = Set(settings.shortcuts.map { $0.expansion.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        return settings.personalFrequency.suggestedShortcuts(
            excluding: existingAbbr,
            existingExpansions: existingExp,
            minCount: 4,
            limit: 5
        )
    }

    var body: some View {
        let suggestions = smartSuggestions
        Form {
            Section {
                Toggle("Bật gõ tắt", isOn: $settings.shortcutsEnabled)
                Toggle("Gõ tắt cả khi tắt tiếng Việt", isOn: $settings.shortcutsInEnglishMode)
                    .disabled(!settings.shortcutsEnabled)
                Toggle("Đồng bộ cài đặt & gõ tắt qua iCloud", isOn: $settings.iCloudSyncEnabled)
                if settings.iCloudSyncEnabled {
                    Toggle("Đồng bộ từ vựng cá nhân đã học", isOn: $settings.syncPersonalVocabularyICloud)
                    Toggle("Đồng bộ mẫu Clipboard đã ghim", isOn: $settings.syncClipboardPinnedICloud)
                    if let syncErr = CloudSettingsSync.shared.lastSyncError {
                        Text(syncErr)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Đang hoạt động") {
                    Text("\(settings.shortcutTable.count) gõ tắt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Footnote("Gõ chữ tắt rồi bấm dấu cách hoặc dấu câu để mở rộng. Hỗ trợ biến động {{date}}, {{iso_date}}, {{weekday}}, {{time}}, {{datetime}}, {{clipboard}}, {{uuid}}, {{cursor}}. Giữ kiểu chữ hoa theo cách gõ: ko → không, Ko → Không, KO → KHÔNG.")
            }

            Section("Gói gõ tắt có sẵn") {
                ForEach(ShortcutPack.builtinPacks, id: \.id) { pack in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pack.title).font(.body.weight(.medium))
                            Text("\(pack.summary) (\(pack.entries.count) mục)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Cài gói") {
                            settings.importShortcuts(pack.entries)
                        }
                        .glassButton()
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
            }

            if !suggestions.isEmpty {
                Section("Gợi ý tự động từ cụm từ bạn hay gõ") {
                    smartSuggestionStrip(suggestions)
                }
            }

            Section("Danh sách Gõ tắt (\(settings.shortcuts.count))") {
                if settings.shortcuts.isEmpty {
                    Text("Chưa có gõ tắt nào. Chọn “Thêm gõ tắt” bên dưới hoặc nhập từ tệp văn bản.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach($settings.shortcuts) { $shortcut in
                        HStack(spacing: 12) {
                            TextField("vd. ko", text: $shortcut.abbreviation)
                                .font(.system(.body, design: .monospaced))
                                .accessibilityLabel("Chữ tắt")
                                .frame(width: 140)
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                            TextField("vd. không", text: $shortcut.expansion)
                                .accessibilityLabel("Cụm thay thế")
                            Button(role: .destructive) {
                                let id = shortcut.id
                                settings.shortcuts.removeAll { $0.id == id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Xóa gõ tắt \(shortcut.abbreviation)")
                            .help("Xóa dòng này")
                        }
                        .textFieldStyle(.roundedBorder)
                        .padding(.vertical, 2)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        addingShortcut = true
                    } label: {
                        Label("Thêm gõ tắt", systemImage: "plus")
                    }
                    .glassProminentButton()
                    .keyboardShortcut("n", modifiers: .command)

                    Spacer()

                    Button("Nhập từ tệp…", action: importFile)
                        .glassButton()

                    Button("Xuất ra tệp…", action: exportFile)
                        .glassButton()
                        .disabled(!settings.shortcutEntries.contains { !$0.abbreviation.isEmpty && !$0.expansion.isEmpty })
                }
                .padding(.top, 4)
            }
        }
        .settingsForm()
        .sheet(isPresented: $addingShortcut) {
            NewShortcutForm { entry in
                settings.importShortcuts([entry])
            }
        }
    }

    @ViewBuilder
    private func smartSuggestionStrip(_ suggestions: [SuggestedShortcut]) -> some View {
        let row = ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.abbreviation) { item in
                    Button {
                        settings.importShortcuts([ShortcutEntry(abbreviation: item.abbreviation, expansion: item.phrase)])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(Color.accentColor)
                            Text(item.abbreviation)
                                .font(.system(.caption, design: .monospaced).weight(.bold))
                            Image(systemName: "arrow.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(item.phrase)
                                .font(.caption)
                            Text("(\(item.count)×)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassFilterChip(isSelected: false)
                    }
                    .buttonStyle(.plain)
                    .help("Thêm gõ tắt \(item.abbreviation) → \(item.phrase)")
                }
            }
            .padding(.vertical, 2)
        }
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 6) { row }
        } else {
            row
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .commaSeparatedText]
        panel.message = "Hỗ trợ định dạng viTek (Tab/dấu cách), dấu hai chấm (chữ:thay bằng) và CSV."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let alert = NSAlert()
        do {
            let parsed = ShortcutFile.parse(try String(contentsOf: url, encoding: .utf8))
            let result = settings.importShortcuts(parsed.entries)
            alert.messageText = "Đã nhập \(result.added) gõ tắt mới, cập nhật \(result.replaced) gõ tắt."
            if !parsed.rejectedLines.isEmpty {
                let lines = parsed.rejectedLines.prefix(10).map(String.init).joined(separator: ", ")
                alert.informativeText = "Bỏ qua \(parsed.rejectedLines.count) dòng không đúng định dạng: \(lines)"
                    + (parsed.rejectedLines.count > 10 ? "…" : "")
            }
        } catch {
            alert.alertStyle = .warning
            alert.messageText = "Không đọc được tệp."
            alert.informativeText = "Tệp phải là văn bản UTF-8. \(error.localizedDescription)"
        }
        alert.runModal()
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "viTek gõ tắt.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ShortcutFile.format(settings.shortcutEntries).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Keep an unfinished new shortcut local until both fields are ready.
private struct NewShortcutForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var abbreviation: String
    @State private var expansion: String
    let save: (ShortcutEntry) -> Void

    init(initialAbbreviation: String = "", initialExpansion: String = "", save: @escaping (ShortcutEntry) -> Void) {
        _abbreviation = State(initialValue: initialAbbreviation)
        _expansion = State(initialValue: initialExpansion)
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Thêm gõ tắt").font(.title2.bold())
            Form {
                TextField("Chữ tắt", text: $abbreviation, prompt: Text("vd. ko"))
                TextField("Thay bằng", text: $expansion, prompt: Text("vd. không"))
            }
            Text("Nhập chữ tắt đã có để cập nhật cụm thay thế.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Hủy") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Lưu") {
                    save(ShortcutEntry(abbreviation: abbreviation, expansion: expansion))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(abbreviation.isEmpty || abbreviation.contains(where: \.isWhitespace) || expansion.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

// MARK: Từ điển

struct DictionaryPage: View {
    @Bindable private var settings = SettingsStore.shared

    @State private var query = ""
    @State private var newWord = ""

    private var matches: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? EnglishWords.all : EnglishWords.all.filter { $0.localizedCaseInsensitiveContains(term) }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Giữ nguyên từ tiếng Anh thông dụng", isOn: $settings.keepEnglishWords)
            } footer: {
                Footnote(settings.keepEnglishWords
                    ? "Gõ test để giữ nguyên từ tiếng Anh, hoặc tets để viết tét. Tự động bỏ qua dấu cho camelCase, snake_case, URL và email."
                    : "Đã tắt giữ từ tiếng Anh. Bạn vẫn có thể tra danh sách bên dưới.")
            }
            Section("Từ ngoại lệ cá nhân") {
                HStack {
                    TextField("Thêm từ không đặt dấu (vd: viTek, NextJS)", text: $newWord)
                        .textFieldStyle(.roundedBorder)
                    Button("Thêm") {
                        let word = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !word.isEmpty, !word.contains(" "),
                              !settings.customEnglishWords.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame })
                        else { return }
                        settings.customEnglishWords.append(word)
                        newWord = ""
                    }
                    .disabled(newWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newWord.contains(" "))
                }
                if !settings.customEnglishWords.isEmpty {
                    ForEach(settings.customEnglishWords, id: \.self) { word in
                        HStack {
                            Text(word).font(.system(.body, design: .monospaced))
                            Spacer()
                            Button(role: .destructive) {
                                settings.customEnglishWords.removeAll { $0 == word }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            Section("Tra từ tiếng Anh") {
                TextField("Tìm trong \(EnglishWords.all.count) từ", text: $query)
                    .textFieldStyle(.roundedBorder)
                let words = matches
                if words.isEmpty {
                    Text("Không tìm thấy từ phù hợp.").foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(words, id: \.self) { Text($0).font(.system(.callout, design: .monospaced)) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .settingsForm()
    }
}

// MARK: Clipboard

private struct ClipboardEditDraft: Identifiable {
    let originalText: String
    var text: String
    var alias: String
    var isPinned: Bool
    var id: String { originalText }
}

private struct ClipboardShortcutDraft: Identifiable {
    var abbreviation: String = ""
    let expansion: String
    var id: String { abbreviation + ":" + expansion }
}

struct ClipboardPage: View {
    @Bindable private var settings = SettingsStore.shared
    @State private var newPinned = ""
    @State private var newAlias = ""
    @State private var query = ""
    @State private var filter: ClipboardFilter = .all
    @State private var editingDraft: ClipboardEditDraft?
    @State private var shortcutDraft: ClipboardShortcutDraft?
    @State private var aiStatusMessage: String?

    private var filteredItems: [ClipboardItem] {
        settings.clipboardHistory.filter(filter, query: query)
    }

    var body: some View {
        let now = Int(Date().timeIntervalSince1970)
        let items = filteredItems
        let pinned = settings.clipboardHistory.pinnedItems

        Form {
            Section {
                Toggle("Lưu lịch sử Clipboard", isOn: $settings.clipboardHistoryEnabled)
                Toggle("Hiện thông báo “Đã chép” trên Notch / Dynamic Island",
                       isOn: $settings.clipboardCopyToast)
                    .disabled(!settings.clipboardHistoryEnabled)
                Toggle("Giữ chuột sát Notch / Dynamic Island để mở nhanh Clipboard",
                       isOn: $settings.notchHoverClipboard)
                    .disabled(!settings.clipboardHistoryEnabled)
                Toggle("Đồng bộ mẫu ghim qua iCloud", isOn: $settings.syncClipboardPinnedICloud)
                    .disabled(!settings.iCloudSyncEnabled)
                Toggle("Đồng bộ mục gần đây qua iCloud", isOn: $settings.syncClipboardRecentICloud)
                    .disabled(!settings.iCloudSyncEnabled)
                LabeledContent("Phím tắt dán nhanh tại con trỏ") {
                    KeyCap(settings.clipboardHotkey.spacedKeyCap(for: "V"))
                }
            } footer: {
                let hotkeyText = settings.clipboardHotkey == .disabled
                    ? "Đang tắt phím tắt — bật lại trong mục Bộ gõ → Phím tắt nhanh."
                    : "Nhấn \(settings.clipboardHotkey.label(for: "V")) khi đang gõ để tìm và dán nhanh ngay tại con trỏ."
                Footnote("Dữ liệu đánh dấu ẩn từ trình quản lý mật khẩu và các định dạng khoá/token phổ biến (JWT, Bearer, API key, Private Key) được tự động bỏ qua. \(hotkeyText)")
            }

            Section("Thêm mẫu ghim cố định") {
                TextField("Tên gợi nhớ", text: $newAlias, prompt: Text("Tuỳ chọn (vd: STK Vietcombank, Chữ ký, Địa chỉ)"))
                TextField("Nội dung mẫu", text: $newPinned, prompt: Text("Nhập văn bản cần ghim cố định…"))
                HStack {
                    if let aiStatusMessage {
                        Text(aiStatusMessage)
                            .font(.callout)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        let text = newPinned.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        settings.addPinnedClipboard(text, alias: newAlias)
                        newPinned = ""
                        newAlias = ""
                    } label: {
                        Label("Ghim mẫu", systemImage: "pin.fill")
                    }
                    .glassProminentButton()
                    .disabled(newPinned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("Danh sách Clipboard (\(items.count))") {
                TextField("Tìm kiếm", text: $query, prompt: Text("Tìm theo nội dung hoặc tên gợi nhớ (hỗ trợ không dấu)…"))

                clipboardFilterBar

                if items.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(settings.clipboardHistory.isEmpty
                             ? "Chưa có mục Clipboard nào."
                             : "Không tìm thấy mục phù hợp với bộ lọc hiện tại.")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        if settings.clipboardHistory.isEmpty {
                            Text("Sao chép văn bản bất kỳ hoặc thêm mẫu ghim cố định ở mục phía trên.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(items, id: \.text) { item in
                        clipboardRow(item: item, pinned: pinned, now: now)
                    }
                }

                if !settings.clipboardHistory.isEmpty {
                    HStack(spacing: 10) {
                        Text("\(pinned.count) đã ghim · \(settings.clipboardHistory.unpinnedItems.count) gần đây")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Xoá mục chưa ghim") {
                            settings.clearUnpinnedClipboard()
                        }
                        .glassButton()
                        .controlSize(.small)
                        .disabled(settings.clipboardHistory.unpinnedItems.isEmpty)

                        Button("Xoá tất cả", role: .destructive) {
                            settings.clearAllClipboard()
                        }
                        .controlSize(.small)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .settingsForm()
        .sheet(item: $editingDraft) { draft in
            EditClipboardItemSheet(draft: draft) { updated in
                settings.updateClipboardItem(
                    oldText: updated.originalText,
                    newText: updated.text,
                    alias: updated.alias,
                    isPinned: updated.isPinned
                )
            }
        }
        .sheet(item: $shortcutDraft) { draft in
            NewShortcutForm(initialAbbreviation: draft.abbreviation, initialExpansion: draft.expansion) { entry in
                settings.importShortcuts([entry])
            }
        }
    }

    @ViewBuilder
    private var clipboardFilterBar: some View {
        Picker("Bộ lọc", selection: $filter) {
            ForEach(ClipboardFilter.allCases, id: \.self) { chip in
                Text(chip.title).tag(chip)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func clipboardRow(item: ClipboardItem, pinned: [ClipboardItem], now: Int) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                    }
                    if !item.alias.isEmpty {
                        Text(item.alias)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                    }
                    let rel = item.relativeTimeText(now: now)
                    if !rel.isEmpty {
                        Text(rel)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Text(item.preview)
                    .font(item.kind.usesMonospacedFont
                          ? .system(.callout, design: .monospaced)
                          : .callout)
                    .foregroundStyle(item.alias.isEmpty ? .primary : .secondary)
                    .lineLimit(2)
                    .padding(.vertical, 0.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if filter == .all && query.trimmingCharacters(in: .whitespaces).isEmpty,
                   item.isPinned,
                   let pinnedIdx = pinned.firstIndex(where: { $0.text == item.text }) {
                    Button {
                        settings.movePinnedClipboard(from: pinnedIdx, to: pinnedIdx - 1)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .disabled(pinnedIdx == 0)
                    .help("Đưa lên trên")

                    Button {
                        settings.movePinnedClipboard(from: pinnedIdx, to: pinnedIdx + 1)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .disabled(pinnedIdx + 1 >= pinned.count)
                    .help("Đưa xuống dưới")
                }

                Button("Chép") {
                    ClipboardMonitor.copyToPasteboard(item.text)
                }
                .glassButton()
                .controlSize(.small)

                Menu {
                    Button {
                        editingDraft = ClipboardEditDraft(
                            originalText: item.text,
                            text: item.text,
                            alias: item.alias,
                            isPinned: item.isPinned
                        )
                    } label: {
                        Label("Sửa nội dung / tên gợi nhớ…", systemImage: "square.and.pencil")
                    }
                    Button {
                        shortcutDraft = ClipboardShortcutDraft(expansion: item.text)
                    } label: {
                        Label("Tạo Gõ tắt từ mục này…", systemImage: "bolt.horizontal.fill")
                    }
                    if #available(macOS 26, *), WritingSuggestion.readiness().canGenerate {
                        Divider()
                        Button {
                            analyzeClipboardWithAI(item)
                        } label: {
                            Label("Đặt tên & Gợi ý gõ tắt (AI)…", systemImage: "sparkles")
                        }
                        Button {
                            restoreClipboardAccentsWithAI(item)
                        } label: {
                            Label("Khôi phục dấu tiếng Việt (AI)", systemImage: "textformat")
                        }
                    }
                    Divider()
                    Button("Sửa lỗi font → Unicode") {
                        ClipboardMonitor.copyToPasteboard(TextConverter.convert(item.text, mode: .autoToUnicode))
                    }
                    Button("Bỏ dấu tiếng Việt") {
                        ClipboardMonitor.copyToPasteboard(TextConverter.convert(item.text, mode: .stripAccents))
                    }
                    Button("CHỮ HOA") {
                        ClipboardMonitor.copyToPasteboard(TextConverter.convert(item.text, mode: .uppercase))
                    }
                    Button("Viết Hoa Đầu Từ") {
                        ClipboardMonitor.copyToPasteboard(TextConverter.convert(item.text, mode: .titleCase))
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Chỉnh sửa, chuyển mã hoặc tạo gõ tắt")

                Button {
                    settings.togglePinClipboard(item.text)
                } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .foregroundStyle(item.isPinned ? Color.accentColor : .secondary)
                }
                .buttonStyle(.borderless)
                .help(item.isPinned ? "Bỏ ghim" : "Ghim lên đầu")

                Button(role: .destructive) {
                    settings.removeClipboard(item.text)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 5)
    }

    @available(macOS 26, *)
    private func analyzeClipboardWithAI(_ item: ClipboardItem) {
        aiStatusMessage = "Đang phân tích mẫu bằng Apple Intelligence…"
        Task { @MainActor in
            do {
                let insight = try await WritingSuggestion.analyzeClipboardSnippet(item.text)
                settings.updateClipboardItem(
                    oldText: item.text,
                    newText: insight.extractedValue,
                    alias: insight.alias,
                    isPinned: true
                )
                aiStatusMessage = "Đã đặt tên “\(insight.alias)” (gợi ý gõ tắt: \(insight.abbreviation))."
                shortcutDraft = ClipboardShortcutDraft(abbreviation: insight.abbreviation, expansion: insight.extractedValue)
            } catch {
                aiStatusMessage = error.localizedDescription
            }
        }
    }

    @available(macOS 26, *)
    private func restoreClipboardAccentsWithAI(_ item: ClipboardItem) {
        aiStatusMessage = "Đang khôi phục dấu tiếng Việt trên thiết bị…"
        Task { @MainActor in
            do {
                let output = try await WritingSuggestion.runTask(mode: .restoreDiacritics, input: item.text)
                ClipboardMonitor.copyToPasteboard(output.text)
                settings.recordClipboard(output.text)
                aiStatusMessage = "Đã khôi phục dấu và chép vào Bộ nhớ tạm."
            } catch {
                aiStatusMessage = error.localizedDescription
            }
        }
    }
}

private struct EditClipboardItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: ClipboardEditDraft
    let onSave: (ClipboardEditDraft) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sửa mục Clipboard").font(.title2.bold())
            TextField("Tên gợi nhớ (tuỳ chọn, vd: STK Vietcombank)", text: $draft.alias)
                .textFieldStyle(.roundedBorder)
            TextEditor(text: $draft.text)
                .font(.system(.body))
                .frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
            Toggle("Ghim lên đầu danh sách", isOn: $draft.isPinned)
            HStack {
                Spacer()
                Button("Huỷ") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Lưu") {
                    onSave(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

// MARK: Giới thiệu

struct AboutPage: View {
    @AppStorage("diagnostics") private var diagnosticsEnabled = false
    @State private var connectionStatus: String?
    @State private var checkingConnection = false
    @State private var updateStatus: UpdateChecker.Status?
    @State private var checkingUpdate = false
    @State private var installingUpdate = false
    @State private var installProgress: String?
    @State private var installError: String?
    @State private var backupStatus: String?
    @State private var backupIsError = false
    @State private var e2eePassphrase = ""
    @State private var e2eeWebDAVURL = ""
    @State private var e2eeWebDAVUser = ""
    @State private var e2eeWebDAVPassword = ""
    @State private var e2eeSyncing = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    MacAppIcon(size: 62)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("viTek").font(.title3.weight(.semibold))
                            Text("MIT Open Source")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        Text("Bộ gõ tiếng Việt 100% Swift Native cho macOS, iOS & iPadOS")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    BrandMascotView(size: 64)
                }
                .padding(.vertical, 4)
            }
            Section {
                LabeledContent("Phiên bản") { Text(version).monospacedDigit().textSelection(.enabled) }
                LabeledContent("ANE Ngữ cảnh") {
                    Text(NeuralContextScorer.shared.statusSummary)
                        .foregroundStyle(.secondary)
                }
                if #available(macOS 26, *) {
                    LabeledContent("Apple Intelligence") {
                        Text(WritingSuggestion.readiness().message)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button(checkingUpdate ? "Đang kiểm tra…" : "Kiểm tra bản cập nhật…") {
                        checkUpdate()
                    }
                    .disabled(checkingUpdate || installingUpdate)
                    Spacer()
                    switch updateStatus {
                    case .upToDate:
                        Label("Đang dùng bản mới nhất", systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.green)
                    case .updateAvailable(let latest, let pageURL, let dmgURL, let sha256URL):
                        HStack(spacing: 8) {
                            if let dmgURL {
                                Button(installingUpdate ? (installProgress ?? "Đang cập nhật…") : "Cập nhật bản \(latest)") {
                                    installUpdate(dmgURL: dmgURL, sha256URL: sha256URL)
                                }
                                .disabled(installingUpdate)
                            }
                            Button("Mở trang tải…") {
                                NSWorkspace.shared.open(pageURL)
                            }
                            .disabled(installingUpdate)
                        }
                    case .failed(let message):
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    case nil:
                        EmptyView()
                    }
                }
                if let installError {
                    Text(installError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                LabeledContent("Nguồn nhập") { Text("Vietnamese → viTek") }
                LabeledContent("Đổi nguồn nhập") { Text("🌐 hoặc ⌃ Space") }
            }
            Section("Sao lưu & Đồng bộ đa nền tảng (.vitekbackup)") {
                HStack(spacing: 10) {
                    Button("Xuất tệp .vitekbackup…") { exportBackup() }
                        .glassButton()
                    Button("Nhập & Gộp .vitekbackup…") { importBackup() }
                        .glassButton()
                }
                DisclosureGroup("Đồng bộ mã hoá đầu cuối E2EE (Thư mục / WebDAV)") {
                    VStack(alignment: .leading, spacing: 10) {
                        SecureField("Mật khẩu mã hoá E2EE", text: $e2eePassphrase)
                            .textFieldStyle(.roundedBorder)
                        HStack(spacing: 10) {
                            Button("Đồng bộ thư mục (.viteksync)…") { syncE2EEFolder() }
                                .glassButton()
                                .disabled(e2eeSyncing || e2eePassphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Divider()
                        TextField("URL WebDAV (https://.../viTek-sync.viteksync)", text: $e2eeWebDAVURL)
                            .textFieldStyle(.roundedBorder)
                        HStack(spacing: 8) {
                            TextField("Tài khoản WebDAV (tuỳ chọn)", text: $e2eeWebDAVUser)
                                .textFieldStyle(.roundedBorder)
                            SecureField("Mật khẩu WebDAV", text: $e2eeWebDAVPassword)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button(e2eeSyncing ? "Đang đồng bộ WebDAV…" : "Đồng bộ WebDAV ngay") { syncE2EEWebDAV() }
                            .glassButton()
                            .disabled(e2eeSyncing ||
                                      e2eePassphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                      e2eeWebDAVURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Footnote("Mã hoá bằng PBKDF2-HMAC-SHA256 (210.000 vòng) + ChaCha20-Poly1305 AEAD ngay trên máy trước khi ghi ra thư mục hoặc gửi lên WebDAV.")
                    }
                    .padding(.top, 6)
                }
                if let backupStatus {
                    Text(backupStatus)
                        .font(.callout)
                        .foregroundStyle(backupIsError ? Color.red : Color.secondary)
                }
                Footnote("Định dạng JSON v1 dùng chung giữa macOS, iOS, Linux, Windows & Android. Tự động loại trừ mật khẩu, khoá API và mã OTP khỏi bản sao lưu.")
            }
            Section("Kết nối & Chẩn đoán") {
                HStack {
                    Button(checkingConnection ? "Đang kiểm tra…" : "Kiểm tra kết nối bộ gõ") {
                        checkConnection()
                    }
                    .disabled(checkingConnection)
                    if let connectionStatus {
                        Spacer()
                        Text(connectionStatus)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Ghi nhật ký chẩn đoán (không ghi chữ đang gõ)", isOn: $diagnosticsEnabled)
                Button("Mở thư mục nhật ký") {
                    let dir = FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Library/Logs/viTek")
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(dir)
                }
            }
            Section("Mã nguồn mở & Giấy phép") {
                HStack(spacing: 12) {
                    if let repoURL = URL(string: "https://github.com/luongbinhf/viTek") {
                        Link(destination: repoURL) {
                            Label("GitHub Repository", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                    if let issuesURL = URL(string: "https://github.com/luongbinhf/viTek/issues") {
                        Link(destination: issuesURL) {
                            Label("Báo lỗi & Đóng góp", systemImage: "ladybug")
                        }
                    }
                    if let licenseURL = URL(string: "https://github.com/luongbinhf/viTek/blob/main/LICENSE") {
                        Link(destination: licenseURL) {
                            Label("Giấy phép MIT", systemImage: "doc.text")
                        }
                    }
                }
                Text("Copyright © 2026 Binh Luong (viTek Contributors). Phát hành mã nguồn mở theo giấy phép MIT.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .settingsForm()
    }

    private func checkConnection() {
        checkingConnection = true
        connectionStatus = nil
        let bundleVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? version
        let bundleURL = Bundle.main.bundleURL
        Task { @MainActor in
            defer { checkingConnection = false }
            let ok = (try? await InputMethodConnection.check(version: bundleVersion, bundleURL: bundleURL, timeout: .seconds(3))) ?? false
            connectionStatus = ok ? "Đang hoạt động · \(bundleVersion)" : "Chưa phản hồi (hãy chọn lại viTek)"
        }
    }

    private func checkUpdate() {
        checkingUpdate = true
        updateStatus = nil
        installError = nil
        let current = version
        Task { @MainActor in
            defer { checkingUpdate = false }
            updateStatus = await UpdateChecker.check(currentVersion: current)
        }
    }

    private func installUpdate(dmgURL: URL, sha256URL: URL?) {
        installingUpdate = true
        installError = nil
        installProgress = "Đang tải bản cập nhật…"
        Task { @MainActor in
            defer {
                installingUpdate = false
                installProgress = nil
            }
            do {
                try await UpdateChecker.downloadAndLaunchInstaller(dmgURL: dmgURL, sha256URL: sha256URL) { message in
                    installProgress = message
                }
            } catch {
                installError = error.localizedDescription
            }
        }
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.title = "Xuất bản sao lưu viTek"
        panel.nameFieldStringValue = "viTek-backup.vitekbackup"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let json = SettingsStore.shared.exportBackupBundle().encode()
            try json.write(to: url, atomically: true, encoding: .utf8)
            backupIsError = false
            backupStatus = "Đã xuất \(url.lastPathComponent) (đã tự động lọc mật khẩu & OTP)."
        } catch {
            backupIsError = true
            backupStatus = "Không thể xuất tệp: \(error.localizedDescription)"
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.title = "Chọn tệp .vitekbackup để nhập & gộp"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .plainText, .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let raw = try String(contentsOf: url, encoding: .utf8)
            let bundle = try VitekBackupBundle.decode(raw)
            let summary = SettingsStore.shared.importBackupBundle(bundle)
            backupIsError = false
            backupStatus = "Đã gộp: \(summary.shortcuts) gõ tắt, \(summary.customWords) từ ngoại lệ, \(summary.pinned) mục ghim."
        } catch {
            backupIsError = true
            backupStatus = "Tệp sao lưu không hợp lệ hoặc phiên bản không được hỗ trợ."
        }
    }

    private func syncE2EEFolder() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục đồng bộ E2EE (iCloud Drive / Syncthing / Nextcloud)"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        let fileURL = dir.appendingPathComponent(E2EESyncManager.defaultSyncFilename)
        let local = SettingsStore.shared.exportBackupBundle()
        let pass = e2eePassphrase
        e2eeSyncing = true
        backupStatus = "Đang mã hoá & đồng bộ thư mục…"
        backupIsError = false
        Task { @MainActor in
            defer { e2eeSyncing = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try E2EESyncManager.syncFolder(fileURL: fileURL, passphrase: pass, local: local)
                }.value
                let summary = SettingsStore.shared.importBackupBundle(result.merged)
                backupIsError = false
                backupStatus = result.createdNew
                    ? "Đã tạo bản đồng bộ mã hoá \(fileURL.lastPathComponent)."
                    : "Đã đồng bộ E2EE: \(summary.shortcuts) gõ tắt, \(summary.customWords) từ ngoại lệ, \(summary.pinned) mục ghim."
            } catch {
                backupIsError = true
                backupStatus = "Đồng bộ E2EE thất bại (kiểm tra mật khẩu hoặc tệp)."
            }
        }
    }

    private func syncE2EEWebDAV() {
        let urlStr = e2eeWebDAVURL
        let user = e2eeWebDAVUser
        let webdavPass = e2eeWebDAVPassword
        let e2eePass = e2eePassphrase
        let local = SettingsStore.shared.exportBackupBundle()
        e2eeSyncing = true
        backupStatus = "Đang đồng bộ WebDAV mã hoá E2EE…"
        backupIsError = false
        Task { @MainActor in
            defer { e2eeSyncing = false }
            do {
                let merged = try await E2EESyncManager.syncWebDAV(
                    urlString: urlStr,
                    username: user,
                    password: webdavPass,
                    passphrase: e2eePass,
                    local: local
                )
                let summary = SettingsStore.shared.importBackupBundle(merged)
                backupIsError = false
                backupStatus = "Đã đồng bộ WebDAV E2EE: \(summary.shortcuts) gõ tắt, \(summary.customWords) từ ngoại lệ, \(summary.pinned) mục ghim."
            } catch {
                backupIsError = true
                backupStatus = error.localizedDescription
            }
        }
    }
}
