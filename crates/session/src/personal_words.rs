//! Personal words: the in-memory `personal` **Lexicon Pack** of an [`ImeSession`].
//!
//! A personal word is a roman spelling the person saved together with the Khmer they want for
//! it. From then on that roman gives the saved Khmer first, on every candidate path: the flat
//! Candidate List, the Phrase Wheel (`phrase_candidates`), the segmented strip, Segment Edit Mode,
//! and the Smart-mode model refinement. [`ImeSession::pin_personal`] is the single seam each of
//! those paths calls after it rewrites candidates.

use std::collections::{HashMap, HashSet};

use khmerime_core::{khnormal, normalize_pack_key, LexiconPack, Transliterator};

use crate::adapter_contract::{PhraseCandidate, PhraseSegment, SegmentedPreviewMode};
use crate::ime_session::ImeSession;
use crate::segment_model::{normalized_suggestion_key, SegmentedChoice, SegmentedSession};

/// One saved personal word: the roman the person types and the Khmer they want for it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PersonalWord {
    pub roman: String,
    pub khmer: String,
}

pub(crate) fn empty_personal_pack() -> LexiconPack {
    LexiconPack {
        id: "personal".to_owned(),
        version: "1".to_owned(),
        entries: HashMap::new(),
    }
}

/// Build the `personal` pack from words saved oldest first. Each key keeps its Khmer values
/// newest first, without duplicates; entries with an empty key or value are skipped.
fn build_personal_pack(words: &[PersonalWord]) -> LexiconPack {
    let mut pack = empty_personal_pack();
    for word in words.iter().rev() {
        let key = normalize_pack_key(&word.roman);
        let value = khnormal(word.khmer.trim(), "km");
        if key.is_empty() || value.is_empty() {
            continue;
        }
        let values = pack.entries.entry(key).or_default();
        if !values.contains(&value) {
            values.push(value);
        }
    }
    pack
}

/// `matches` first, then the rest of `list` without duplicates. Returns the new list and the
/// index of the text that was at `selected`, so a chosen candidate stays chosen.
fn personal_first(matches: &[String], list: Vec<String>, selected: usize) -> (Vec<String>, usize) {
    let selected_key = list.get(selected).map(|text| normalized_suggestion_key(text));
    let mut ordered = Vec::with_capacity(matches.len() + list.len());
    let mut seen = HashSet::new();
    for text in matches.iter().cloned().chain(list) {
        if seen.insert(normalized_suggestion_key(&text)) {
            ordered.push(text);
        }
    }
    let selected = selected_key
        .and_then(|key| ordered.iter().position(|text| normalized_suggestion_key(text) == key))
        .unwrap_or(0);
    (ordered, selected)
}

impl ImeSession {
    /// Replace the personal words (oldest first) and re-pin the live composition.
    pub fn set_personal_words(&mut self, words: Vec<PersonalWord>) {
        self.personal_pack = build_personal_pack(&words);
        self.personal_words = words;
        // A fresh decode drops whatever an earlier word list pinned. Keep the live state when the
        // person is editing a segment or already chose a candidate; pin on top of it instead.
        if !self.composition_raw.is_empty() && self.segment_edit_state.is_none() && !self.selection_touched {
            self.recompute_composition_state();
        } else {
            self.pin_personal();
        }
    }

    pub fn personal_words(&self) -> &[PersonalWord] {
        &self.personal_words
    }

    /// The saved Khmer for `input`, newest first. Empty when nothing is saved for it.
    pub(crate) fn personal_matches(&self, input: &str) -> Vec<String> {
        if self.personal_pack.entries.is_empty() {
            return Vec::new();
        }
        Transliterator::lexicon_pack_exact_matches(input, std::slice::from_ref(&self.personal_pack))
    }

    /// Normalized keys of the saved personal words for `input`, for marking candidates with ★.
    pub(crate) fn personal_keys(&self, input: &str) -> HashSet<String> {
        self.personal_matches(input)
            .iter()
            .map(|value| normalized_suggestion_key(value))
            .collect()
    }

    /// Rank personal words first everywhere the live composition shows candidates. Every path that
    /// rewrites candidates calls this last, so a refresh, a refine, or a segment edit cannot push a
    /// saved word down.
    ///
    /// A whole-composition match becomes Phrase Candidate 0 and drives the strip, because the
    /// phone's Space commits the strip. In Segment Edit Mode only the segments are re-ranked: a
    /// whole-composition rebuild would drop the edit.
    pub(crate) fn pin_personal(&mut self) {
        if self.personal_pack.entries.is_empty() || self.composition_raw.is_empty() {
            return;
        }
        if self.segment_edit_state.is_none() {
            self.pin_personal_composition();
        }
        self.pin_personal_segments();
    }

    fn pin_personal_composition(&mut self) {
        let matches = self.personal_matches(&self.composition_raw);
        if matches.is_empty() {
            return;
        }
        let (candidates, selected) =
            personal_first(&matches, std::mem::take(&mut self.candidates), self.selected_index);
        self.candidates = candidates;
        if self.selection_touched {
            // The person already chose a candidate: keep it chosen, only re-rank.
            self.selected_index = selected;
            return;
        }
        self.selected_index = 0;

        let match_keys = matches
            .iter()
            .map(|text| normalized_suggestion_key(text))
            .collect::<HashSet<_>>();
        self.phrase_candidates
            .retain(|phrase| !match_keys.contains(&normalized_suggestion_key(&phrase.text)));
        let personal_phrases = matches.iter().map(|text| PhraseCandidate {
            text: text.clone(),
            segments: vec![PhraseSegment {
                input: self.composition_raw.clone(),
                output: text.clone(),
                roman_hints: Vec::new(),
            }],
            from_model: false,
            lexicon_verified: true,
            personal: true,
        });
        self.phrase_candidates.splice(0..0, personal_phrases);
        self.selected_phrase_index = 0;
        self.visible_refined_segments = None;

        // Phrase 0 is one word spanning the whole composition. `build_segmented_session_from_pairs`
        // only builds a Segmented Session for two or more words, so build the one-word strip here
        // (as `select_phrase` does) with the whole-composition candidates behind the saved word.
        // Without a strip, commit falls back to `candidates[0]`, which is the saved word too.
        self.segmented_session =
            (self.options.segmented_preview == SegmentedPreviewMode::Enabled).then(|| SegmentedSession {
                raw_input: self.composition_raw.clone(),
                segments: vec![SegmentedChoice {
                    input: self.composition_raw.clone(),
                    start: 0,
                    end: self.composition_raw.chars().count(),
                    candidates: self.candidates.clone(),
                    selected: 0,
                }],
                focused: 0,
            });
    }

    /// Put each segment's personal words first in its candidates, keeping the segment's chosen
    /// word chosen: the strip keeps showing the phrase's own word until the person picks another.
    pub(crate) fn pin_personal_segments(&mut self) {
        if self.personal_pack.entries.is_empty() {
            return;
        }
        let Some(mut session) = self.segmented_session.take() else {
            return;
        };
        for segment in &mut session.segments {
            let matches = self.personal_matches(&segment.input);
            if matches.is_empty() {
                continue;
            }
            let (candidates, selected) =
                personal_first(&matches, std::mem::take(&mut segment.candidates), segment.selected);
            segment.candidates = candidates;
            segment.selected = selected;
        }
        self.segmented_session = Some(session);
    }
}

#[cfg(test)]
mod tests {
    use super::PersonalWord;
    use crate::ime_session::ImeSession;
    use crate::test_support::{
        segmented_default_session_like_ibus_bridge, segmented_deferred_session_like_ibus_bridge, session, type_ascii,
    };

    const KEY_TAB: u32 = 0xFF09;
    // The phone's Space key commits: the iOS and Android keyboards send Return to the session
    // (`spaceTapped` → `sendReturn`), so Visible Segmented Commit decides the text. Session-level
    // Space (0x20) cycles candidates instead.
    const KEY_PHONE_SPACE: u32 = 0xFF0D;

    fn words(pairs: &[(&str, &str)]) -> Vec<PersonalWord> {
        pairs
            .iter()
            .map(|(roman, khmer)| PersonalWord {
                roman: (*roman).to_owned(),
                khmer: (*khmer).to_owned(),
            })
            .collect()
    }

    fn strip_text(session: &ImeSession) -> String {
        session
            .snapshot()
            .segment_preview
            .iter()
            .map(|segment| segment.output.clone())
            .collect()
    }

    fn phone_space(session: &mut ImeSession) -> Option<String> {
        session.process_key_event(KEY_PHONE_SPACE, 0, 0).commit_text
    }

    fn assert_personal_first_and_committed(session: &mut ImeSession, expected: &str) {
        let snapshot = session.snapshot();
        let first = snapshot.phrase_candidates.first().expect("a phrase candidate");
        assert_eq!(first.text, expected);
        assert!(first.personal, "phrase 0 must carry the personal flag");
        assert_eq!(snapshot.selected_phrase_index, 0);
        assert_eq!(strip_text(session), expected, "phrase 0 drives the strip");
        assert_eq!(snapshot.candidates.first().map(String::as_str), Some(expected));
        assert_eq!(phone_space(session).as_deref(), Some(expected));
    }

    #[test]
    fn personal_word_comes_first_and_space_commits_it() {
        let mut session = session();
        session.set_personal_words(words(&[("meyli", "ម៉ីលិ")]));
        type_ascii(&mut session, "meyli");

        assert_personal_first_and_committed(&mut session, "ម៉ីលិ");
    }

    #[test]
    fn set_after_typing_repins_live_composition() {
        let mut session = session();
        type_ascii(&mut session, "meyli");
        session.set_personal_words(words(&[("meyli", "ម៉ីលិ")]));

        assert_personal_first_and_committed(&mut session, "ម៉ីលិ");
    }

    #[test]
    fn personal_match_ignores_case_and_symbols() {
        let mut session = session();
        session.set_personal_words(words(&[("Mey-li", "ម៉ីលិ")]));
        type_ascii(&mut session, "Meyli");

        assert_personal_first_and_committed(&mut session, "ម៉ីលិ");
    }

    #[test]
    fn two_spellings_newest_first() {
        let mut session = session();
        session.set_personal_words(words(&[("meyli", "ម៉ីលិ"), ("meyli", "ម៉ីលី")]));
        type_ascii(&mut session, "meyli");

        let snapshot = session.snapshot();
        let phrases = &snapshot.phrase_candidates;
        assert_eq!(phrases[0].text, "ម៉ីលី");
        assert_eq!(phrases[1].text, "ម៉ីលិ");
        assert!(phrases[0].personal && phrases[1].personal);
        assert_eq!(snapshot.candidates[..2], ["ម៉ីលី".to_owned(), "ម៉ីលិ".to_owned()]);
        assert_eq!(phone_space(&mut session).as_deref(), Some("ម៉ីលី"));
    }

    #[test]
    fn tapped_segment_shows_personal_candidate() {
        let mut session = session();
        session.set_personal_words(words(&[("tov", "ទៅៗ")]));
        type_ascii(&mut session, "khnhomtov");
        assert_eq!(session.snapshot().segment_preview[1].input, "tov");

        session.focus_segment(1);
        session.process_key_event(KEY_TAB, 0, 0);

        let snapshot = session.snapshot();
        assert!(snapshot.segment_edit_active);
        let first = &snapshot.candidate_display[0];
        assert_eq!(first.output, "ទៅៗ");
        assert!(
            first.personal,
            "the tapped segment's personal candidate carries the flag"
        );
        assert!(
            snapshot.candidate_display[1..].iter().all(|entry| !entry.personal),
            "only the saved word is marked"
        );
        assert_eq!(
            snapshot.segment_preview[1].output, "ទៅ",
            "the strip keeps the phrase's own word until a candidate is chosen"
        );
    }

    #[test]
    fn retyped_segment_gets_personal_word() {
        let mut session = session();
        session.set_personal_words(words(&[("tov", "ទៅៗ")]));
        type_ascii(&mut session, "khnhomjea");
        session.focus_segment(1);
        session.process_key_event(KEY_TAB, 0, 0);

        type_ascii(&mut session, "tov");

        let snapshot = session.snapshot();
        assert_eq!(snapshot.candidate_display[0].output, "ទៅៗ");
        assert!(snapshot.candidate_display[0].personal);
        assert_eq!(snapshot.segment_preview[1].output, "ទៅៗ");
    }

    #[test]
    fn non_matching_input_unchanged() {
        let mut with_words = session();
        with_words.set_personal_words(words(&[("meyli", "ម៉ីលិ")]));
        let mut without_words = session();
        type_ascii(&mut with_words, "jea");
        type_ascii(&mut without_words, "jea");

        let snapshot = with_words.snapshot();
        assert!(snapshot.candidate_display.iter().all(|entry| !entry.personal));
        assert!(snapshot.phrase_candidates.iter().all(|phrase| !phrase.personal));
        assert_eq!(snapshot, without_words.snapshot());
    }

    #[test]
    fn model_refinement_keeps_personal_first() {
        let mut session = segmented_default_session_like_ibus_bridge();
        assert!(
            session.visible_refiner_active(),
            "precondition: Smart-mode refiner attached"
        );
        session.set_personal_words(words(&[("meyli", "ម៉ីលិ")]));
        type_ascii(&mut session, "meyli");

        session.refine_segmented_with_visible_refiner("meyli");

        assert_personal_first_and_committed(&mut session, "ម៉ីលិ");
    }

    #[test]
    fn without_a_strip_the_flat_list_commits_the_personal_word() {
        // The IBus bridge defers the strip, so commit reads the selected flat candidate.
        let mut session = segmented_deferred_session_like_ibus_bridge();
        session.set_personal_words(words(&[("meyli", "ម៉ីលិ")]));
        type_ascii(&mut session, "meyli");

        let snapshot = session.snapshot();
        assert!(!snapshot.segmented_active);
        assert_eq!(snapshot.selected_index, Some(0));
        assert_eq!(snapshot.candidates[0], "ម៉ីលិ");
        assert!(snapshot.candidate_display[0].personal);
        assert_eq!(phone_space(&mut session).as_deref(), Some("ម៉ីលិ"));
    }

    #[test]
    fn empty_or_blank_entries_ignored() {
        let mut session = session();
        session.set_personal_words(words(&[("", "ក"), ("ka", " ")]));

        assert!(session.personal_pack.entries.is_empty());
        assert_eq!(session.personal_pack.id, "personal");
        assert_eq!(session.personal_words().len(), 2, "the saved list is kept as given");
    }
}
