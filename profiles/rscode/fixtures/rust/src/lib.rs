/// Doubles a value using saturating arithmetic.
///
/// ```
/// assert_eq!(rust_profile_smoke::double(21), 42);
/// ```
pub fn double(value: u32) -> u32 {
    value.saturating_mul(2)
}

#[cfg(test)]
mod tests {
    use super::double;

    #[test]
    fn saturates_at_the_limit() {
        assert_eq!(double(u32::MAX), u32::MAX);
    }
}
