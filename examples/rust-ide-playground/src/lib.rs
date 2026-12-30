//! Word statistics for exploring the Rust editor profile.

pub mod summary;
pub mod words;

/// Format a labeled line. Expand this macro in RSCode to inspect its output.
#[macro_export]
macro_rules! report_line {
    ($label:expr, $value:expr) => {
        format!("{}: {}", $label, $value)
    };
}
