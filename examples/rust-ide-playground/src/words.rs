//! Borrowed words and small text helpers.

/// Split text into words, trimming punctuation at each end.
///
/// Words borrow from the input, so no strings need to be allocated.
pub fn words(text: &str) -> impl Iterator<Item = &str> {
    text.split_whitespace()
        .map(|word| word.trim_matches(|character: char| !character.is_alphanumeric()))
        .filter(|word| !word.is_empty())
}
