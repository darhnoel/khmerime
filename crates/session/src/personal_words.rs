//! Personal words: the in-memory `personal` **Lexicon Pack** of an [`ImeSession`].
//!
//! A personal word is a roman spelling the person saved together with the Khmer they want for
//! it. From then on that roman gives the saved Khmer first, on every candidate path: the flat
//! Candidate List, the Phrase Wheel (`phrase_candidates`), the segmented strip, Segment Edit Mode,
//! and the Smart-mode model refinement. [`ImeSession::pin_personal`] is the single seam each of
//! those paths calls after it rewrites candidates.

use std::collections::{HashMap, HashSet};

use khmerime_core::{khnormal, normalize_pack_key, LexiconPack, Transliterator};

use crate::adapter_contract::{PhraseCandidate, PhraseSegment, SessionResult};
use crate::ime_session::ImeSession;
use crate::segment_model::normalized_suggestion_key;

/// One saved personal word: the roman the person types and the Khmer they want for it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PersonalWord {
    pub roman: String,
    pub khmer: String,
}

/// What the spelling screen opens on: the roman to spell and the Khmer to start from.
///
/// `segment_index` is `Some` when the person tapped a segment (or is editing one in Segment Edit
/// Mode) and `None` when they spell the whole composition.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SpellTarget {
    pub segment_index: Option<usize>,
    pub roman: String,
    pub initial: String,
}

/// Parse the personal words file: one `roman<TAB>khmer` per line, oldest first. Blank lines and
/// lines without a tab are skipped; a trailing `\r` is trimmed. Order is kept.
pub fn parse_personal_words_tsv(tsv: &str) -> Vec<PersonalWord> {
    tsv.lines()
        .filter_map(|line| {
            let (roman, khmer) = line.trim_end_matches('\r').split_once('\t')?;
            Some(PersonalWord {
                roman: roman.to_owned(),
                khmer: khmer.to_owned(),
            })
        })
        .collect()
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
        // person is editing a segment, tapped one, or already chose a candidate; pin on top of it
        // instead. A fresh decode is Standard, so it would also drop a Smart-mode segmentation.
        if !self.composition_raw.is_empty()
            && self.segment_edit_state.is_none()
            && !self.segment_tapped
            && !self.selection_touched
        {
            self.recompute_composition_state();
        } else {
            self.pin_personal();
        }
    }

    /// The word the spelling screen should open on, or `None` when nothing is composing. In
    /// Segment Edit Mode it is the edited segment; after the person tapped a segment it is that
    /// segment; otherwise it is the whole composition.
    pub fn spell_target(&self) -> Option<SpellTarget> {
        if self.composition_raw.is_empty() {
            return None;
        }
        if let Some(session) = &self.segmented_session {
            let index = match &self.segment_edit_state {
                Some(edit) => Some(edit.index),
                None => self.segment_tapped.then_some(session.focused),
            };
            if let Some((index, segment)) = index.and_then(|index| Some((index, session.segments.get(index)?))) {
                return Some(SpellTarget {
                    segment_index: Some(index),
                    roman: segment.input.clone(),
                    initial: segment.selected_text(),
                });
            }
        }
        let initial = match &self.segmented_session {
            Some(session) => session.composed_text(),
            None => self.selected_or_raw_fallback(),
        };
        Some(SpellTarget {
            segment_index: None,
            roman: self.composition_raw.clone(),
            initial,
        })
    }

    /// Apply a spelled word after the caller added it with [`ImeSession::set_personal_words`].
    /// A whole-composition target commits the word and learns it. A segment target selects the
    /// word in the segment with the target's roman, leaves Segment Edit Mode, and keeps composing;
    /// when no segment has that roman any more, nothing changes.
    pub fn finish_spell(&mut self, target: &SpellTarget, khmer: &str) -> SessionResult {
        let khmer = khnormal(khmer.trim(), "km");
        if khmer.is_empty() || self.composition_raw.is_empty() {
            return SessionResult::default();
        }
        match target.segment_index {
            None => {
                let history_changed = khmer != self.composition_raw;
                if history_changed {
                    self.learn_committed_words(std::slice::from_ref(&khmer));
                } else {
                    self.note_raw_commit();
                }
                self.reset();
                SessionResult {
                    consumed: true,
                    commit_text: Some(khmer),
                    history_changed,
                }
            }
            Some(index) => {
                let Some(session) = self.segmented_session.as_mut() else {
                    return SessionResult::default();
                };
                // The word goes to the segment spelled from: the target's index while that segment
                // still has the target's roman, else the segment that has it. When none has it (the
                // strip was rebuilt in between), no segment changes; the word is saved and ranks
                // first wherever its roman is typed.
                let index = if session
                    .segments
                    .get(index)
                    .is_some_and(|segment| segment.input == target.roman)
                {
                    index
                } else if let Some(found) = session
                    .segments
                    .iter()
                    .position(|segment| segment.input == target.roman)
                {
                    found
                } else {
                    return SessionResult::default();
                };
                let segment = &mut session.segments[index];
                let key = normalized_suggestion_key(&khmer);
                let position = segment
                    .candidates
                    .iter()
                    .position(|text| normalized_suggestion_key(text) == key);
                segment.selected = position.unwrap_or_else(|| {
                    segment.candidates.insert(0, khmer);
                    0
                });
                session.focused = index;
                self.segment_edit_state = None;
                self.selection_touched = true;
                SessionResult {
                    consumed: true,
                    ..SessionResult::default()
                }
            }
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

        // Phrase 0 is one word spanning the whole composition, so the strip shows a single word
        // with no segments: a tap commits it (ADR-0012) and Space commits `candidates[0]`, the
        // saved word, which keeps its ★ through the candidate's personal flag.
        self.segmented_session = None;
        self.segment_tapped = false;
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
    use super::{parse_personal_words_tsv, PersonalWord};
    use crate::ime_session::ImeSession;
    use crate::segment_model::{SegmentedChoice, SegmentedSession};
    use crate::segmented_session::SegmentedRefinement;
    use crate::test_support::{
        segmented_default_session_like_ibus_bridge, segmented_deferred_session_like_ibus_bridge, session, type_ascii,
    };

    const KEY_TAB: u32 = 0xFF09;

    #[test]
    fn parse_personal_words_tsv_tolerates_bad_lines() {
        let words = parse_personal_words_tsv("meyli\tម៉ីលិ\r\n\nbroken line\nsorali\tសុរាលិ\n");
        assert_eq!(
            words,
            vec![
                PersonalWord {
                    roman: "meyli".into(),
                    khmer: "ម៉ីលិ".into()
                },
                PersonalWord {
                    roman: "sorali".into(),
                    khmer: "សុរាលិ".into()
                },
            ]
        );
    }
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
        assert!(
            snapshot.segment_preview.is_empty(),
            "a single saved word is drawn as one plain word, not as a segment"
        );
        assert!(snapshot.candidate_display[0].personal, "the strip's word carries ★");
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

    // ADR-0012 tap-to-commit: a single word has no segments, so the keyboards commit it on tap.
    // A saved word that spans the whole composition is a single word too, even where the decoder
    // would split the roman into several words.
    #[test]
    fn single_personal_word_has_no_segments_and_commits() {
        for (roman, khmer) in [("meyli", "ម៉ីលិ"), ("khnhomtov", "ខ្ញុំទៅ")] {
            let mut session = session();
            session.set_personal_words(words(&[(roman, khmer)]));
            type_ascii(&mut session, roman);

            let snapshot = session.snapshot();
            assert!(snapshot.segment_preview.is_empty(), "{roman}: no segments");
            assert!(!snapshot.segmented_active, "{roman}: no Segmented Session");
            assert_eq!(snapshot.candidates[0], khmer);
            assert!(snapshot.candidate_display[0].personal, "{roman}: ★ stays on the word");
            assert!(snapshot.phrase_candidates[0].personal);
            assert_eq!(phone_space(&mut session).as_deref(), Some(khmer), "{roman}");
        }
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

    #[test]
    fn spell_target_whole_word() {
        let mut session = session();
        type_ascii(&mut session, "meyli");

        let target = session.spell_target().expect("a target while composing");

        assert_eq!(target.segment_index, None);
        assert_eq!(target.roman, "meyli");
        // `meyli` has no segmented strip, so the flat selected candidate is the text.
        let snapshot = session.snapshot();
        assert!(snapshot.segment_preview.is_empty());
        assert_eq!(
            target.initial,
            snapshot.candidates[snapshot.selected_index.unwrap_or(0)]
        );
    }

    #[test]
    fn spell_target_whole_word_reads_the_strip() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");

        let target = session.spell_target().expect("a target while composing");

        assert_eq!(target.segment_index, None);
        assert_eq!(target.roman, "khnhomtov");
        assert_eq!(target.initial, strip_text(&session));
        assert!(!target.initial.is_empty());
    }

    #[test]
    fn spell_target_tapped_segment() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");
        session.focus_segment(1);
        session.process_key_event(KEY_TAB, 0, 0);

        let target = session.spell_target().expect("a target in Segment Edit Mode");

        assert_eq!(target.segment_index, Some(1));
        assert_eq!(target.roman, "tov");
        assert_eq!(target.initial, "ទៅ");
    }

    // On a phone the first tap on a segment only highlights it. ✎ then spells that segment.
    #[test]
    fn spell_target_follows_a_tapped_segment() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");
        session.focus_segment(1);

        let target = session.spell_target().expect("a target while composing");

        assert_eq!(target.segment_index, Some(1));
        assert_eq!(target.roman, "tov");
        assert_eq!(target.initial, "ទៅ");
    }

    #[test]
    fn spell_target_follows_a_tapped_first_segment() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");
        session.focus_segment(1);
        session.focus_segment(0);

        let target = session.spell_target().expect("a target while composing");

        assert_eq!(target.segment_index, Some(0));
        assert_eq!(target.roman, "khnhom");
    }

    #[test]
    fn spell_target_is_whole_again_after_typing() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");
        session.focus_segment(1);
        type_ascii(&mut session, "phsar");

        let target = session.spell_target().expect("a target while composing");

        assert_eq!(target.segment_index, None);
        assert_eq!(target.roman, "khnhomtovphsar");
    }

    #[test]
    fn finish_tapped_segment_keeps_phrase_open() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");
        session.focus_segment(1);
        let target = session.spell_target().expect("a target");
        session.set_personal_words(words(&[("tov", "ទៅៗ")]));

        let result = session.finish_spell(&target, "ទៅៗ");

        assert!(result.consumed);
        assert_eq!(result.commit_text, None);
        let snapshot = session.snapshot();
        assert_eq!(snapshot.raw_preedit, "khnhomtov");
        assert_eq!(snapshot.segment_preview[1].output, "ទៅៗ");
    }

    // The Smart model's segmentation, as `apply_segmented_refinement` installs it. It differs from
    // the Standard decode of the same roman (`khnhom|tov|phsar`).
    fn apply_model_segmentation(session: &mut ImeSession, pairs: &[(&str, &str)]) {
        let raw = session.composition_raw.clone();
        let mut start = 0;
        let segments = pairs
            .iter()
            .map(|(input, output)| {
                let end = start + input.chars().count();
                let choice = SegmentedChoice {
                    input: (*input).to_owned(),
                    start,
                    end,
                    candidates: vec![(*output).to_owned()],
                    selected: 0,
                };
                start = end;
                choice
            })
            .collect();
        let text: String = pairs.iter().map(|(_, output)| *output).collect();
        let refinement = SegmentedRefinement {
            segmented_session: Some(SegmentedSession {
                raw_input: raw.clone(),
                segments,
                focused: 0,
            }),
            candidates: vec![text],
            phrase_candidates: Vec::new(),
        };
        assert!(session.apply_segmented_refinement(&raw, refinement));
    }

    const MODEL_SEGMENTS: [(&str, &str); 3] = [("khnhom", "ខ្ញុំ"), ("tovph", "ទៅផ"), ("sar", "សារ")];

    fn segment_pairs(session: &ImeSession) -> Vec<(String, String)> {
        session
            .snapshot()
            .segment_preview
            .into_iter()
            .map(|segment| (segment.input, segment.output))
            .collect()
    }

    #[test]
    fn saving_a_tapped_segment_keeps_the_model_segmentation() {
        let mut session = segmented_default_session_like_ibus_bridge();
        type_ascii(&mut session, "khnhomtovphsar");
        apply_model_segmentation(&mut session, &MODEL_SEGMENTS);
        session.focus_segment(2);
        let target = session.spell_target().expect("a target");
        assert_eq!((target.segment_index, target.roman.as_str()), (Some(2), "sar"));

        // Save on both phones: the new list first, then the spelled word.
        session.set_personal_words(words(&[("sar", "សារី")]));
        let result = session.finish_spell(&target, "សារី");

        assert!(result.consumed);
        assert_eq!(result.commit_text, None);
        assert_eq!(
            segment_pairs(&session),
            [("khnhom", "ខ្ញុំ"), ("tovph", "ទៅផ"), ("sar", "សារី")]
                .map(|(input, output)| (input.to_owned(), output.to_owned()))
        );
    }

    // If the strip was rebuilt under the target anyway, the word goes to the segment with the
    // target's roman; it never lands in a segment of another roman.
    #[test]
    fn finish_spell_never_writes_into_a_segment_of_another_roman() {
        let mut session = segmented_default_session_like_ibus_bridge();
        type_ascii(&mut session, "khnhomtovphsar");
        apply_model_segmentation(&mut session, &MODEL_SEGMENTS);
        session.focus_segment(2);
        let target = session.spell_target().expect("a target");
        session.recompute_composition_state(); // Standard decode: khnhom|tov|phsar
        let before = segment_pairs(&session);
        assert_eq!(before[2].0, "phsar");

        let result = session.finish_spell(&target, "សារី");

        assert_eq!(result.commit_text, None);
        assert_eq!(segment_pairs(&session), before, "no segment is written");
        assert_eq!(session.composition_raw, "khnhomtovphsar", "the phrase stays open");
    }

    #[test]
    fn finish_spell_finds_the_target_segment_when_it_moved() {
        let mut session = segmented_default_session_like_ibus_bridge();
        type_ascii(&mut session, "khnhomtovphsar");
        session.focus_segment(1);
        let mut target = session.spell_target().expect("a target");
        assert_eq!(target.roman, "tov");
        target.segment_index = Some(2); // stale index

        session.finish_spell(&target, "ទៅៗ");

        let pairs = segment_pairs(&session);
        assert_eq!(pairs[1], ("tov".to_owned(), "ទៅៗ".to_owned()));
        assert_eq!(pairs[2].0, "phsar");
        assert_ne!(pairs[2].1, "ទៅៗ");
    }

    #[test]
    fn finish_whole_commits() {
        let mut session = session();
        type_ascii(&mut session, "meyli");
        let target = session.spell_target().expect("a target");
        session.set_personal_words(words(&[("meyli", "ម៉ីលិ")]));

        let result = session.finish_spell(&target, "ម៉ីលិ");

        assert!(result.consumed);
        assert_eq!(result.commit_text.as_deref(), Some("ម៉ីលិ"));
        assert!(result.history_changed);
        let snapshot = session.snapshot();
        assert!(snapshot.raw_preedit.is_empty());
        assert!(snapshot.candidates.is_empty());
        assert!(!snapshot.segmented_active);
    }

    #[test]
    fn finish_segment_keeps_phrase_open() {
        let mut session = session();
        type_ascii(&mut session, "khnhomtov");
        session.focus_segment(1);
        session.process_key_event(KEY_TAB, 0, 0);
        let target = session.spell_target().expect("a target");
        session.set_personal_words(words(&[("tov", "ទៅៗ")]));

        let result = session.finish_spell(&target, "ទៅៗ");

        assert!(result.consumed);
        assert_eq!(result.commit_text, None);
        let snapshot = session.snapshot();
        assert!(!snapshot.segment_edit_active);
        assert!(snapshot.segmented_active);
        assert_eq!(snapshot.raw_preedit, "khnhomtov");
        assert!(strip_text(&session).ends_with("ទៅៗ"));
        assert_eq!(snapshot.segment_preview[1].output, "ទៅៗ");
    }

    #[test]
    fn no_target_when_idle() {
        let session = session();
        assert_eq!(session.spell_target(), None);
    }
}
