#include "vitek_ibus_adapter.hpp"

#include <ibus.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>

namespace {

using vitek::ibus_host::IbusAdapterResponse;
using vitek::ibus_host::IbusConfig;
using vitek::ibus_host::IbusFocusContext;
using vitek::ibus_host::IbusKeyInput;
using vitek::ibus_host::IbusSpecialKey;
using vitek::ibus_host::IbusSurroundingSnapshot;
using vitek::ibus_host::VitekIbusAdapter;

struct VitekIBusEngine {
    IBusEngine parent;
    VitekIbusAdapter *adapter;
    IBusLookupTable *lookup;
    IBusPropList *props;
    IBusProperty *mode_prop;
    guint purpose;
    gboolean supports_surrounding;
};

struct VitekIBusEngineClass {
    IBusEngineClass parent;
};

static GType vitek_ibus_engine_get_type(void);
G_DEFINE_TYPE(VitekIBusEngine, vitek_ibus_engine, IBUS_TYPE_ENGINE)

std::filesystem::path vitek_config_dir() {
    if (const char *xdg = std::getenv("XDG_CONFIG_HOME"); xdg != nullptr && xdg[0] != '\0') {
        return std::filesystem::path(xdg) / "vitek";
    }
    if (const char *home = std::getenv("HOME"); home != nullptr && home[0] != '\0') {
        return std::filesystem::path(home) / ".config" / "vitek";
    }
    return {};
}

std::string read_file_str(const std::filesystem::path &path) {
    if (path.empty()) return {};
    std::ifstream ifs(path);
    if (!ifs.is_open()) return {};
    std::ostringstream oss;
    oss << ifs.rdbuf();
    return oss.str();
}

void reload_adapter_files(VitekIbusAdapter &adapter) {
    const auto dir = vitek_config_dir();
    if (dir.empty()) return;
    IbusConfig cfg = vitek::ibus_host::parse_ibus_config_ini(read_file_str(dir / "ibus.conf"));
    adapter.set_config(cfg);
    adapter.set_shortcuts(vitek::ibus_host::parse_shortcut_file(read_file_str(dir / "shortcuts.txt")));
    adapter.set_custom_english_words(vitek::ibus_host::parse_word_list_file(read_file_str(dir / "english_words.txt")));
}

IbusFocusContext make_focus(VitekIBusEngine *self) {
    IbusFocusContext focus;
    focus.is_password = (self->purpose == IBUS_INPUT_PURPOSE_PASSWORD);
    focus.is_pin = (self->purpose == IBUS_INPUT_PURPOSE_PIN);
    focus.is_terminal = (self->purpose == IBUS_INPUT_PURPOSE_TERMINAL);
    focus.supports_surrounding = (self->supports_surrounding != FALSE);
    return focus;
}

IbusSurroundingSnapshot make_surrounding(VitekIBusEngine *self) {
    IbusSurroundingSnapshot snap;
    IBusText *text = nullptr;
    guint cursor = 0;
    guint anchor = 0;
    if (self->supports_surrounding) {
        ibus_engine_get_surrounding_text(IBUS_ENGINE(self), &text, &cursor, &anchor);
        if (text != nullptr && text->text != nullptr) {
            snap.valid = true;
            snap.text_utf8 = text->text;
            snap.cursor_cp = cursor;
            snap.anchor_cp = anchor;
        }
        if (text != nullptr) {
            g_object_unref(text);
        }
    }
    return snap;
}

IbusKeyInput map_key(guint keyval, guint state) {
    IbusKeyInput in;
    in.shift = (state & IBUS_SHIFT_MASK) != 0;
    in.ctrl = (state & IBUS_CONTROL_MASK) != 0;
    in.alt = (state & IBUS_MOD1_MASK) != 0;
    in.super_key = (state & IBUS_SUPER_MASK) != 0;

    if (keyval == IBUS_KEY_BackSpace) {
        in.special = IbusSpecialKey::Backspace;
        return in;
    }
    if (keyval == IBUS_KEY_Tab || keyval == IBUS_KEY_ISO_Left_Tab) {
        in.special = IbusSpecialKey::Tab;
        if (keyval == IBUS_KEY_ISO_Left_Tab) in.shift = true;
        return in;
    }
    if (keyval == IBUS_KEY_Return || keyval == IBUS_KEY_KP_Enter) {
        in.special = IbusSpecialKey::Return;
        return in;
    }
    if (keyval == IBUS_KEY_Escape) {
        in.special = IbusSpecialKey::Escape;
        return in;
    }
    if (keyval == IBUS_KEY_space || keyval == IBUS_KEY_KP_Space) {
        in.special = IbusSpecialKey::Space;
        in.unicode_scalar = ' ';
        return in;
    }
    if (keyval == IBUS_KEY_Left || keyval == IBUS_KEY_Right || keyval == IBUS_KEY_Up ||
        keyval == IBUS_KEY_Down || keyval == IBUS_KEY_Home || keyval == IBUS_KEY_End ||
        keyval == IBUS_KEY_Page_Up || keyval == IBUS_KEY_Page_Down || keyval == IBUS_KEY_Delete) {
        in.special = IbusSpecialKey::Navigation;
        return in;
    }
    if (keyval >= IBUS_KEY_0 && keyval <= IBUS_KEY_9) {
        in.special = IbusSpecialKey::Digit;
        in.digit_value = static_cast<int>(keyval - IBUS_KEY_0);
        in.unicode_scalar = static_cast<std::uint32_t>('0' + in.digit_value);
        return in;
    }
    const guint32 u = ibus_keyval_to_unicode(keyval);
    if (u >= 0x20u && u != 0x7Fu) {
        in.unicode_scalar = u;
    }
    return in;
}

void update_mode_property(VitekIBusEngine *self) {
    if (self->mode_prop == nullptr || self->adapter == nullptr) return;
    const bool vi = self->adapter->effective_vietnamese(make_focus(self));
    IBusText *label = ibus_text_new_from_string(vi ? "VI — Tiếng Việt" : "EN — English");
    IBusText *symbol = ibus_text_new_from_string(vi ? "VI" : "EN");
    ibus_property_set_label(self->mode_prop, label);
    ibus_property_set_symbol(self->mode_prop, symbol);
    ibus_engine_update_property(IBUS_ENGINE(self), self->mode_prop);
}

void apply_response(VitekIBusEngine *self, const IbusAdapterResponse &resp) {
    IBusEngine *engine = IBUS_ENGINE(self);
    if (resp.delete_surrounding_chars > 0 && self->supports_surrounding) {
        ibus_engine_delete_surrounding_text(
            engine,
            -static_cast<gint>(resp.delete_surrounding_chars),
            resp.delete_surrounding_chars
        );
    }
    if (!resp.commit_text.empty()) {
        IBusText *text = ibus_text_new_from_string(resp.commit_text.c_str());
        ibus_engine_commit_text(engine, text);
    }
    for (std::uint32_t i = 0; i < resp.move_caret_left_chars; ++i) {
        ibus_engine_forward_key_event(engine, IBUS_KEY_Left, 0, 0);
    }
    if (resp.set_preedit.has_value()) {
        if (resp.set_preedit->empty()) {
            ibus_engine_hide_preedit_text(engine);
        } else {
            IBusText *pre = ibus_text_new_from_string(resp.set_preedit->c_str());
            const guint len = vitek::ibus_host::utf8_codepoint_count(*resp.set_preedit);
            const guint ul = resp.preedit_underlined ? IBUS_ATTR_UNDERLINE_SINGLE : IBUS_ATTR_UNDERLINE_NONE;
            ibus_text_append_attribute(pre, IBUS_ATTR_TYPE_UNDERLINE, ul, 0, static_cast<gint>(len));
            ibus_engine_update_preedit_text_with_mode(engine, pre, len, TRUE, IBUS_ENGINE_PREEDIT_COMMIT);
        }
    }
    if (resp.update_candidates) {
        ibus_lookup_table_clear(self->lookup);
        if (resp.candidates.empty()) {
            ibus_engine_hide_lookup_table(engine);
        } else {
            ibus_lookup_table_set_orientation(self->lookup, IBUS_ORIENTATION_HORIZONTAL);
            ibus_lookup_table_set_page_size(self->lookup, static_cast<guint>(resp.candidates.size()));
            for (std::size_t i = 0; i < resp.candidates.size(); ++i) {
                const auto &c = resp.candidates[i];
                const std::string badge = (i == resp.selected_candidate && !resp.primary_key_badge.empty())
                    ? resp.primary_key_badge
                    : std::to_string(i + 1);
                IBusText *lbl = ibus_text_new_from_string(badge.c_str());
                ibus_lookup_table_set_label(self->lookup, static_cast<guint>(i), lbl);
                IBusText *cand_text = ibus_text_new_from_string(c.text.c_str());
                ibus_lookup_table_append_candidate(self->lookup, cand_text);
            }
            if (resp.selected_candidate < resp.candidates.size()) {
                ibus_lookup_table_set_cursor_pos(self->lookup, static_cast<guint>(resp.selected_candidate));
            }
            ibus_engine_update_lookup_table(engine, self->lookup, TRUE);
        }
    }
    if (resp.status_changed) {
        update_mode_property(self);
    }
}

void vitek_ibus_engine_init(VitekIBusEngine *self) {
    self->adapter = new VitekIbusAdapter();
    reload_adapter_files(*self->adapter);
    self->lookup = ibus_lookup_table_new(5, 0, TRUE, TRUE);
    g_object_ref_sink(self->lookup);
    self->purpose = IBUS_INPUT_PURPOSE_FREE_FORM;
    self->supports_surrounding = TRUE;

    self->props = ibus_prop_list_new();
    g_object_ref_sink(self->props);
    IBusText *vi_label = ibus_text_new_from_string("VI — Tiếng Việt");
    IBusText *vi_tip = ibus_text_new_from_string("Chuyển chế độ Tiếng Việt / English (Alt+Shift+V)");
    self->mode_prop = ibus_property_new(
        "vitek.toggle_mode",
        PROP_TYPE_NORMAL,
        vi_label,
        "ibus-vitek",
        vi_tip,
        TRUE,
        TRUE,
        PROP_STATE_UNCHECKED,
        nullptr
    );
    ibus_property_set_symbol(self->mode_prop, ibus_text_new_from_string("VI"));
    ibus_prop_list_append(self->props, self->mode_prop);

    IBusProperty *reload_prop = ibus_property_new(
        "vitek.reload",
        PROP_TYPE_NORMAL,
        ibus_text_new_from_string("Nạp lại cấu hình viTek"),
        "view-refresh",
        ibus_text_new_from_string("Đọc lại ~/.config/vitek/ibus.conf"),
        TRUE,
        TRUE,
        PROP_STATE_UNCHECKED,
        nullptr
    );
    ibus_prop_list_append(self->props, reload_prop);
}

void vitek_ibus_engine_finalize(GObject *obj) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(obj);
    if (self->adapter != nullptr) {
        delete self->adapter;
        self->adapter = nullptr;
    }
    if (self->lookup != nullptr) {
        g_object_unref(self->lookup);
        self->lookup = nullptr;
    }
    if (self->props != nullptr) {
        g_object_unref(self->props);
        self->props = nullptr;
        self->mode_prop = nullptr;
    }
    G_OBJECT_CLASS(vitek_ibus_engine_parent_class)->finalize(obj);
}

gboolean vitek_process_key_event(IBusEngine *engine, guint keyval, guint /*keycode*/, guint state) {
    if ((state & IBUS_RELEASE_MASK) != 0) {
        return FALSE;
    }
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    const IbusKeyInput key = map_key(keyval, state);
    if (key.alt && key.shift && !key.ctrl && !key.super_key &&
        (keyval == IBUS_KEY_v || keyval == IBUS_KEY_V)) {
        const auto resp = self->adapter->toggle_vietnamese(make_focus(self));
        apply_response(self, resp);
        return resp.pass_through ? FALSE : TRUE;
    }
    const auto resp = self->adapter->handle_key(key, make_focus(self), make_surrounding(self));
    apply_response(self, resp);
    return resp.pass_through ? FALSE : TRUE;
}

void vitek_focus_in(IBusEngine *engine) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    (void)self->adapter->effective_vietnamese(make_focus(self));
    ibus_engine_register_properties(engine, self->props);
    update_mode_property(self);
    IBUS_ENGINE_CLASS(vitek_ibus_engine_parent_class)->focus_in(engine);
}

void vitek_focus_out(IBusEngine *engine) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    apply_response(self, self->adapter->deactivate());
    IBUS_ENGINE_CLASS(vitek_ibus_engine_parent_class)->focus_out(engine);
}

void vitek_reset(IBusEngine *engine) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    self->adapter->reset();
    ibus_engine_hide_preedit_text(engine);
    ibus_engine_hide_lookup_table(engine);
    IBUS_ENGINE_CLASS(vitek_ibus_engine_parent_class)->reset(engine);
}

void vitek_enable(IBusEngine *engine) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    ibus_engine_register_properties(engine, self->props);
    update_mode_property(self);
    IBUS_ENGINE_CLASS(vitek_ibus_engine_parent_class)->enable(engine);
}

void vitek_disable(IBusEngine *engine) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    apply_response(self, self->adapter->deactivate());
    IBUS_ENGINE_CLASS(vitek_ibus_engine_parent_class)->disable(engine);
}

void vitek_set_content_type(IBusEngine *engine, guint purpose, guint /*hints*/) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    self->purpose = purpose;
    update_mode_property(self);
}

void vitek_property_activate(IBusEngine *engine, const gchar *prop_name, guint /*prop_state*/) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    if (prop_name == nullptr) return;
    if (std::strcmp(prop_name, "vitek.toggle_mode") == 0) {
        apply_response(self, self->adapter->toggle_vietnamese(make_focus(self)));
    } else if (std::strcmp(prop_name, "vitek.reload") == 0) {
        reload_adapter_files(*self->adapter);
        update_mode_property(self);
    }
}

void vitek_candidate_clicked(IBusEngine *engine, guint index, guint /*button*/, guint /*state*/) {
    auto *self = reinterpret_cast<VitekIBusEngine *>(engine);
    apply_response(self, self->adapter->accept_candidate(index, make_surrounding(self)));
}

void vitek_ibus_engine_class_init(VitekIBusEngineClass *klass) {
    G_OBJECT_CLASS(klass)->finalize = vitek_ibus_engine_finalize;
    IBusEngineClass *engine_class = IBUS_ENGINE_CLASS(klass);
    engine_class->process_key_event = vitek_process_key_event;
    engine_class->focus_in = vitek_focus_in;
    engine_class->focus_out = vitek_focus_out;
    engine_class->reset = vitek_reset;
    engine_class->enable = vitek_enable;
    engine_class->disable = vitek_disable;
    engine_class->set_content_type = vitek_set_content_type;
    engine_class->property_activate = vitek_property_activate;
    engine_class->candidate_clicked = vitek_candidate_clicked;
}

void print_component_xml(const char *exec_path) {
    std::printf(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        "<component>\n"
        "  <name>io.github.luongbinhf.viTek</name>\n"
        "  <description>viTek Vietnamese Input Method (Rust core)</description>\n"
        "  <exec>%s --ibus</exec>\n"
        "  <version>%s</version>\n"
        "  <author>viTek Contributors</author>\n"
        "  <license>MIT</license>\n"
        "  <homepage>https://github.com/luongbinhf/viTek</homepage>\n"
        "  <engines>\n"
        "    <engine>\n"
        "      <name>vitek</name>\n"
        "      <language>vi</language>\n"
        "      <license>MIT</license>\n"
        "      <author>viTek Contributors</author>\n"
        "      <icon>ibus-vitek</icon>\n"
        "      <layout>us</layout>\n"
        "      <longname>viTek (Telex / VNI)</longname>\n"
        "      <description>Vietnamese input method powered by viTek Rust core</description>\n"
        "      <rank>80</rank>\n"
        "      <symbol>VI</symbol>\n"
        "    </engine>\n"
        "  </engines>\n"
        "</component>\n",
        exec_path,
        vitek_core_version()
    );
}

void on_bus_disconnected(IBusBus *, gpointer) {
    ibus_quit();
}

} // namespace

int main(int argc, char **argv) {
    bool is_ibus = false;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--version") == 0) {
            std::printf("ibus-engine-vitek %s (ABI v%u)\n", vitek_core_version(), vitek_core_abi_version());
            return 0;
        }
        if (std::strcmp(argv[i], "--xml") == 0) {
            print_component_xml(argv[0]);
            return 0;
        }
        if (std::strcmp(argv[i], "--ibus") == 0) {
            is_ibus = true;
        }
    }

    ibus_init();
    IBusBus *bus = ibus_bus_new();
    g_signal_connect(bus, "disconnected", G_CALLBACK(on_bus_disconnected), nullptr);
    IBusFactory *factory = ibus_factory_new(ibus_bus_get_connection(bus));
    ibus_factory_add_engine(factory, "vitek", vitek_ibus_engine_get_type());

    if (is_ibus) {
        ibus_bus_request_name(bus, "io.github.luongbinhf.viTek", 0);
    } else {
        IBusComponent *component = ibus_component_new(
            "io.github.luongbinhf.viTek",
            "viTek Vietnamese Input Method",
            vitek_core_version(),
            "MIT",
            "viTek Contributors",
            "https://github.com/luongbinhf/viTek",
            "",
            "ibus-vitek"
        );
        ibus_component_add_engine(
            component,
            ibus_engine_desc_new(
                "vitek",
                "viTek (Telex / VNI)",
                "Vietnamese input method powered by viTek Rust core",
                "vi",
                "MIT",
                "viTek Contributors",
                "ibus-vitek",
                "us"
            )
        );
        ibus_bus_register_component(bus, component);
    }

    ibus_main();
    g_object_unref(factory);
    g_object_unref(bus);
    return 0;
}
