//! Pure-Rust, zero-dependency Vietnamese input method engine core for Linux, Windows, and Android.
//! Exports the exact C11 ABI declared in `Sources/CVitekCoreHeaders/include/vitek_core.h`.

mod generated_data;

#[path = "storage/backup.rs"]
pub mod backup;
#[path = "storage/encrypted_backup.rs"]
pub mod encrypted_backup;
#[path = "engine/composer.rs"]
pub mod composer;
#[path = "nlp/diacritic_restorer.rs"]
pub mod diacritic_restorer;
#[path = "engine/engine.rs"]
pub mod engine;
#[path = "engine/english_words.rs"]
pub mod english_words;
pub mod ffi;
#[path = "engine/glyphs.rs"]
pub mod glyphs;
#[path = "engine/letter.rs"]
pub mod letter;
#[path = "engine/options.rs"]
pub mod options;
#[path = "engine/orthography.rs"]
pub mod orthography;
#[path = "session/prediction.rs"]
pub mod prediction;
#[path = "session/session.rs"]
pub mod session;
#[path = "session/shortcuts.rs"]
pub mod shortcuts;
#[path = "nlp/smart_punctuation.rs"]
pub mod smart_punctuation;
#[path = "engine/spelling.rs"]
pub mod spelling;
#[path = "nlp/teencode.rs"]
pub mod teencode;
#[path = "nlp/text_converter.rs"]
pub mod text_converter;
#[path = "nlp/vietnamese_numbers.rs"]
pub mod vietnamese_numbers;
