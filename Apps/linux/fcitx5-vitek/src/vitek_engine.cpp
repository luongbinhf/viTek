#include "vitek_engine.hpp"

#include <fcitx-utils/keysym.h>
#if __has_include(<fcitx-utils/standardpaths.h>)
#include <fcitx-utils/standardpaths.h>
#else
#include <fcitx-utils/standardpath.h>
#endif
#include <fcitx/candidatelist.h>
#include <fcitx/event.h>
#include <fcitx/inputcontext.h>
#include <fcitx/inputcontextmanager.h>
#include <fcitx/inputpanel.h>
#include <fcitx/text.h>
#include <fcitx/userinterfacemanager.h>

#include <filesystem>
#include <fstream>
#include <memory>
#include <sstream>

namespace fcitx {

namespace {

constexpr const char *kConfigFile = "conf/vitek.conf";

std::string readTextFile(const std::filesystem::path &path) {
    if (path.empty()) {
        return {};
    }
    std::ifstream ifs(path);
    if (!ifs.is_open()) {
        return {};
    }
    std::ostringstream oss;
    oss << ifs.rdbuf();
    return oss.str();
}

class VitekCandidateWord final : public CandidateWord {
public:
    VitekCandidateWord(VitekEngine *engine, std::size_t index, std::string display)
        : CandidateWord(Text(std::move(display))),
          engine_(engine),
          index_(index) {}

    void select(InputContext *ic) const override {
        engine_->selectCandidate(ic, index_);
    }

private:
    VitekEngine *engine_;
    std::size_t index_;
};

} // namespace

VitekEngine::VitekEngine(Instance *instance)
    : instance_(instance),
      factory_([this](InputContext &) {
          auto *state = new VitekContextState(buildAdapterConfig());
          state->adapter.set_shortcuts(shortcuts_);
          state->adapter.set_custom_english_words(custom_english_words_);
          return state;
      }) {
    instance_->inputContextManager().registerProperty("vitekState", &factory_);
    reloadConfig();
}

vitek::fcitx5_host::AdapterConfig VitekEngine::buildAdapterConfig() const {
    auto cfg = vitek::fcitx5_host::AdapterConfig::with_defaults();
    cfg.input_method = (config_.inputMethod.value() == VitekInputMethodOption::Vni)
        ? VITEK_INPUT_VNI
        : VITEK_INPUT_TELEX;
    cfg.tone_style = (config_.toneStyle.value() == VitekToneStyleOption::Traditional)
        ? VITEK_TONE_TRADITIONAL
        : VITEK_TONE_MODERN;
    cfg.automatically_detects_method = config_.autoDetectMethod.value();
    cfg.spell_check = config_.spellCheck.value();
    cfg.restore_invalid_words = config_.restoreInvalidWords.value();
    cfg.quick_telex_w = config_.quickTelexW.value();
    cfg.smart_typo_recovery = config_.smartTypoRecovery.value();
    cfg.keep_english_words = config_.keepEnglishWords.value();
    cfg.auto_normalize_teencode = config_.autoNormalizeTeencode.value();
    cfg.shortcuts_in_english_mode = config_.shortcutsInEnglishMode.value();
    cfg.show_suggestions = config_.showSuggestions.value();
    switch (config_.suggestionAcceptMode.value()) {
    case VitekSuggestionAcceptOption::Tab:
        cfg.suggestion_accept_mode = vitek::fcitx5_host::SuggestionAcceptMode::Tab;
        break;
    case VitekSuggestionAcceptOption::TabOrSpace:
        cfg.suggestion_accept_mode = vitek::fcitx5_host::SuggestionAcceptMode::TabOrSpace;
        break;
    case VitekSuggestionAcceptOption::AltSpace:
        cfg.suggestion_accept_mode = vitek::fcitx5_host::SuggestionAcceptMode::AltSpace;
        break;
    }
    cfg.edit_previous_word = config_.editPreviousWord.value();
    cfg.smart_punctuation = config_.smartPunctuation.value();
    cfg.double_space_period = config_.doubleSpacePeriod.value();
    cfg.remember_app_mode = config_.rememberAppMode.value();
    cfg.vocabulary_packs_csv = config_.vocabularyPacks.value();
    return cfg;
}

void VitekEngine::loadUserFiles() {
#if __has_include(<fcitx-utils/standardpaths.h>)
    const auto &sp = StandardPaths::global();
    const auto shortcut_path = sp.locate(StandardPathsType::PkgConfig, "vitek/shortcuts.txt");
    shortcuts_ = vitek::fcitx5_host::parse_shortcut_file(readTextFile(shortcut_path));

    const auto words_path = sp.locate(StandardPathsType::PkgConfig, "vitek/english_words.txt");
    custom_english_words_ = vitek::fcitx5_host::parse_word_list_file(readTextFile(words_path));
#else
    const auto &sp = StandardPath::global();
    const auto shortcut_path = sp.locate(StandardPath::Type::PkgConfig, "vitek/shortcuts.txt");
    shortcuts_ = vitek::fcitx5_host::parse_shortcut_file(readTextFile(shortcut_path));

    const auto words_path = sp.locate(StandardPath::Type::PkgConfig, "vitek/english_words.txt");
    custom_english_words_ = vitek::fcitx5_host::parse_word_list_file(readTextFile(words_path));
#endif
}

void VitekEngine::reloadConfig() {
    readAsIni(config_, kConfigFile);
    loadUserFiles();
    const auto cfg = buildAdapterConfig();
    instance_->inputContextManager().foreach([this, &cfg](InputContext *ic) {
        auto *state = ic->propertyFor(&factory_);
        state->adapter.set_config(cfg);
        state->adapter.set_shortcuts(shortcuts_);
        state->adapter.set_custom_english_words(custom_english_words_);
        return true;
    });
}

void VitekEngine::setConfig(const RawConfig &config) {
    config_.load(config, true);
    safeSaveAsIni(config_, kConfigFile);
    loadUserFiles();
    const auto cfg = buildAdapterConfig();
    instance_->inputContextManager().foreach([this, &cfg](InputContext *ic) {
        auto *state = ic->propertyFor(&factory_);
        state->adapter.set_config(cfg);
        state->adapter.set_shortcuts(shortcuts_);
        state->adapter.set_custom_english_words(custom_english_words_);
        return true;
    });
}

vitek::fcitx5_host::FocusContext VitekEngine::makeFocusContext(InputContext *ic) const {
    vitek::fcitx5_host::FocusContext focus;
    focus.program = ic->program();
    const auto caps = ic->capabilityFlags();
    focus.is_password = caps.test(CapabilityFlag::Password);
    focus.is_terminal = caps.test(CapabilityFlag::Terminal);
    focus.supports_surrounding = caps.test(CapabilityFlag::SurroundingText);
    return focus;
}

vitek::fcitx5_host::SurroundingSnapshot VitekEngine::makeSurrounding(InputContext *ic) const {
    vitek::fcitx5_host::SurroundingSnapshot snap;
    if (!ic->capabilityFlags().test(CapabilityFlag::SurroundingText)) {
        return snap;
    }
    const auto &st = ic->surroundingText();
    if (!st.isValid()) {
        return snap;
    }
    snap.valid = true;
    snap.text_utf8 = st.text();
    snap.cursor_cp = st.cursor();
    snap.anchor_cp = st.anchor();
    return snap;
}

vitek::fcitx5_host::KeyInput VitekEngine::mapKeyEvent(const KeyEvent &keyEvent) const {
    using vitek::fcitx5_host::SpecialKey;
    vitek::fcitx5_host::KeyInput in;
    const Key k = keyEvent.key();
    const auto states = k.states();
    in.shift = states.test(KeyState::Shift);
    in.ctrl = states.test(KeyState::Ctrl);
    in.alt = states.test(KeyState::Alt);
    in.super_key = states.test(KeyState::Super);

    const KeySym sym = k.sym();
    if (sym == FcitxKey_BackSpace) {
        in.special = SpecialKey::Backspace;
        return in;
    }
    if (sym == FcitxKey_Tab || sym == FcitxKey_ISO_Left_Tab) {
        in.special = SpecialKey::Tab;
        if (sym == FcitxKey_ISO_Left_Tab) {
            in.shift = true;
        }
        return in;
    }
    if (sym == FcitxKey_Return || sym == FcitxKey_KP_Enter) {
        in.special = SpecialKey::Return;
        return in;
    }
    if (sym == FcitxKey_Escape) {
        in.special = SpecialKey::Escape;
        return in;
    }
    if (sym == FcitxKey_space || sym == FcitxKey_KP_Space) {
        in.special = SpecialKey::Space;
        in.unicode_scalar = ' ';
        return in;
    }
    if (sym == FcitxKey_Left || sym == FcitxKey_Right || sym == FcitxKey_Up ||
        sym == FcitxKey_Down || sym == FcitxKey_Home || sym == FcitxKey_End ||
        sym == FcitxKey_Page_Up || sym == FcitxKey_Page_Down || sym == FcitxKey_Delete) {
        in.special = SpecialKey::Navigation;
        return in;
    }
    if (sym >= FcitxKey_0 && sym <= FcitxKey_9) {
        in.special = SpecialKey::Digit;
        in.digit_value = static_cast<int>(sym - FcitxKey_0);
        in.unicode_scalar = static_cast<std::uint32_t>('0' + in.digit_value);
        return in;
    }
    const std::uint32_t unicode = Key::keySymToUnicode(sym);
    if (unicode >= 0x20u && unicode != 0x7Fu) {
        in.unicode_scalar = unicode;
    }
    return in;
}

void VitekEngine::applyResponse(
    InputContext *ic,
    const vitek::fcitx5_host::AdapterResponse &resp,
    KeyEvent *event
) {
    if (resp.delete_surrounding_chars > 0 &&
        ic->capabilityFlags().test(CapabilityFlag::SurroundingText)) {
        ic->deleteSurroundingText(
            -static_cast<int>(resp.delete_surrounding_chars),
            resp.delete_surrounding_chars
        );
    }

    if (!resp.commit_text.empty()) {
        ic->commitString(resp.commit_text);
    }

    for (std::uint32_t i = 0; i < resp.move_caret_left_chars; ++i) {
        ic->forwardKey(Key(FcitxKey_Left));
    }

    bool ui_dirty = false;
    if (resp.set_preedit.has_value()) {
        Text preedit(*resp.set_preedit);
        if (!resp.set_preedit->empty()) {
            preedit.setCursor(static_cast<int>(resp.set_preedit->size()));
        }
        auto &panel = ic->inputPanel();
        if (ic->capabilityFlags().test(CapabilityFlag::Preedit)) {
            panel.setClientPreedit(preedit);
            panel.setPreedit(Text());
        } else {
            panel.setClientPreedit(Text());
            panel.setPreedit(preedit);
        }
        ic->updatePreedit();
        ui_dirty = true;
    }

    if (resp.update_candidates) {
        auto &panel = ic->inputPanel();
        if (resp.candidates.empty()) {
            panel.setCandidateList(nullptr);
        } else {
            auto list = std::make_unique<CommonCandidateList>();
            list->setLayoutHint(CandidateLayoutHint::Horizontal);
            list->setPageSize(static_cast<int>(resp.candidates.size()));
            std::vector<std::string> labels;
            labels.reserve(resp.candidates.size());
            for (std::size_t i = 0; i < resp.candidates.size(); ++i) {
                const auto &c = resp.candidates[i];
                std::string label = (i == resp.selected_candidate && !resp.primary_key_badge.empty())
                    ? resp.primary_key_badge
                    : std::to_string(i + 1);
                labels.push_back(std::move(label));
                list->append<VitekCandidateWord>(this, i, c.text);
            }
            list->setLabels(labels);
            if (resp.selected_candidate < resp.candidates.size()) {
                list->setGlobalCursorIndex(static_cast<int>(resp.selected_candidate));
            }
            panel.setCandidateList(std::move(list));
        }
        ui_dirty = true;
    }

    if (ui_dirty) {
        ic->updateUserInterface(UserInterfaceComponent::InputPanel);
    }
    if (resp.status_changed) {
        ic->updateUserInterface(UserInterfaceComponent::StatusArea);
    }
    if (event != nullptr && !resp.pass_through) {
        event->filterAndAccept();
    }
}

void VitekEngine::selectCandidate(InputContext *ic, std::size_t index) {
    auto *state = ic->propertyFor(&factory_);
    const auto resp = state->adapter.accept_candidate(index, makeSurrounding(ic));
    applyResponse(ic, resp, nullptr);
}

void VitekEngine::activate(const InputMethodEntry &, InputContextEvent &event) {
    auto *ic = event.inputContext();
    auto *state = ic->propertyFor(&factory_);
    (void)state->adapter.effective_vietnamese(makeFocusContext(ic));
    ic->updateUserInterface(UserInterfaceComponent::StatusArea);
}

void VitekEngine::deactivate(const InputMethodEntry &, InputContextEvent &event) {
    auto *ic = event.inputContext();
    auto *state = ic->propertyFor(&factory_);
    const auto resp = state->adapter.deactivate();
    applyResponse(ic, resp, nullptr);
}

void VitekEngine::reset(const InputMethodEntry &, InputContextEvent &event) {
    auto *ic = event.inputContext();
    auto *state = ic->propertyFor(&factory_);
    state->adapter.reset();
    auto &panel = ic->inputPanel();
    panel.reset();
    ic->updatePreedit();
    ic->updateUserInterface(UserInterfaceComponent::InputPanel);
}

void VitekEngine::keyEvent(const InputMethodEntry &, KeyEvent &keyEvent) {
    if (keyEvent.isRelease()) {
        return;
    }
    auto *ic = keyEvent.inputContext();
    auto *state = ic->propertyFor(&factory_);

    if (keyEvent.key().checkKeyList(config_.toggleModeKey.value())) {
        const auto resp = state->adapter.toggle_vietnamese(makeFocusContext(ic));
        applyResponse(ic, resp, &keyEvent);
        return;
    }

    const auto resp = state->adapter.handle_key(
        mapKeyEvent(keyEvent),
        makeFocusContext(ic),
        makeSurrounding(ic)
    );
    applyResponse(ic, resp, &keyEvent);
}

std::string VitekEngine::subMode(const InputMethodEntry &, InputContext &ic) {
    auto *state = ic.propertyFor(&factory_);
    return state->adapter.effective_vietnamese(makeFocusContext(&ic)) ? "VI" : "EN";
}

std::string VitekEngine::subModeLabelImpl(const InputMethodEntry &, InputContext &ic) {
    auto *state = ic.propertyFor(&factory_);
    return state->adapter.effective_vietnamese(makeFocusContext(&ic)) ? "VI" : "EN";
}

std::string VitekEngine::subModeIconImpl(const InputMethodEntry &, InputContext &) {
    return "fcitx-vitek";
}

} // namespace fcitx

FCITX_ADDON_FACTORY(fcitx::VitekEngineFactory)
