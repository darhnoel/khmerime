//! English word suggestions for the keyboards' English mode.
//!
//! Stateless: the platform passes the word being typed (the letters before the
//! cursor) and gets completions back, most common first. The embedded list is
//! `data/english/en_words.txt` (wordfreq, CC BY-SA 4.0: see data/english/NOTICE.md).

use std::sync::OnceLock;

const DEFAULT_WORDS: &str = include_str!("../../../data/english/en_words.txt");

/// A ranked English word list with prefix completion.
pub struct EnglishLexicon {
    /// (word, rank) sorted alphabetically, so a prefix is one contiguous range.
    by_spelling: Vec<(String, u32)>,
}

impl EnglishLexicon {
    /// One lowercase word per line, most common first. `#` lines are comments.
    pub fn from_ranked_list(text: &str) -> Self {
        let mut by_spelling: Vec<(String, u32)> = text
            .lines()
            .map(str::trim)
            .filter(|line| !line.is_empty() && !line.starts_with('#'))
            .enumerate()
            .map(|(rank, word)| (word.to_lowercase(), rank as u32))
            .collect();
        by_spelling.sort();
        by_spelling.dedup_by(|later, earlier| later.0 == earlier.0);
        Self { by_spelling }
    }

    /// The embedded word list, parsed once on first use.
    pub fn shared() -> &'static Self {
        static SHARED: OnceLock<EnglishLexicon> = OnceLock::new();
        SHARED.get_or_init(|| Self::from_ranked_list(DEFAULT_WORDS))
    }

    /// Up to `limit` words starting with `typed`, most common first, cased to
    /// match what was typed ("He" → "Hello", "HEL" → "HELLO").
    pub fn completions(&self, typed: &str, limit: usize) -> Vec<String> {
        if typed.is_empty() || limit == 0 || !typed.chars().all(is_word_char) {
            return Vec::new();
        }
        let prefix = typed.to_lowercase();
        let start = self
            .by_spelling
            .partition_point(|(word, _)| word.as_str() < prefix.as_str());
        let mut matches: Vec<&(String, u32)> = self.by_spelling[start..]
            .iter()
            .take_while(|(word, _)| word.starts_with(&prefix))
            .collect();
        matches.sort_by_key(|(_, rank)| *rank);
        matches
            .into_iter()
            .take(limit)
            .map(|(word, _)| match_case(typed, word))
            .collect()
    }
}

/// Convenience over the shared embedded list.
pub fn english_completions(typed: &str, limit: usize) -> Vec<String> {
    EnglishLexicon::shared().completions(typed, limit)
}

fn is_word_char(c: char) -> bool {
    c.is_ascii_alphabetic() || c == '\''
}

fn match_case(typed: &str, word: &str) -> String {
    let letters: Vec<char> = typed.chars().filter(|c| c.is_ascii_alphabetic()).collect();
    let all_caps = letters.len() > 1 && letters.iter().all(|c| c.is_ascii_uppercase());
    if all_caps {
        return word.to_uppercase();
    }
    let first_cap = typed.chars().next().is_some_and(|c| c.is_ascii_uppercase());
    // The pronoun I is always capitalised, including in contractions (I'm, I'll).
    let pronoun_i = word == "i" || word.starts_with("i'");
    if first_cap || pronoun_i {
        let mut chars = word.chars();
        return match chars.next() {
            Some(first) => first.to_uppercase().chain(chars).collect(),
            None => String::new(),
        };
    }
    word.to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lexicon() -> EnglishLexicon {
        EnglishLexicon::from_ranked_list("# comment\nthe\nthat\nhello\nhelp\nthan\nheld\ni\ni'm\nhelicopter\n")
    }

    #[test]
    fn completes_prefix_most_common_first() {
        assert_eq!(lexicon().completions("hel", 3), vec!["hello", "help", "held"]);
    }

    #[test]
    fn typed_word_itself_is_a_suggestion_when_it_is_a_word() {
        assert_eq!(lexicon().completions("the", 3), vec!["the"]);
        assert_eq!(lexicon().completions("th", 3), vec!["the", "that", "than"]);
    }

    #[test]
    fn respects_limit() {
        assert_eq!(lexicon().completions("hel", 2), vec!["hello", "help"]);
    }

    #[test]
    fn capitalised_input_gives_capitalised_suggestions() {
        assert_eq!(lexicon().completions("Hel", 2), vec!["Hello", "Help"]);
    }

    #[test]
    fn caps_lock_input_gives_uppercase_suggestions() {
        assert_eq!(lexicon().completions("HEL", 2), vec!["HELLO", "HELP"]);
    }

    #[test]
    fn single_capital_letter_is_capitalised_not_shouted() {
        assert_eq!(lexicon().completions("H", 1), vec!["Hello"]);
    }

    #[test]
    fn pronoun_i_is_always_capitalised() {
        assert_eq!(lexicon().completions("i", 2), vec!["I", "I'm"]);
    }

    #[test]
    fn contractions_complete_through_the_apostrophe() {
        assert_eq!(lexicon().completions("i'", 2), vec!["I'm"]);
    }

    #[test]
    fn no_suggestions_for_empty_unknown_or_non_word_input() {
        assert!(lexicon().completions("", 3).is_empty());
        assert!(lexicon().completions("zzz", 3).is_empty());
        assert!(lexicon().completions("he1", 3).is_empty());
        assert!(lexicon().completions("ខ", 3).is_empty());
    }

    #[test]
    fn embedded_list_knows_common_words() {
        assert_eq!(english_completions("th", 3), vec!["the", "that", "this"]);
        assert_eq!(english_completions("don", 1), vec!["don't"]);
    }
}
