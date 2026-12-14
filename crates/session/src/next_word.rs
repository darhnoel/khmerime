//! Next-word row: the words offered after a committed word, before anything is typed.
//!
//! The session keeps **Learned Word Pairs** (previous word → word, with a count) next to Learned
//! History, and a context: the word before the caret, or `"<s>"` at a sentence start. A commit
//! that produces Khmer learns the pairs it forms and moves the context to its last word; an
//! accepted prediction does the same. [`ImeSession::next_word_row`] builds the row for the
//! context: learned pairs first, then the built-in predictions or the ways to start.
//!
//! Persistence is one TSV: `h<TAB>word<TAB>count` for Learned History and
//! `p<TAB>previous<TAB>word<TAB>count` for pairs.

use std::collections::HashMap;

use khmerime_core::{Transliterator, WAYS_TO_START};

use crate::adapter_contract::should_persist_history_word;
use crate::ime_session::ImeSession;

/// The most items a next-word row shows.
pub const MAX_NEXT_WORD_ITEMS: usize = 8;
/// The most learned pairs kept for one previous word.
pub(crate) const MAX_PAIRS_PER_WORD: usize = 16;
/// The most learned pairs kept in total.
pub(crate) const MAX_LEARNED_PAIRS: usize = 20_000;
/// The context at a sentence start, and the previous word of a learned opener.
const SENTENCE_START: &str = "<s>";
/// The longest suffix of the text before the caret tried as a context word.
const MAX_CONTEXT_SUFFIX_CHARS: usize = 12;
/// Characters that end a sentence: the context after them is a sentence start.
const SENTENCE_END_CHARS: [char; 6] = ['\n', '។', '៕', '?', '!', '.'];

/// What a next-word row offers.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NextWordRowKind {
    /// Ways to start a sentence.
    Start,
    /// Words that follow the previous word.
    Next,
}

/// One word in a next-word row. `learned` is true when it comes from the person's own pairs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NextWordItem {
    pub text: String,
    pub learned: bool,
}

/// A next-word row: the words that follow the previous word, or the ways to start a sentence.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NextWordRow {
    pub kind: NextWordRowKind,
    pub items: Vec<NextWordItem>,
}

/// A learned pair removed by [`ImeSession::forget_learned`], kept so it can be restored.
/// `previous` is `"<s>"` for a learned opener.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ForgottenPair {
    pub previous: String,
    pub word: String,
    pub count: u32,
}

impl ImeSession {
    /// Replace Learned History and the learned pairs with the contents of `tsv`. Unparseable
    /// lines and words too long to persist are skipped.
    pub fn set_learned_words(&mut self, tsv: &str) {
        self.history.clear();
        self.learned_pairs.clear();
        for line in tsv.lines() {
            let fields = line.trim_end_matches('\r').split('\t').collect::<Vec<_>>();
            match fields.as_slice() {
                ["h", word, count] => {
                    if let Ok(count @ 1..) = count.parse::<usize>() {
                        if is_storable_word(word) {
                            self.history.insert((*word).to_owned(), count);
                        }
                    }
                }
                ["p", previous, word, count] => {
                    if let Ok(count @ 1..) = count.parse::<u32>() {
                        if is_storable_word(previous) && is_storable_word(word) {
                            self.learned_pairs
                                .entry((*previous).to_owned())
                                .or_default()
                                .insert((*word).to_owned(), count);
                        }
                    }
                }
                _ => {}
            }
        }
        let previous_words = self.learned_pairs.keys().cloned().collect::<Vec<_>>();
        for previous in &previous_words {
            self.enforce_pairs_per_word_cap(previous, None);
        }
        self.enforce_learned_pairs_cap(None);
        self.learned_changed = false;
    }

    /// Learned History and the learned pairs as TSV: history lines sorted by word, then pair
    /// lines sorted by previous word and word.
    pub fn learned_words_tsv(&self) -> String {
        let mut history = self
            .history
            .iter()
            .filter(|(word, _)| is_storable_word(word))
            .collect::<Vec<_>>();
        history.sort();
        let mut pairs = self
            .learned_pairs
            .iter()
            .flat_map(|(previous, words)| words.iter().map(move |(word, count)| (previous, word, count)))
            .collect::<Vec<_>>();
        pairs.sort();

        let mut tsv = String::new();
        for (word, count) in history {
            tsv.push_str(&format!("h\t{word}\t{count}\n"));
        }
        for (previous, word, count) in pairs {
            tsv.push_str(&format!("p\t{previous}\t{word}\t{count}\n"));
        }
        tsv
    }

    /// True once after Learned History or the learned pairs changed by learning, forgetting,
    /// restoring or clearing.
    pub fn take_learned_changed(&mut self) -> bool {
        std::mem::take(&mut self.learned_changed)
    }

    /// When disabled, commits and accepted predictions learn neither history nor pairs.
    pub fn set_learning_enabled(&mut self, enabled: bool) {
        self.learning_enabled = enabled;
    }

    /// Whether commits and accepted predictions learn.
    pub fn learning_enabled(&self) -> bool {
        self.learning_enabled
    }

    /// The next-word row for the stored context. A cleared context or a previous word with no
    /// predictions gives the starter row.
    pub fn next_word_row(&self) -> NextWordRow {
        self.row_and_previous().0
    }

    /// The next-word row and the previous word whose learned pairs it shows: the stored context,
    /// or `<s>` when the row is the starter row.
    fn row_and_previous(&self) -> (NextWordRow, String) {
        match self.next_word_context.as_deref() {
            None | Some(SENTENCE_START) => (self.starter_row(), SENTENCE_START.to_owned()),
            Some(previous) => {
                let builtin = self.transliterator.next_word_predictions(previous);
                let row = self.build_row(NextWordRowKind::Next, previous, builtin);
                if row.items.is_empty() {
                    (self.starter_row(), SENTENCE_START.to_owned())
                } else {
                    (row, previous.to_owned())
                }
            }
        }
    }

    /// The ways to start a sentence plus the person's learned openers.
    fn starter_row(&self) -> NextWordRow {
        let builtin = WAYS_TO_START.iter().map(|word| (*word).to_owned());
        self.build_row(NextWordRowKind::Start, SENTENCE_START, builtin)
    }

    /// Resolve the context from the text before the caret, store it, and return its row.
    pub fn next_word_row_for_text(&mut self, text_before_caret: &str) -> NextWordRow {
        self.next_word_context = self.resolve_next_word_context(text_before_caret);
        self.next_word_row()
    }

    /// The person tapped `word` in the row: learn it after the context, make it the context,
    /// and return the row that follows it.
    pub fn accept_prediction(&mut self, word: &str) -> NextWordRow {
        if self.learning_enabled {
            Transliterator::learn(&mut self.history, word);
            if let Some(previous) = self.next_word_context.clone() {
                self.learn_pair(&previous, word);
            }
            self.learned_changed = true;
        }
        self.next_word_context = Some(word.to_owned());
        self.last_committed_word = Some(word.to_owned());
        self.next_word_row()
    }

    /// Remove the learned pair behind `word` in the current row: from the stored context, or from
    /// `<s>` when the row is the starter row. `None` when the row has no learned pair for `word`,
    /// such as a built-in prediction.
    pub fn forget_learned(&mut self, word: &str) -> Option<ForgottenPair> {
        let previous = self.row_and_previous().1;
        let words = self.learned_pairs.get_mut(&previous)?;
        let count = words.remove(word)?;
        if words.is_empty() {
            self.learned_pairs.remove(&previous);
        }
        self.learned_changed = true;
        Some(ForgottenPair {
            previous,
            word: word.to_owned(),
            count,
        })
    }

    /// Put back a pair removed by [`ImeSession::forget_learned`], adding to any count learned since.
    pub fn restore_learned(&mut self, pair: ForgottenPair) {
        if !is_storable_word(&pair.previous) || !is_storable_word(&pair.word) || pair.count == 0 {
            return;
        }
        let pair_word = pair.word;
        let count = self
            .learned_pairs
            .entry(pair.previous.clone())
            .or_default()
            .entry(pair_word.clone())
            .or_insert(0);
        *count = count.saturating_add(pair.count);
        self.enforce_pairs_per_word_cap(&pair.previous, Some(&pair_word));
        self.enforce_learned_pairs_cap(Some((&pair.previous, &pair_word)));
        self.learned_changed = true;
    }

    /// Clear Learned History and the learned pairs.
    pub fn clear_learned(&mut self) {
        self.history.clear();
        self.learned_pairs.clear();
        self.learned_changed = true;
    }

    /// Record a commit of Khmer `words` (non-empty segments, in order): learn history and pairs
    /// when learning is enabled, and make the last word the context.
    pub(crate) fn learn_committed_words(&mut self, words: &[String]) {
        let Some(last) = words.last() else {
            return;
        };
        if self.learning_enabled {
            for word in words {
                Transliterator::learn(&mut self.history, word);
            }
            if let Some(previous) = self.next_word_context.clone() {
                self.learn_pair(&previous, &words[0]);
            }
            for pair in words.windows(2) {
                let previous = context_after(&pair[0]);
                self.learn_pair(&previous, &pair[1]);
            }
            self.learned_changed = true;
        }
        self.next_word_context = Some(context_after(last));
        self.last_committed_word = Some(last.clone());
    }

    /// Record a commit that produced no Khmer: the row has no context after it.
    pub(crate) fn note_raw_commit(&mut self) {
        self.next_word_context = None;
    }

    fn resolve_next_word_context(&self, text_before_caret: &str) -> Option<String> {
        let text = text_before_caret.trim_end_matches([' ', '\u{200b}']);
        match text.chars().last() {
            None => return Some(SENTENCE_START.to_owned()),
            Some(last) if SENTENCE_END_CHARS.contains(&last) => return Some(SENTENCE_START.to_owned()),
            Some(_) => {}
        }
        if let Some(word) = &self.last_committed_word {
            if !word.is_empty() && text.ends_with(word.as_str()) {
                return Some(word.clone());
            }
        }
        // Only the trailing run of Khmer chars is searched, and a suffix starts on a base letter,
        // so a context is always a Khmer word.
        let khmer_run_start = text
            .char_indices()
            .rev()
            .take_while(|(_, ch)| is_khmer_char(*ch))
            .last()
            .map(|(index, _)| index)?;
        let run = &text[khmer_run_start..];
        let starts = run
            .char_indices()
            .filter(|(_, ch)| is_khmer_base_letter(*ch))
            .map(|(index, _)| index)
            .collect::<Vec<_>>();
        starts
            .into_iter()
            .map(|index| &run[index..])
            .filter(|suffix| suffix.chars().count() <= MAX_CONTEXT_SUFFIX_CHARS)
            .find(|suffix| {
                self.learned_pairs.contains_key(*suffix) || self.transliterator.has_next_word_context(suffix)
            })
            .map(str::to_owned)
    }

    fn build_row(
        &self,
        kind: NextWordRowKind,
        previous: &str,
        builtin: impl IntoIterator<Item = String>,
    ) -> NextWordRow {
        let mut learned = self
            .learned_pairs
            .get(previous)
            .map(|words| words.iter().collect::<Vec<_>>())
            .unwrap_or_default();
        learned.sort_by(|left, right| right.1.cmp(left.1).then_with(|| left.0.cmp(right.0)));

        let mut items = learned
            .into_iter()
            .map(|(word, _)| NextWordItem {
                text: word.clone(),
                learned: true,
            })
            .collect::<Vec<_>>();
        for word in builtin {
            if items.len() >= MAX_NEXT_WORD_ITEMS {
                break;
            }
            if !items.iter().any(|item| item.text == word) {
                items.push(NextWordItem {
                    text: word,
                    learned: false,
                });
            }
        }
        items.truncate(MAX_NEXT_WORD_ITEMS);
        NextWordRow { kind, items }
    }

    fn learn_pair(&mut self, previous: &str, word: &str) {
        if !is_storable_word(previous) || !is_storable_word(word) {
            return;
        }
        let count = self
            .learned_pairs
            .entry(previous.to_owned())
            .or_default()
            .entry(word.to_owned())
            .or_insert(0);
        *count = count.saturating_add(1);
        self.enforce_pairs_per_word_cap(previous, Some(word));
        self.enforce_learned_pairs_cap(Some((previous, word)));
    }

    /// Evict the lowest-count pairs after `previous` (ties: the word that sorts first) until at
    /// most [`MAX_PAIRS_PER_WORD`] remain. `kept` is the word just learned; it stays.
    fn enforce_pairs_per_word_cap(&mut self, previous: &str, kept: Option<&str>) {
        let Some(words) = self.learned_pairs.get_mut(previous) else {
            return;
        };
        while words.len() > MAX_PAIRS_PER_WORD {
            let evicted = words
                .iter()
                .filter(|(word, _)| Some(word.as_str()) != kept)
                .min_by(|left, right| left.1.cmp(right.1).then_with(|| left.0.cmp(right.0)))
                .map(|(word, _)| word.clone());
            let Some(evicted) = evicted else {
                return;
            };
            words.remove(&evicted);
        }
    }

    /// Evict the lowest-count pairs overall (ties: the pair that sorts first) until at most
    /// [`MAX_LEARNED_PAIRS`] remain. `kept` is the pair just learned; it stays.
    fn enforce_learned_pairs_cap(&mut self, kept: Option<(&str, &str)>) {
        let mut total = self.learned_pairs.values().map(HashMap::len).sum::<usize>();
        while total > MAX_LEARNED_PAIRS {
            let evicted = self
                .learned_pairs
                .iter()
                .flat_map(|(previous, words)| words.iter().map(move |(word, count)| (count, previous, word)))
                .filter(|(_, previous, word)| Some((previous.as_str(), word.as_str())) != kept)
                .min()
                .map(|(_, previous, word)| (previous.clone(), word.clone()));
            let Some((previous, word)) = evicted else {
                return;
            };
            if let Some(words) = self.learned_pairs.get_mut(&previous) {
                words.remove(&word);
                if words.is_empty() {
                    self.learned_pairs.remove(&previous);
                }
            }
            total -= 1;
        }
    }
}

/// The context after committing `word`: a sentence start when it ends a sentence, else the word.
fn context_after(word: &str) -> String {
    match word.chars().last() {
        Some(last) if SENTENCE_END_CHARS.contains(&last) => SENTENCE_START.to_owned(),
        _ => word.to_owned(),
    }
}

/// A char of the Khmer block (U+1780–U+17FF).
fn is_khmer_char(ch: char) -> bool {
    ('\u{1780}'..='\u{17FF}').contains(&ch)
}

/// A Khmer base letter: a consonant or an independent vowel (U+1780–U+17B3).
fn is_khmer_base_letter(ch: char) -> bool {
    ('\u{1780}'..='\u{17B3}').contains(&ch)
}

/// A word the learned-words TSV can hold: non-empty, short enough to persist, one TSV field.
fn is_storable_word(word: &str) -> bool {
    !word.is_empty() && should_persist_history_word(word) && !word.contains(['\t', '\n', '\r'])
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;

    use khmerime_core::{DecoderConfig, Transliterator};

    use super::{ForgottenPair, NextWordRow, NextWordRowKind};
    use crate::ime_session::ImeSession;
    use crate::test_support::type_ascii;

    const KEY_RETURN: u32 = 0xFF0D;

    const FIXTURE_TSV: &str = "khnhom\tខ្ញុំ\ntov\tទៅ\nchang\tចង់\nphsar\tផ្សារ\n";
    const FIXTURE_PAIRS: [(&str, &str, u32); 3] = [("ខ្ញុំ", "ចង់", 7), ("ខ្ញុំ", "ទៅ", 3), ("ទៅ", "ផ្សារ", 5)];

    fn next_word_session() -> ImeSession {
        session_with(FIXTURE_TSV, &FIXTURE_PAIRS)
    }

    fn session_with(tsv: &str, pairs: &[(&str, &str, u32)]) -> ImeSession {
        let transliterator =
            Transliterator::from_tsv_str_with_word_pairs(tsv, pairs, DecoderConfig::shadow_interactive())
                .expect("fixture must parse");
        let mut session = ImeSession::new(transliterator, HashMap::new());
        session.focus_in();
        session
    }

    fn commit(session: &mut ImeSession, roman: &str) -> Option<String> {
        type_ascii(session, roman);
        session.process_key_event(KEY_RETURN, 0, 0).commit_text
    }

    fn texts(row: &NextWordRow) -> Vec<&str> {
        row.items.iter().map(|item| item.text.as_str()).collect()
    }

    #[test]
    fn empty_text_shows_ways_to_start() {
        let mut session = next_word_session();
        let row = session.next_word_row_for_text("");
        assert_eq!(row.kind, NextWordRowKind::Start);
        assert_eq!(row.items[0].text, "ខ្ញុំ");
        assert!(!row.items[0].learned);
    }

    #[test]
    fn text_after_khan_or_newline_is_sentence_start() {
        let mut session = next_word_session();
        for text in ["ខ្ញុំទៅ។", "ខ្ញុំទៅ\n"] {
            let row = session.next_word_row_for_text(text);
            assert_eq!(row.kind, NextWordRowKind::Start, "text {text:?}");
        }
    }

    #[test]
    fn text_ending_in_known_word_predicts_it() {
        let mut session = next_word_session();
        let row = session.next_word_row_for_text("សួស្តីខ្ញុំ ");
        assert_eq!(row.kind, NextWordRowKind::Next);
        assert_eq!(texts(&row), vec!["ចង់", "ទៅ"]);
        assert_eq!(session.next_word_row(), row);
    }

    #[test]
    fn unknown_previous_word_shows_the_starter_row() {
        let mut session = next_word_session();
        let row = session.next_word_row_for_text("អាប៊ិច");
        assert_eq!(row.kind, NextWordRowKind::Start);
        assert!(!row.items.is_empty());
        assert_eq!(row, session.next_word_row_for_text(""));
    }

    const OPENER: &str = "p\t<s>\tខ្ញុំ\t3\n";

    #[test]
    fn forget_removes_a_learned_opener_shown_in_the_fallback_starter_row() {
        for text in ["អាប៊ិច", "hello", "២០២៤"] {
            let mut session = next_word_session();
            session.set_learned_words(OPENER);
            let row = session.next_word_row_for_text(text);
            assert_eq!(row.kind, NextWordRowKind::Start, "text {text:?}");
            assert!(row.items[0].learned, "text {text:?}: the opener shows as learned");

            let pair = session.forget_learned("ខ្ញុំ").expect("the opener is forgotten");
            assert_eq!(pair.previous, "<s>");
            assert_eq!((pair.word.as_str(), pair.count), ("ខ្ញុំ", 3));
            assert_eq!(session.learned_words_tsv(), "");
            assert!(session.next_word_row().items.iter().all(|item| !item.learned));

            session.restore_learned(pair);
            assert_eq!(session.learned_words_tsv(), OPENER);
            assert!(
                session.next_word_row().items[0].learned,
                "text {text:?}: Undo restores it"
            );
        }
    }

    #[test]
    fn forget_after_a_raw_commit_removes_the_learned_opener() {
        let mut session = next_word_session();
        session.set_learned_words(OPENER);
        commit(&mut session, "tov");
        assert_eq!(commit(&mut session, "zzz").as_deref(), Some("zzz"));
        let row = session.next_word_row();
        assert_eq!(row.kind, NextWordRowKind::Start);
        assert!(row.items[0].learned);

        let pair = session.forget_learned("ខ្ញុំ").expect("the opener is forgotten");
        assert!(!session.learned_words_tsv().contains("p\t<s>\tខ្ញុំ\t"));
        session.restore_learned(pair);
        assert!(session.learned_words_tsv().contains("p\t<s>\tខ្ញុំ\t3\n"));
        assert!(session.next_word_row().items[0].learned);
    }

    #[test]
    fn accepting_a_starter_word_mid_sentence_learns_no_opener() {
        let mut session = next_word_session();
        session.next_word_row_for_text("អាប៊ិច");
        session.accept_prediction("ខ្ញុំ");
        let tsv = session.learned_words_tsv();
        assert!(tsv.contains("h\tខ្ញុំ\t"), "the word is learned in history: {tsv:?}");
        assert!(!tsv.contains("p\t<s>\t"), "no opener is learned mid-sentence: {tsv:?}");
    }

    #[test]
    fn commit_learns_pair_and_ranks_it_first() {
        let mut session = next_word_session();
        session.next_word_row_for_text("");
        assert_eq!(commit(&mut session, "khnhom").as_deref(), Some("ខ្ញុំ"));
        assert_eq!(commit(&mut session, "phsar").as_deref(), Some("ផ្សារ"));

        let row = session.next_word_row_for_text("ខ្ញុំ");
        assert_eq!(row.kind, NextWordRowKind::Next);
        assert_eq!(texts(&row), vec!["ផ្សារ", "ចង់", "ទៅ"]);
        assert!(row.items[0].learned);
        assert!(!row.items[1].learned);
        assert!(session.learned_words_tsv().contains("p\t<s>\tខ្ញុំ\t1\n"));
        assert!(session.take_learned_changed());
        assert!(!session.take_learned_changed());
    }

    #[test]
    fn commit_stores_the_committed_word_as_context() {
        let mut session = next_word_session();
        commit(&mut session, "tov");
        let row = session.next_word_row();
        assert_eq!(row.kind, NextWordRowKind::Next);
        assert_eq!(texts(&row), vec!["ផ្សារ"]);
    }

    #[test]
    fn raw_commit_clears_the_context() {
        let mut session = next_word_session();
        commit(&mut session, "tov");
        assert_eq!(commit(&mut session, "zzz").as_deref(), Some("zzz"));
        assert_eq!(session.next_word_row().kind, NextWordRowKind::Start);
    }

    #[test]
    fn accept_prediction_chains_and_learns() {
        let mut session = next_word_session();
        session.next_word_row_for_text("ខ្ញុំ");
        let row = session.accept_prediction("ទៅ");
        assert_eq!(row.kind, NextWordRowKind::Next);
        assert_eq!(row.items[0].text, "ផ្សារ");
        assert!(session.learned_words_tsv().contains("p\tខ្ញុំ\tទៅ\t1\n"));
        assert!(session.learned_words_tsv().contains("h\tទៅ\t1\n"));
    }

    #[test]
    fn learned_opener_rises_in_ways_to_start() {
        let mut session = next_word_session();
        session.next_word_row_for_text("");
        session.accept_prediction("យើង");
        let row = session.next_word_row_for_text("");
        assert_eq!(row.kind, NextWordRowKind::Start);
        assert_eq!(row.items[0].text, "យើង");
        assert!(row.items[0].learned);
        assert_eq!(row.items.iter().filter(|item| item.text == "យើង").count(), 1);
        assert_eq!(row.items[1].text, "ខ្ញុំ");
    }

    #[test]
    fn learning_disabled_learns_nothing_on_commit() {
        let mut session = next_word_session();
        session.set_learning_enabled(false);
        session.next_word_row_for_text("");
        commit(&mut session, "khnhom");
        session.accept_prediction("ទៅ");
        assert_eq!(session.learned_words_tsv(), "");
        assert!(session.history().is_empty());
        assert!(!session.take_learned_changed());
        // The context still follows the text.
        assert_eq!(texts(&session.next_word_row()), vec!["ផ្សារ"]);
    }

    #[test]
    fn forget_then_restore_round_trips() {
        let mut session = next_word_session();
        session.next_word_row_for_text("");
        commit(&mut session, "khnhom");
        commit(&mut session, "phsar");
        session.next_word_row_for_text("ខ្ញុំ");
        session.take_learned_changed();

        let forgotten = session.forget_learned("ផ្សារ");
        assert_eq!(
            forgotten,
            Some(ForgottenPair {
                previous: "ខ្ញុំ".to_owned(),
                word: "ផ្សារ".to_owned(),
                count: 1,
            })
        );
        assert!(session.take_learned_changed());
        assert_eq!(texts(&session.next_word_row()), vec!["ចង់", "ទៅ"]);

        session.restore_learned(forgotten.expect("forgotten pair"));
        assert!(session.take_learned_changed());
        let row = session.next_word_row();
        assert_eq!(texts(&row), vec!["ផ្សារ", "ចង់", "ទៅ"]);
        assert!(row.items[0].learned);
    }

    #[test]
    fn forget_builtin_word_returns_none() {
        let mut session = next_word_session();
        session.next_word_row_for_text("ខ្ញុំ");
        assert_eq!(session.forget_learned("ចង់"), None);
        assert!(!session.take_learned_changed());
        assert_eq!(texts(&session.next_word_row()), vec!["ចង់", "ទៅ"]);
    }

    #[test]
    fn clear_learned_empties_history_and_pairs() {
        let mut session = next_word_session();
        session.next_word_row_for_text("");
        commit(&mut session, "khnhom");
        commit(&mut session, "phsar");
        session.take_learned_changed();

        session.clear_learned();

        assert!(session.take_learned_changed());
        assert_eq!(session.learned_words_tsv(), "");
        assert!(session.history().is_empty());
        assert_eq!(texts(&session.next_word_row_for_text("ខ្ញុំ")), vec!["ចង់", "ទៅ"]);
    }

    #[test]
    fn tsv_round_trips_and_skips_bad_lines() {
        let mut session = next_word_session();
        let too_long = "ក".repeat(crate::MAX_PERSISTED_HISTORY_WORD_CHARS + 1);
        let input = format!(
            "p\tខ្ញុំ\tផ្សារ\t2\nh\tផ្សារ\t3\nbad line\nh\tទៅ\tmany\np\tខ្ញុំ\tទៅ\np\t<s>\tយើង\t4\nh\t{too_long}\t1\np\tខ្ញុំ\t{too_long}\t1\n\nh\tខ្ញុំ\t5\n"
        );
        session.set_learned_words(&input);

        let expected = "h\tខ្ញុំ\t5\nh\tផ្សារ\t3\np\t<s>\tយើង\t4\np\tខ្ញុំ\tផ្សារ\t2\n";
        assert_eq!(session.learned_words_tsv(), expected);
        assert_eq!(session.history().get("ផ្សារ"), Some(&3));
        assert!(!session.take_learned_changed());

        let mut reloaded = next_word_session();
        reloaded.set_learned_words(expected);
        assert_eq!(reloaded.learned_words_tsv(), expected);
        assert_eq!(texts(&reloaded.next_word_row_for_text("ខ្ញុំ"))[0], "ផ្សារ");
    }

    #[test]
    fn pairs_per_word_are_capped() {
        let mut session = next_word_session();
        let words = (0..17)
            .map(|offset| char::from_u32(0x1780 + offset).expect("Khmer consonant").to_string())
            .collect::<Vec<_>>();
        for word in &words {
            session.next_word_row_for_text("ខ្ញុំ");
            session.accept_prediction(word);
        }

        let tsv = session.learned_words_tsv();
        let pairs_after_khnhom = tsv.lines().filter(|line| line.starts_with("p\tខ្ញុំ\t")).count();
        assert_eq!(pairs_after_khnhom, super::MAX_PAIRS_PER_WORD);
        // All counts tie at 1, so the word that sorts first is evicted.
        assert!(!tsv.contains(&format!("p\tខ្ញុំ\t{}\t", words[0])));
        assert!(tsv.contains(&format!("p\tខ្ញុំ\t{}\t", words[16])));
    }

    #[test]
    fn learned_pairs_are_capped_in_total() {
        let mut session = next_word_session();
        let tsv = (0..=super::MAX_LEARNED_PAIRS)
            .map(|index| format!("p\tw{index}\tផ្សារ\t{}\n", if index == 7 { 1 } else { 2 }))
            .collect::<String>();
        session.set_learned_words(&tsv);

        let stored = session.learned_words_tsv();
        assert_eq!(stored.lines().count(), super::MAX_LEARNED_PAIRS);
        assert!(!stored.contains("p\tw7\t"), "the lowest count is evicted");
    }

    /// The fixture plus bigram rows for the `<num>` and `<oth>` context keys.
    fn session_with_marker_rows() -> ImeSession {
        let mut pairs = FIXTURE_PAIRS.to_vec();
        pairs.extend([("<num>", "ចង់", 9), ("<oth>", "ចង់", 9)]);
        session_with(FIXTURE_TSV, &pairs)
    }

    #[test]
    fn digits_before_a_word_leave_the_word_as_context() {
        let mut session = session_with_marker_rows();
        let row = session.next_word_row_for_text("២០២៤ខ្ញុំ");
        assert_eq!(texts(&row), vec!["ចង់", "ទៅ"]);
    }

    #[test]
    fn context_stops_at_a_zero_width_space() {
        let mut session = session_with_marker_rows();
        let row = session.next_word_row_for_text("x\u{200b}ទៅ");
        assert_eq!(texts(&row), vec!["ផ្សារ"]);
    }

    #[test]
    fn latin_text_shows_the_starter_row() {
        let mut session = session_with_marker_rows();
        assert_eq!(session.next_word_row_for_text("hello").kind, NextWordRowKind::Start);
    }

    #[test]
    fn text_ending_in_digits_shows_the_starter_row() {
        let mut session = next_word_session();
        let row = session.next_word_row_for_text("២០២៤");
        assert_eq!(row.kind, NextWordRowKind::Start);
        assert!(!row.items.is_empty());
    }

    fn khmer_letters(count: u32) -> Vec<String> {
        (0..count)
            .map(|offset| char::from_u32(0x1780 + offset).expect("Khmer consonant").to_string())
            .collect()
    }

    fn learn_after_khnhom(session: &mut ImeSession, word: &str) {
        session.next_word_row_for_text("ខ្ញុំ");
        session.accept_prediction(word);
    }

    #[test]
    fn new_follower_that_sorts_first_survives_the_cap() {
        let mut session = next_word_session();
        let words = khmer_letters(17);
        for word in &words[1..] {
            learn_after_khnhom(&mut session, word);
        }
        learn_after_khnhom(&mut session, &words[0]);

        let tsv = session.learned_words_tsv();
        assert_eq!(tsv.lines().filter(|line| line.starts_with("p\tខ្ញុំ\t")).count(), 16);
        assert!(tsv.contains(&format!("p\tខ្ញុំ\t{}\t1\n", words[0])));
        assert!(!tsv.contains(&format!("p\tខ្ញុំ\t{}\t", words[1])));
    }

    #[test]
    fn new_follower_survives_when_the_others_have_higher_counts() {
        let mut session = next_word_session();
        let words = khmer_letters(17);
        for word in &words[..16] {
            learn_after_khnhom(&mut session, word);
            learn_after_khnhom(&mut session, word);
        }
        learn_after_khnhom(&mut session, &words[16]);

        let tsv = session.learned_words_tsv();
        assert_eq!(tsv.lines().filter(|line| line.starts_with("p\tខ្ញុំ\t")).count(), 16);
        assert!(tsv.contains(&format!("p\tខ្ញុំ\t{}\t1\n", words[16])));
        assert!(!tsv.contains(&format!("p\tខ្ញុំ\t{}\t", words[0])));
    }

    #[test]
    fn new_pair_survives_the_total_cap() {
        let mut session = next_word_session();
        let tsv = (0..super::MAX_LEARNED_PAIRS)
            .map(|index| format!("p\tw{index}\tផ្សារ\t2\n"))
            .collect::<String>();
        session.set_learned_words(&tsv);
        learn_after_khnhom(&mut session, "ទៅ");

        let stored = session.learned_words_tsv();
        assert_eq!(
            stored.lines().filter(|line| line.starts_with("p\t")).count(),
            super::MAX_LEARNED_PAIRS
        );
        assert!(stored.contains("p\tខ្ញុំ\tទៅ\t1\n"));
        assert!(
            !stored.contains("p\tw0\t"),
            "the lowest other pair that sorts first is evicted"
        );
    }

    #[test]
    fn commit_ending_a_sentence_leaves_a_sentence_start() {
        let tsv = format!("{FIXTURE_TSV}dob\tទៅ។\n");
        let mut session = session_with(&tsv, &FIXTURE_PAIRS);
        assert_eq!(commit(&mut session, "dob").as_deref(), Some("ទៅ។"));
        assert_eq!(session.next_word_row().kind, NextWordRowKind::Start);

        // The next commit learns an opener, not a pair after the sentence-ending word.
        commit(&mut session, "khnhom");
        let tsv = session.learned_words_tsv();
        assert!(tsv.contains("p\t<s>\tខ្ញុំ\t1\n"));
        assert!(!tsv.contains("p\tទៅ។\t"));
    }

    #[test]
    fn spelled_word_learns_pair_from_context() {
        let mut session = next_word_session();
        session.next_word_row_for_text("ខ្ញុំ");
        type_ascii(&mut session, "phsar");
        let target = session.spell_target().expect("composing");
        let result = session.finish_spell(&target, "ផ្សារ");
        assert_eq!(result.commit_text.as_deref(), Some("ផ្សារ"));
        assert!(session.learned_words_tsv().contains("p\tខ្ញុំ\tផ្សារ\t1\n"));
        assert_eq!(session.next_word_row().kind, NextWordRowKind::Start);
    }
}
