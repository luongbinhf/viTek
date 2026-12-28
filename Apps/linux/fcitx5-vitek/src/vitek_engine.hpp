#ifndef VITEK_FCITX5_ENGINE_HPP
#define VITEK_FCITX5_ENGINE_HPP

#include "vitek_fcitx5_adapter.hpp"

#include <fcitx-config/configuration.h>
#include <fcitx-config/enum.h>
#include <fcitx-config/iniparser.h>
#include <fcitx-config/option.h>
#include <fcitx-utils/i18n.h>
#include <fcitx-utils/key.h>
#include <fcitx/addonfactory.h>
#include <fcitx/addoninstance.h>
#include <fcitx/addonmanager.h>
#include <fcitx/inputcontextproperty.h>
#include <fcitx/inputmethodengine.h>
#include <fcitx/instance.h>

#include <string>
#include <utility>
#include <vector>

namespace fcitx {

FCITX_CONFIG_ENUM(VitekInputMethodOption, Telex, Vni)
FCITX_CONFIG_ENUM(VitekToneStyleOption, Modern, Traditional)
FCITX_CONFIG_ENUM(VitekSuggestionAcceptOption, Tab, TabOrSpace, AltSpace)

FCITX_CONFIGURATION(
    VitekConfig,
    KeyListOption toggleModeKey{
        this,
        "ToggleModeKey",
        _("Toggle VI / EN"),
        {Key("Alt+Shift+V")},
        KeyListConstrain({KeyConstrainFlag::AllowModifierLess, KeyConstrainFlag::AllowModifierOnly})
    };
    Option<VitekInputMethodOption> inputMethod{
        this,
        "InputMethod",
        _("Input Method"),
        VitekInputMethodOption::Telex
    };
    Option<bool> autoDetectMethod{
        this,
        "AutoDetectMethod",
        _("Auto-detect Telex / VNI"),
        true
    };
    Option<VitekToneStyleOption> toneStyle{
        this,
        "ToneStyle",
        _("Tone Style (oa/oe/uy)"),
        VitekToneStyleOption::Modern
    };
    Option<bool> spellCheck{
        this,
        "SpellCheck",
        _("Spell Check"),
        true
    };
    Option<bool> restoreInvalidWords{
        this,
        "RestoreInvalidWords",
        _("Restore Invalid Words"),
        true
    };
    Option<bool> quickTelexW{
        this,
        "QuickTelexW",
        _("Quick Telex W (iw/yw -> iê/yê)"),
        true
    };
    Option<bool> smartTypoRecovery{
        this,
        "SmartTypoRecovery",
        _("Smart Typo Recovery (>100 WPM)"),
        true
    };
    Option<bool> keepEnglishWords{
        this,
        "KeepEnglishWords",
        _("Keep Common English Words"),
        true
    };
    Option<bool> autoNormalizeTeencode{
        this,
        "AutoNormalizeTeencode",
        _("Auto-normalize Teencode"),
        false
    };
    Option<bool> shortcutsInEnglishMode{
        this,
        "ShortcutsInEnglishMode",
        _("Expand Shortcuts in EN Mode"),
        false
    };
    Option<bool> showSuggestions{
        this,
        "ShowSuggestions",
        _("Show Word Suggestions"),
        false
    };
    Option<VitekSuggestionAcceptOption> suggestionAcceptMode{
        this,
        "SuggestionAcceptKey",
        _("Primary Suggestion Accept Key"),
        VitekSuggestionAcceptOption::Tab
    };
    Option<bool> editPreviousWord{
        this,
        "EditPreviousWord",
        _("Edit Previous Word on Mark Key"),
        true
    };
    Option<bool> smartPunctuation{
        this,
        "SmartPunctuation",
        _("Smart Punctuation (Left Snap)"),
        true
    };
    Option<bool> doubleSpacePeriod{
        this,
        "DoubleSpacePeriod",
        _("Double-space Smart Period / Question"),
        true
    };
    Option<bool> rememberAppMode{
        this,
        "RememberAppMode",
        _("Remember VI/EN Per Application"),
        true
    };
    Option<std::string> vocabularyPacks{
        this,
        "VocabularyPacks",
        _("Domain Vocabulary Packs (csv: tech,finance,legal,medical)"),
        ""
    };
);

class VitekEngine;

class VitekContextState final : public InputContextProperty {
public:
    explicit VitekContextState(const vitek::fcitx5_host::AdapterConfig &cfg)
        : adapter(cfg) {}

    vitek::fcitx5_host::VitekFcitx5Adapter adapter;
};

class VitekEngine final : public InputMethodEngineV2 {
public:
    explicit VitekEngine(Instance *instance);

    void activate(const InputMethodEntry &entry, InputContextEvent &event) override;
    void deactivate(const InputMethodEntry &entry, InputContextEvent &event) override;
    void keyEvent(const InputMethodEntry &entry, KeyEvent &keyEvent) override;
    void reset(const InputMethodEntry &entry, InputContextEvent &event) override;

    void reloadConfig() override;
    const Configuration *getConfig() const override { return &config_; }
    void setConfig(const RawConfig &config) override;

    std::string subMode(const InputMethodEntry &entry, InputContext &ic) override;
    std::string subModeLabelImpl(const InputMethodEntry &entry, InputContext &ic) override;
    std::string subModeIconImpl(const InputMethodEntry &entry, InputContext &ic) override;

    void selectCandidate(InputContext *ic, std::size_t index);

private:
    vitek::fcitx5_host::AdapterConfig buildAdapterConfig() const;
    void loadUserFiles();
    void applyResponse(
        InputContext *ic,
        const vitek::fcitx5_host::AdapterResponse &resp,
        KeyEvent *event
    );
    vitek::fcitx5_host::FocusContext makeFocusContext(InputContext *ic) const;
    vitek::fcitx5_host::SurroundingSnapshot makeSurrounding(InputContext *ic) const;
    vitek::fcitx5_host::KeyInput mapKeyEvent(const KeyEvent &keyEvent) const;

    Instance *instance_;
    VitekConfig config_;
    FactoryFor<VitekContextState> factory_;
    std::vector<std::pair<std::string, std::string>> shortcuts_;
    std::vector<std::string> custom_english_words_;
};

class VitekEngineFactory final : public AddonFactory {
public:
    AddonInstance *create(AddonManager *manager) override {
        return new VitekEngine(manager->instance());
    }
};

} // namespace fcitx

#endif // VITEK_FCITX5_ENGINE_HPP
