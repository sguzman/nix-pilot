//! Summarize text using a borrowed longest word.

use crate::words::words;

/// Statistics that borrow the longest word from the original text.
#[derive(Debug, PartialEq, Eq)]
pub struct Summary<'a> {
    pub count: usize,
    pub characters: usize,
    pub longest: Option<&'a str>,
}

/// Collect word statistics, counting Unicode scalar values as characters.
pub fn summarize(text: &str) -> Summary<'_> {
    let words: Vec<_> = words(text).collect();
    let characters = words
        .iter()
        .map(|word| {
            let characters = word.chars();
            characters.count()
        })
        .sum();
    let longest = words
        .iter()
        .copied()
        .max_by_key(|word| word.chars().count());

    Summary {
        count: words.len(),
        characters,
        longest,
    }
}

/// Render a summary. Enable the `shout` feature to use uppercase output.
pub fn render(summary: &Summary<'_>) -> String {
    let longest = summary.longest.unwrap_or("(none)");
    let line = format!(
        "{} words, {} characters, longest: {longest}",
        summary.count, summary.characters
    );

    #[cfg(feature = "shout")]
    {
        line.to_uppercase()
    }
    #[cfg(not(feature = "shout"))]
    {
        line
    }
}
