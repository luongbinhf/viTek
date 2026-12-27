//! Pure-Rust, zero-dependency Vietnamese input method engine core for Linux, Windows, and Android.
//! Exports the exact C11 ABI declared in `Sources/CVitekCoreHeaders/include/vitek_core.h`.

mod generated_data;

pub mod composer;
pub mod diacritic_restorer;
pub mod engine;
pub mod english_words;
pub mod ffi;
pub mod glyphs;
pub mod letter;
pub mod options;
pub mod orthography;
pub mod prediction;
pub mod session;
pub mod shortcuts;
pub mod smart_punctuation;
pub mod spelling;
pub mod teencode;
pub mod text_converter;
pub mod vietnamese_numbers;
