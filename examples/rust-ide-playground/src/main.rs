use rust_ide_playground::report_line;
use rust_ide_playground::summary::{render, summarize};

fn main() {
    let arguments: Vec<_> = std::env::args().skip(1).collect();
    let text = if arguments.is_empty() {
        "Rust makes small experiments pleasant".to_owned()
    } else {
        arguments.join(" ")
    };

    let summary = summarize(&text);
    println!("{}", report_line!("Summary", render(&summary)));
}
