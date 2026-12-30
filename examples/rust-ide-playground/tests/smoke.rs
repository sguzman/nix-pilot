use rust_ide_playground::summary::{render, summarize, Summary};

#[test]
fn summarizes_punctuation_and_unicode() {
    assert_eq!(
        summarize("¡Hola! café ... Rustacean"),
        Summary {
            count: 3,
            characters: 17,
            longest: Some("Rustacean"),
        }
    );
}

#[test]
fn handles_empty_input() {
    assert_eq!(
        summarize(" ... "),
        Summary {
            count: 0,
            characters: 0,
            longest: None,
        }
    );
}

#[test]
fn renders_the_selected_feature() {
    let line = render(&summarize("Rust is fun"));
    #[cfg(feature = "shout")]
    assert_eq!(line, "3 WORDS, 9 CHARACTERS, LONGEST: RUST");
    #[cfg(not(feature = "shout"))]
    assert_eq!(line, "3 words, 9 characters, longest: Rust");
}
