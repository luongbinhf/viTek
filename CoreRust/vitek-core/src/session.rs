//! Host-agnostic input session, language mode resolver, and suggestion shortcut policy.

use std::collections::{HashMap, HashSet};

use crate::engine::VitekEngine;
use crate::prediction::{CandidateSource, WordCandidate};
use crate::shortcuts::{extract_cursor_placement, Shortcuts, CURSOR_MARKER};
use crate::teencode;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostEvent {
    Character(char),
    Backspace,
    Boundary,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HostCommand {
    Insert(String),
    Mark(String),
    MoveCaretLeft { utf16: usize, characters: usize },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SessionOutput {
    pub commands: Vec<HostCommand>,
    pub pass_through: bool,
}

#[derive(Debug, Clone)]
pub struct InputSession {
    pub engine: VitekEngine,
    pub shortcuts: Shortcuts,
    pub shortcuts_in_english_mode: bool,
    pub auto_normalize_teencode: bool,
    is_vietnamese: bool,
    marked: String,
    in_technical_token: bool,
    english_shortcut_buffer: String,
    at_english_word_start: bool,
    last_committed_word: Option<String>,
}

#[inline]
fn is_technical_connector(ch: char) -> bool {
    matches!(ch, '_' | '/' | '\\' | '@' | '$' | '#' | ':')
}

impl InputSession {
    pub fn new(engine: VitekEngine) -> Self {
        Self {
            engine,
            shortcuts: Shortcuts::new(),
            shortcuts_in_english_mode: false,
            auto_normalize_teencode: false,
            is_vietnamese: true,
            marked: String::new(),
            in_technical_token: false,
            english_shortcut_buffer: String::new(),
            at_english_word_start: true,
            last_committed_word: None,
        }
    }

    #[inline]
    pub fn is_vietnamese(&self) -> bool {
        self.is_vietnamese
    }

    pub fn handle(&mut self, event: HostEvent) -> SessionOutput {
        if !self.is_vietnamese {
            return self.handle_english_mode(event);
        }
        match event {
            HostEvent::Character(key) => {
                if key.is_whitespace() {
                    self.in_technical_token = false;
                } else if self.in_technical_token {
                    self.last_committed_word = None;
                    if key.is_alphabetic()
                        || key.is_numeric()
                        || is_technical_connector(key)
                        || key == '.'
                        || key == '-'
                    {
                        return SessionOutput {
                            commands: Vec::new(),
                            pass_through: true,
                        };
                    }
                    self.in_technical_token = false;
                }
                if self.engine.type_char(key) {
                    return SessionOutput {
                        commands: self.mark_commands(),
                        pass_through: false,
                    };
                }
                let had_word = self.engine.is_composing();
                let (commands, consumed) = self.finish_commands(Some(key));
                if is_technical_connector(key) || (key == '.' && had_word) {
                    self.in_technical_token = true;
                    self.last_committed_word = None;
                }
                SessionOutput {
                    commands,
                    pass_through: !consumed,
                }
            }
            HostEvent::Backspace => {
                self.last_committed_word = None;
                if self.in_technical_token {
                    self.in_technical_token = false;
                    return SessionOutput {
                        commands: Vec::new(),
                        pass_through: true,
                    };
                }
                if self.engine.delete_backward() {
                    return SessionOutput {
                        commands: self.mark_commands(),
                        pass_through: false,
                    };
                }
                SessionOutput {
                    commands: Vec::new(),
                    pass_through: true,
                }
            }
            HostEvent::Boundary => {
                self.in_technical_token = false;
                self.last_committed_word = None;
                SessionOutput {
                    commands: self.interrupt_commands(),
                    pass_through: true,
                }
            }
        }
    }

    pub fn restore_raw_keys(&mut self) -> Vec<HostCommand> {
        self.in_technical_token = false;
        self.marked.clear();
        match self.engine.restore_raw_keys() {
            Some(raw) => vec![HostCommand::Insert(raw)],
            None => Vec::new(),
        }
    }

    pub fn flush(&mut self) -> Vec<HostCommand> {
        if !self.is_vietnamese {
            return self.flush_english_shortcut(true, None).0;
        }
        self.finish_commands(None).0
    }

    pub fn resume(&mut self, word: &str) -> bool {
        if !self.is_vietnamese || !self.engine.resume(word) {
            return false;
        }
        self.marked = word.to_string();
        true
    }

    pub fn discard(&mut self) {
        self.engine.reset();
        self.marked.clear();
        self.in_technical_token = false;
        self.english_shortcut_buffer.clear();
        self.at_english_word_start = true;
        self.last_committed_word = None;
    }

    pub fn set_vietnamese(&mut self, on: bool) -> Vec<HostCommand> {
        if on == self.is_vietnamese {
            return Vec::new();
        }
        let cmds = if self.is_vietnamese {
            self.finish_commands(None).0
        } else {
            self.flush_english_shortcut(false, None).0
        };
        self.is_vietnamese = on;
        self.at_english_word_start = true;
        cmds
    }

    fn handle_english_mode(&mut self, event: HostEvent) -> SessionOutput {
        if !self.shortcuts_in_english_mode || self.shortcuts.is_empty() {
            return SessionOutput {
                commands: Vec::new(),
                pass_through: true,
            };
        }
        match event {
            HostEvent::Character(key) => {
                if !self.english_shortcut_buffer.is_empty() || self.at_english_word_start {
                    let mut candidate = self.english_shortcut_buffer.clone();
                    candidate.push(key);
                    if !key.is_whitespace() && self.shortcuts.has_prefix(&candidate) {
                        self.english_shortcut_buffer = candidate.clone();
                        self.marked = candidate.clone();
                        self.at_english_word_start = false;
                        return SessionOutput {
                            commands: vec![HostCommand::Mark(candidate)],
                            pass_through: false,
                        };
                    }
                }
                let is_break = !key.is_alphabetic() && !key.is_numeric() && !is_technical_connector(key);
                let (commands, consumed) =
                    self.flush_english_shortcut(is_break, if is_break { Some(key) } else { None });
                self.at_english_word_start = is_break || key.is_whitespace();
                SessionOutput {
                    commands,
                    pass_through: !consumed,
                }
            }
            HostEvent::Backspace => {
                if !self.english_shortcut_buffer.is_empty() {
                    self.english_shortcut_buffer.pop();
                    self.marked = self.english_shortcut_buffer.clone();
                    self.at_english_word_start = self.english_shortcut_buffer.is_empty();
                    return SessionOutput {
                        commands: vec![HostCommand::Mark(self.english_shortcut_buffer.clone())],
                        pass_through: false,
                    };
                }
                self.at_english_word_start = false;
                SessionOutput {
                    commands: Vec::new(),
                    pass_through: true,
                }
            }
            HostEvent::Boundary => {
                let (commands, _) = self.flush_english_shortcut(false, None);
                self.at_english_word_start = true;
                SessionOutput {
                    commands,
                    pass_through: true,
                }
            }
        }
    }

    fn flush_english_shortcut(
        &mut self,
        expand: bool,
        followed_by: Option<char>,
    ) -> (Vec<HostCommand>, bool) {
        if self.english_shortcut_buffer.is_empty() {
            return (Vec::new(), false);
        }
        let word = std::mem::take(&mut self.english_shortcut_buffer);
        self.marked.clear();
        let raw_text = if expand {
            self.shortcuts.expansion(&word).unwrap_or(word)
        } else {
            word
        };
        insertion_commands(&raw_text, followed_by)
    }

    fn mark_commands(&mut self) -> Vec<HostCommand> {
        let comp = self.engine.composition();
        if comp == self.marked {
            return Vec::new();
        }
        self.marked = comp.clone();
        vec![HostCommand::Mark(comp)]
    }

    fn interrupt_commands(&mut self) -> Vec<HostCommand> {
        let had_marked = !self.marked.is_empty();
        self.marked.clear();
        if !self.engine.is_composing() {
            return if had_marked {
                vec![HostCommand::Mark(String::new())]
            } else {
                Vec::new()
            };
        }
        let visible = self.engine.composition();
        self.engine.reset();
        if visible.is_empty() {
            if had_marked {
                vec![HostCommand::Mark(String::new())]
            } else {
                Vec::new()
            }
        } else {
            vec![HostCommand::Insert(visible)]
        }
    }

    fn finish_commands(&mut self, followed_by: Option<char>) -> (Vec<HostCommand>, bool) {
        let had_marked = !self.marked.is_empty();
        self.marked.clear();
        let Some(word) = self.engine.finish() else {
            self.last_committed_word = None;
            return (
                if had_marked {
                    vec![HostCommand::Mark(String::new())]
                } else {
                    Vec::new()
                },
                false,
            );
        };
        let expanded = if let Some(sc) = self
            .shortcuts
            .expansion(&word.text)
            .or_else(|| self.shortcuts.expansion(&word.keys))
        {
            sc
        } else if self.auto_normalize_teencode {
            teencode::normalize_word(
                &word.text,
                self.last_committed_word.as_deref(),
                None,
                teencode::TeencodeOptions::LIVE,
            )
            .unwrap_or_else(|| word.text.clone())
        } else {
            word.text.clone()
        };
        let followed_by_space = followed_by == Some(' ');
        let (placed_text, _, _) = extract_cursor_placement(&expanded);
        self.last_committed_word = if followed_by_space {
            Some(placed_text.clone())
        } else {
            None
        };
        if followed_by_space {
            self.engine.follow_space(&placed_text, &word);
        }
        insertion_commands(&expanded, followed_by)
    }
}

fn insertion_commands(raw_text: &str, trigger: Option<char>) -> (Vec<HostCommand>, bool) {
    if !raw_text.contains(CURSOR_MARKER) {
        return (vec![HostCommand::Insert(raw_text.to_string())], false);
    }
    let (placed_text, utf16_back, char_back) = extract_cursor_placement(raw_text);
    if let Some(trig) = trigger {
        let mut trig_buf = [0u8; 4];
        let trig_str = trig.encode_utf8(&mut trig_buf);
        let full = format!("{placed_text}{trig_str}");
        let utf16 = utf16_back + trig.len_utf16();
        let chars = char_back + 1;
        return (
            vec![
                HostCommand::Insert(full),
                HostCommand::MoveCaretLeft {
                    utf16,
                    characters: chars,
                },
            ],
            true,
        );
    }
    if utf16_back > 0 {
        return (
            vec![
                HostCommand::Insert(placed_text),
                HostCommand::MoveCaretLeft {
                    utf16: utf16_back,
                    characters: char_back,
                },
            ],
            false,
        );
    }
    (vec![HostCommand::Insert(placed_text)], false)
}

// MARK: - LanguageModeResolver

pub struct LanguageModeResolver;

impl LanguageModeResolver {
    #[allow(clippy::too_many_arguments)]
    pub fn effective_vietnamese(
        global_enabled: bool,
        focus_prefer_english: bool,
        is_secure_input: bool,
        is_structured_ascii_field: bool,
        bundle_id: Option<&str>,
        excluded_bundle_ids: &HashSet<String>,
        remember_app_mode: bool,
        per_app_modes: &HashMap<String, bool>,
        manual_field_override: Option<bool>,
    ) -> bool {
        if is_secure_input || focus_prefer_english || is_structured_ascii_field {
            return false;
        }
        if let Some(id) = bundle_id {
            if excluded_bundle_ids.contains(id) {
                return false;
            }
        }
        if let Some(ov) = manual_field_override {
            return ov;
        }
        if remember_app_mode {
            if let Some(id) = bundle_id {
                if let Some(&saved) = per_app_modes.get(id) {
                    return saved;
                }
            }
        }
        global_enabled
    }
}

// MARK: - SuggestionShortcutPolicy

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SuggestionAcceptKey {
    Tab,
    TabOrSpace,
    OptionSpace,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PolicyKey {
    Tab,
    Space,
    ReturnKey,
    Escape,
    Digit(usize),
    CharN,
    CharP,
    Other,
}

pub const MOD_SHIFT: u8 = 1 << 0;
pub const MOD_OPTION: u8 = 1 << 1;
pub const MOD_CONTROL: u8 = 1 << 2;

#[derive(Debug, Clone)]
pub struct PolicyState {
    pub count: usize,
    pub selected_index: usize,
    pub did_cycle_selection: bool,
    pub completing: bool,
    pub active_candidate: Option<WordCandidate>,
    pub composing_with_marks: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PolicyDecision {
    Accept(usize),
    MoveSelection(usize),
    Dismiss(bool),
    PassThrough,
}

pub struct SuggestionShortcutPolicy;

impl SuggestionShortcutPolicy {
    pub fn can_accept_with_space(mode: SuggestionAcceptKey, state: &PolicyState) -> bool {
        if mode != SuggestionAcceptKey::TabOrSpace || state.count == 0 {
            return false;
        }
        let Some(ref cand) = state.active_candidate else {
            return false;
        };
        if matches!(cand.source, CandidateSource::Identifier | CandidateSource::Keyword) {
            return false;
        }
        if state.did_cycle_selection {
            return true;
        }
        let is_inline_utility = cand.replacement_utf16_len.is_some()
            && !cand
                .expected_replaced_suffix
                .as_deref()
                .map(|s| s.ends_with(' '))
                .unwrap_or(false);
        if is_inline_utility {
            return true;
        }
        state.completing
    }

    pub fn primary_key_badge(mode: SuggestionAcceptKey, state: &PolicyState) -> &'static str {
        match mode {
            SuggestionAcceptKey::OptionSpace => "⌥␣",
            SuggestionAcceptKey::Tab => "⇥",
            SuggestionAcceptKey::TabOrSpace => {
                if Self::can_accept_with_space(mode, state) {
                    "⇥/␣"
                } else {
                    "⇥"
                }
            }
        }
    }

    pub fn evaluate(
        key: PolicyKey,
        modifiers: u8,
        mode: SuggestionAcceptKey,
        state: &PolicyState,
    ) -> PolicyDecision {
        if state.count == 0 {
            return PolicyDecision::PassThrough;
        }
        let active = state.selected_index.min(state.count - 1);

        if modifiers == MOD_OPTION {
            if let PolicyKey::Digit(idx) = key {
                return if idx < state.count {
                    PolicyDecision::Accept(idx)
                } else {
                    PolicyDecision::PassThrough
                };
            }
            if key == PolicyKey::Space {
                return PolicyDecision::Accept(active);
            }
        }

        if (modifiers == MOD_OPTION && key == PolicyKey::Tab)
            || (modifiers == MOD_CONTROL && key == PolicyKey::CharN)
        {
            return PolicyDecision::MoveSelection((active + 1) % state.count);
        }
        if (modifiers == (MOD_OPTION | MOD_SHIFT) && key == PolicyKey::Tab)
            || (modifiers == MOD_CONTROL && key == PolicyKey::CharP)
        {
            return PolicyDecision::MoveSelection((active + state.count - 1) % state.count);
        }

        if modifiers == MOD_SHIFT && key == PolicyKey::Tab {
            return PolicyDecision::PassThrough;
        }
        if modifiers == 0 && key == PolicyKey::Tab {
            return if matches!(mode, SuggestionAcceptKey::Tab | SuggestionAcceptKey::TabOrSpace) {
                PolicyDecision::Accept(active)
            } else {
                PolicyDecision::PassThrough
            };
        }
        if modifiers == 0 && key == PolicyKey::Space {
            return if Self::can_accept_with_space(mode, state) {
                PolicyDecision::Accept(active)
            } else {
                PolicyDecision::PassThrough
            };
        }
        if modifiers == 0 && key == PolicyKey::ReturnKey {
            return if state.did_cycle_selection {
                PolicyDecision::Accept(active)
            } else {
                PolicyDecision::PassThrough
            };
        }
        if modifiers == 0 && key == PolicyKey::Escape {
            return PolicyDecision::Dismiss(!state.composing_with_marks);
        }
        PolicyDecision::PassThrough
    }
}
