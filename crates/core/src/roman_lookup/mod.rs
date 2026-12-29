use std::collections::{BTreeMap, HashMap, HashSet};
use std::ops::Range;
use std::sync::Arc;

#[cfg(not(all(target_arch = "wasm32", feature = "fetch-data")))]
use std::fs;
#[cfg(not(all(target_arch = "wasm32", feature = "fetch-data")))]
use std::path::Path;

use crate::composer::ComposerTable;
use crate::decoder::{
    DecoderConfig, DecoderManager, DecoderMode, LegacyDecoder, ShadowObservation, WeightedSpanDecoder,
};
use khmerime_config::{normalize_pack_key, LexiconPack};

#[cfg(not(target_arch = "wasm32"))]
#[allow(dead_code)]
mod cache;
mod compiled_io;
#[allow(dead_code)]
mod dictionary_image;
#[allow(dead_code)]
mod dictionary_image_format;
mod legacy_data;
mod next_word;
mod normalization;
mod ranked_lexicon;
mod search_index;
mod transliterator;
mod types;

use compiled_io::{parse_compiled_khpos_stats, parse_compiled_lexicon, parse_compiled_next_word_stats};
#[cfg(not(all(target_arch = "wasm32", feature = "fetch-data")))]
use compiled_io::{parse_csv, parse_tsv};
pub(crate) use dictionary_image::DictionaryImageView;
use normalization::map_next_word_context_token;
use types::*;

pub use next_word::{NEXT_WORD_PAIR_BLOCKLIST, WAYS_TO_START};
pub use types::{AppliedSuggestion, Entry, LexiconError, Result, SharedTransliteratorData, Transliterator};

pub(crate) use legacy_data::RankedEntryView;
pub(crate) use normalization::{char_ngrams, is_exact_match_only, normalize, roman_search_variants};
pub(crate) use types::{LegacyData, RankedLexicon, RankedLexiconEntry};

#[cfg(not(target_arch = "wasm32"))]
pub(crate) type StageTimer = std::time::Instant;

#[cfg(target_arch = "wasm32")]
pub(crate) type StageTimer = f64;

#[cfg(not(target_arch = "wasm32"))]
pub(crate) fn start_stage_timer() -> StageTimer {
    std::time::Instant::now()
}

#[cfg(target_arch = "wasm32")]
pub(crate) fn start_stage_timer() -> StageTimer {
    js_sys::Date::now()
}

#[cfg(not(target_arch = "wasm32"))]
pub(crate) fn elapsed_stage_ms(started_at: StageTimer) -> f64 {
    started_at.elapsed().as_secs_f64() * 1000.0
}

#[cfg(target_arch = "wasm32")]
pub(crate) fn elapsed_stage_ms(started_at: StageTimer) -> f64 {
    (js_sys::Date::now() - started_at).max(0.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    const DEFAULT_DATA_CSV: &str = include_str!("../../../../data/roman_lookup.csv");

    fn compile_test_lexicon(entries: &[(&str, &str)]) -> Vec<u8> {
        let mut bytes = Vec::new();
        bytes.extend_from_slice(COMPILED_MAGIC);
        bytes.extend_from_slice(&(entries.len() as u32).to_le_bytes());
        for (roman, target) in entries {
            bytes.extend_from_slice(roman.as_bytes());
            bytes.push(0);
            bytes.extend_from_slice(target.as_bytes());
            bytes.push(0);
            bytes.extend_from_slice(&1u32.to_le_bytes());
            bytes.extend_from_slice(b"km");
            bytes.push(0);
        }
        bytes
    }

    fn test_next_word_stats(unigrams: &[(&str, u32)], bigrams: &[(&str, &str, u32)]) -> NextWordStats {
        let unigram_map = unigrams
            .iter()
            .map(|(word, count)| ((*word).to_owned(), *count))
            .collect::<HashMap<_, _>>();
        let mut ranked_unigrams = unigram_map
            .iter()
            .map(|(word, count)| (word.clone(), *count))
            .collect::<Vec<_>>();
        ranked_unigrams.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(&right.0)));

        let mut bigram_map = HashMap::<String, Vec<(String, u32)>>::new();
        for (left, right, count) in bigrams {
            bigram_map
                .entry((*left).to_owned())
                .or_default()
                .push(((*right).to_owned(), *count));
        }
        for rows in bigram_map.values_mut() {
            rows.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(&right.0)));
        }

        NextWordStats {
            unigrams: unigram_map,
            bigrams: bigram_map,
            ranked_unigrams,
        }
    }

    fn transliterator_with_next_word(entries: &[(&str, &str)], next_word: NextWordStats) -> Transliterator {
        let entries = entries
            .iter()
            .map(|(roman, target)| Entry {
                roman: (*roman).to_owned(),
                target: (*target).to_owned(),
                frequency: 1,
                frequency_lang: "km".to_owned(),
            })
            .collect::<Vec<_>>();
        let legacy = Arc::new(LegacyData::from_entries_with_stats(
            entries,
            CorpusStats::default(),
            next_word,
        ));
        let composer = ComposerTable::from_entries(legacy.entries());
        let config = DecoderConfig::default();
        let decoder = DecoderManager::new(
            composer,
            LegacyDecoder::new(Arc::clone(&legacy), config.max_suggestions),
            (config.mode != crate::decoder::DecoderMode::Legacy)
                .then(|| WeightedSpanDecoder::new(Arc::clone(&legacy), config.clone())),
            config,
        );
        Transliterator { legacy, decoder }
    }

    #[test]
    fn kanhjob_is_the_package_and_kanhjork_the_glass() {
        let t = Transliterator::from_default_data().unwrap();
        for (roman, first) in [("kanhjob", "កញ្ចប់"), ("kanhjork", "កញ្ចក់")] {
            assert_eq!(
                t.suggest(roman, &Default::default()).first().map(String::as_str),
                Some(first),
                "{roman}"
            );
        }
    }

    #[test]
    fn both_words_for_yes_come_second_to_their_everyday_homophones() {
        let t = Transliterator::from_default_data().unwrap();
        for (roman, top) in [("bat", ["បាត់", "បាទ"]), ("chas", ["ចាស់", "ចាស"])] {
            assert_eq!(t.suggest(roman, &Default::default())[..2], top, "{roman}");
        }
    }

    #[test]
    fn next_word_predictions_keep_only_lexicon_words_in_count_order() {
        let t = transliterator_with_next_word(
            &[("khnhom", "ខ្ញុំ"), ("tov", "ទៅ"), ("chong", "ចង់")],
            test_next_word_stats(
                &[("ខ្ញុំ", 9), ("ទៅ", 5), ("ចង់", 4), ("បាន", 99)],
                &[("ខ្ញុំ", "ចង់", 7), ("ខ្ញុំ", "ទៅ", 3), ("ខ្ញុំ", "xyz", 50)],
            ),
        );
        assert_eq!(t.next_word_predictions("ខ្ញុំ"), vec!["ចង់", "ទៅ"]);
    }

    #[test]
    fn next_word_predictions_never_backfill_unigrams() {
        let t = transliterator_with_next_word(&[("ban", "បាន")], test_next_word_stats(&[("បាន", 99)], &[]));
        assert!(t.next_word_predictions("ខ្ញុំ").is_empty());
    }

    #[test]
    fn next_word_predictions_drop_blocklisted_pairs() {
        let t = transliterator_with_next_word(
            &[("mean", "មាន"), ("vi", "វី"), ("luy", "លុយ")],
            test_next_word_stats(&[("មាន", 9)], &[("មាន", "វី", 9), ("មាន", "លុយ", 2)]),
        );
        assert_eq!(t.next_word_predictions("មាន"), vec!["លុយ"]);
    }

    #[test]
    fn blocklisted_owner_pairs_never_show() {
        let t = transliterator_with_next_word(
            &[("kar", "ការ"), ("tou", "ទូ"), ("pear", "ពារ")],
            test_next_word_stats(&[("ការ", 9)], &[("ការ", "ទូ", 9), ("ការ", "ពារ", 2)]),
        );
        assert_eq!(t.next_word_predictions("ការ"), vec!["ពារ"]);
        for pair in [("ជា", "តា"), ("ការ", "ទូ"), ("ទី", "ទី")] {
            assert!(NEXT_WORD_PAIR_BLOCKLIST.contains(&pair), "{pair:?} missing");
        }
    }

    #[test]
    fn next_word_predictions_return_at_most_fifteen() {
        let targets = (0..20u32)
            .map(|index| (format!("w{index}"), format!("ក{}", "ា".repeat(index as usize + 1))))
            .collect::<Vec<_>>();
        let entries = targets
            .iter()
            .map(|(roman, target)| (roman.as_str(), target.as_str()))
            .collect::<Vec<_>>();
        let bigrams = targets
            .iter()
            .enumerate()
            .map(|(index, (_, target))| ("ខ្ញុំ", target.as_str(), 100 - index as u32))
            .collect::<Vec<_>>();
        let t = transliterator_with_next_word(&entries, test_next_word_stats(&[("ខ្ញុំ", 9)], &bigrams));
        let predictions = t.next_word_predictions("ខ្ញុំ");
        assert_eq!(predictions.len(), 15);
        assert_eq!(predictions[0], targets[0].1);
    }

    #[test]
    fn next_word_predictions_map_the_context_token() {
        let t = transliterator_with_next_word(&[("tov", "ទៅ")], test_next_word_stats(&[], &[("<num>", "ទៅ", 4)]));
        assert_eq!(t.next_word_predictions("១២៣"), vec!["ទៅ"]);
    }

    #[test]
    fn has_next_word_context_follows_the_mapped_key() {
        let t = transliterator_with_next_word(
            &[("tov", "ទៅ")],
            test_next_word_stats(&[], &[("ខ្ញុំ", "ទៅ", 4), ("<num>", "ទៅ", 1)]),
        );
        assert!(t.has_next_word_context("ខ្ញុំ"));
        assert!(t.has_next_word_context("42"));
        assert!(!t.has_next_word_context("មាន"));
    }

    #[test]
    fn next_word_contexts_by_frequency_orders_by_unigram_count() {
        let t = transliterator_with_next_word(
            &[("tov", "ទៅ")],
            test_next_word_stats(
                &[("ខ្ញុំ", 9), ("មាន", 20), ("<s>", 500), ("<num>", 300), ("<oth>", 200)],
                &[
                    ("<s>", "ខ្ញុំ", 5),
                    ("<num>", "ទៅ", 5),
                    ("<oth>", "ទៅ", 5),
                    ("ខ្ញុំ", "ទៅ", 3),
                    ("មាន", "ទៅ", 2),
                ],
            ),
        );
        assert_eq!(t.next_word_contexts_by_frequency(10), vec!["មាន", "ខ្ញុំ"]);
        assert_eq!(t.next_word_contexts_by_frequency(1), vec!["មាន"]);
    }

    #[test]
    fn word_pair_fixture_builds_predictions_from_the_listed_pairs() {
        let t = Transliterator::from_tsv_str_with_word_pairs(
            "khnhom\tខ្ញុំ\ntov\tទៅ\n",
            &[("ខ្ញុំ", "ទៅ", 4), ("ខ្ញុំ", "xyz", 9)],
            DecoderConfig::default(),
        )
        .unwrap();
        assert_eq!(t.next_word_predictions("ខ្ញុំ"), vec!["ទៅ"]);
        assert_eq!(t.next_word_contexts_by_frequency(5), vec!["ខ្ញុំ"]);
    }

    #[test]
    fn ways_to_start_are_lexicon_words() {
        let t = Transliterator::from_default_data().unwrap();
        for word in WAYS_TO_START {
            assert!(t.has_lexicon_target(word), "{word}");
        }
    }

    #[test]
    fn loads_embedded_data() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let primary_entries = parse_csv(DEFAULT_DATA_CSV).unwrap().len();
        assert!(transliterator.entries().len() >= primary_entries);
        assert!(transliterator
            .entries()
            .iter()
            .any(|entry| entry.roman == "jea" && entry.target == "ជា"));
        assert!(transliterator
            .entries()
            .iter()
            .any(|entry| entry.roman == "tthver" && entry.target == "ធ្វើ"));
        assert!(transliterator
            .entries()
            .iter()
            .any(|entry| entry.roman == "quality" && entry.target == "គុណភាព"));
    }

    #[test]
    fn compiled_lexicon_matches_csv_source() {
        let compiled_entries = parse_compiled_lexicon(DEFAULT_COMPILED_DATA).unwrap();
        let primary_entries = parse_csv(DEFAULT_DATA_CSV).unwrap();
        assert!(compiled_entries.len() >= primary_entries.len());
        assert_eq!(&compiled_entries[..primary_entries.len()], primary_entries.as_slice());
        assert!(compiled_entries
            .iter()
            .any(|entry| entry.roman == "quality" && entry.target == "គុណភាព"));
    }

    #[test]
    fn dictionary_image_matches_ranked_retrieval_indexes() {
        let compiled_entries = parse_compiled_lexicon(DEFAULT_COMPILED_DATA).unwrap();
        // Use the real corpus stats the image was built from so boundary tags match.
        let corpus_stats = parse_compiled_khpos_stats(DEFAULT_COMPILED_KHPOS_STATS).unwrap();
        let ranked = RankedLexicon::from_entries(&compiled_entries, corpus_stats);
        let image = dictionary_image::DictionaryImageView::parse(DEFAULT_DICTIONARY_IMAGE).unwrap();

        assert_eq!(image.entry_count(), ranked.entries.len());
        assert_eq!(image.exact_key_count(), ranked.exact_index.len());
        assert_eq!(image.alias_key_count(), ranked.alias_index.len());
        assert_eq!(image.gram_key_count(), ranked.gram_index.len());

        for (entry_id, expected) in ranked.entries.iter().enumerate() {
            let actual = image.entry(entry_id as u32).unwrap();
            assert_eq!(actual.target().unwrap(), expected.target.as_str());
            assert_eq!(actual.canonical_roman().unwrap(), expected.canonical_roman.as_str());
            assert_eq!(actual.normalized_key().unwrap(), expected.normalized_key.as_str());
            assert_eq!(actual.frequency().unwrap(), expected.frequency);
            assert_eq!(actual.frequency_lang().unwrap(), expected.frequency_lang.as_str());
            assert_eq!(
                actual.first_tag().unwrap(),
                expected.first_tag.as_deref(),
                "first_tag mismatch entry {entry_id} target={:?}",
                expected.target
            );
            assert_eq!(
                actual.last_tag().unwrap(),
                expected.last_tag.as_deref(),
                "last_tag mismatch entry {entry_id} target={:?}",
                expected.target
            );
            // The image must reproduce the entry's alias_keys exactly, so score_forms
            // is identical whether the ranked table is heap- or image-backed.
            let actual_alias_keys = image.entry_alias_keys(entry_id as u32).unwrap();
            assert_eq!(
                actual_alias_keys,
                expected.alias_keys.iter().map(String::as_str).collect::<Vec<_>>(),
                "entry alias_keys mismatch for entry {entry_id}"
            );
        }

        for (key, expected) in &ranked.exact_index {
            let actual = image
                .exact_postings(key)
                .unwrap()
                .map(Iterator::collect::<Vec<_>>)
                .unwrap_or_default();
            let expected = expected.iter().map(|id| *id as u32).collect::<Vec<_>>();
            assert_eq!(actual, expected, "exact postings mismatch for {key}");
        }

        for (key, expected) in &ranked.alias_index {
            let actual = image
                .alias_postings(key)
                .unwrap()
                .map(Iterator::collect::<Vec<_>>)
                .unwrap_or_default();
            let expected = expected.iter().map(|id| *id as u32).collect::<Vec<_>>();
            assert_eq!(actual, expected, "alias postings mismatch for {key}");
        }

        for (key, expected) in &ranked.gram_index {
            let actual = image
                .gram_postings(key)
                .unwrap()
                .map(Iterator::collect::<Vec<_>>)
                .unwrap_or_default();
            let expected = expected.iter().map(|id| *id as u32).collect::<Vec<_>>();
            assert_eq!(actual, expected, "gram postings mismatch for {key}");
        }
    }

    #[test]
    fn dictionary_image_matches_ranked_ngram_counts() {
        let compiled_entries = parse_compiled_lexicon(DEFAULT_COMPILED_DATA).unwrap();
        // Use the real corpus stats the image was built from, not default/empty
        // corpus data, so this validates the production sections.
        let corpus_stats = parse_compiled_khpos_stats(DEFAULT_COMPILED_KHPOS_STATS).unwrap();
        let ranked = RankedLexicon::from_entries(&compiled_entries, corpus_stats);
        let image = dictionary_image::DictionaryImageView::parse(DEFAULT_DICTIONARY_IMAGE).unwrap();

        assert_string_count_section("word unigrams", &ranked.word_unigrams, |key| {
            image.word_unigram_count(key).unwrap()
        });
        assert_bigram_count_section("word bigrams", &ranked.word_bigrams, |left, right| {
            image.word_bigram_count(left, right).unwrap()
        });
        assert_string_count_section("corpus word unigrams", &ranked.corpus_word_unigrams, |key| {
            image.corpus_word_unigram_count(key).unwrap()
        });
        assert_bigram_count_section("corpus word bigrams", &ranked.corpus_word_bigrams, |left, right| {
            image.corpus_word_bigram_count(left, right).unwrap()
        });
        assert_string_count_section("corpus surface unigrams", &ranked.corpus_surface_unigrams, |key| {
            image.corpus_surface_unigram_count(key).unwrap()
        });
        assert_string_count_section("tag unigrams", &ranked.tag_unigrams, |key| {
            image.tag_unigram_count(key).unwrap()
        });
        assert_bigram_count_section("tag bigrams", &ranked.tag_bigrams, |left, right| {
            image.tag_bigram_count(left, right).unwrap()
        });

        assert_eq!(image.word_unigram_count("__khmerime_missing_word__").unwrap(), 0);
        assert_eq!(
            image
                .word_bigram_count("__khmerime_missing_left__", "__khmerime_missing_right__")
                .unwrap(),
            0
        );
    }

    fn assert_string_count_section<F>(label: &str, expected: &HashMap<String, u32>, lookup: F)
    where
        F: Fn(&str) -> u32,
    {
        for (key, count) in expected {
            assert_eq!(lookup(key), *count, "{label} mismatch for {key}");
        }
    }

    fn assert_bigram_count_section<F>(label: &str, expected: &HashMap<(String, String), u32>, lookup: F)
    where
        F: Fn(&str, &str) -> u32,
    {
        for ((left, right), count) in expected {
            assert_eq!(lookup(left, right), *count, "{label} mismatch for ({left}, {right})");
        }
    }

    #[test]
    fn dictionary_image_matches_legacy_lookup_surfaces() {
        let compiled_entries = parse_compiled_lexicon(DEFAULT_COMPILED_DATA).unwrap();
        let corpus_stats = parse_compiled_khpos_stats(DEFAULT_COMPILED_KHPOS_STATS).unwrap();
        let next_word = parse_compiled_next_word_stats(DEFAULT_COMPILED_NEXT_WORD_STATS).unwrap();
        let heap = LegacyData::from_entries_with_stats(compiled_entries, corpus_stats, next_word);
        let image = dictionary_image::DictionaryImageView::parse(DEFAULT_DICTIONARY_IMAGE).unwrap();

        assert_eq!(image.legacy_roman_key_count(), heap.by_roman.len());
        assert_eq!(image.legacy_normalized_key_count(), heap.by_normalized.len());
        assert_eq!(image.legacy_target_key_count(), heap.by_target.len());
        assert_eq!(image.legacy_prefix_key_count(), heap.roman_prefix_index.len());

        for (key, expected) in &heap.by_roman {
            let actual = image
                .legacy_roman_targets(key)
                .unwrap()
                .map(|values| values.into_iter().map(str::to_owned).collect::<Vec<_>>())
                .unwrap_or_default();
            assert_eq!(actual, *expected, "legacy by_roman mismatch for {key}");
        }
        for (key, expected) in &heap.by_normalized {
            let actual = image
                .legacy_normalized_targets(key)
                .unwrap()
                .map(|values| values.into_iter().map(str::to_owned).collect::<Vec<_>>())
                .unwrap_or_default();
            assert_eq!(actual, *expected, "legacy by_normalized mismatch for {key}");
        }
        for (key, expected) in &heap.by_target {
            let actual = image
                .legacy_target_romans(key)
                .unwrap()
                .map(|values| values.into_iter().map(str::to_owned).collect::<Vec<_>>())
                .unwrap_or_default();
            assert_eq!(actual, *expected, "legacy by_target mismatch for {key}");
        }
        for (key, expected) in &heap.roman_prefix_index {
            let actual = image
                .legacy_prefix_romans(key)
                .unwrap()
                .map(|values| values.into_iter().map(str::to_owned).collect::<Vec<_>>())
                .unwrap_or_default();
            assert_eq!(actual, *expected, "legacy prefix mismatch for {key}");
        }
        for (target, expected) in &heap.target_frequency {
            assert_eq!(
                image.legacy_target_frequency(target).unwrap().unwrap_or(1),
                *expected,
                "legacy target_frequency mismatch for {target}"
            );
        }
    }

    #[test]
    fn default_shared_data_uses_dictionary_image_for_ranked_exact_and_alias_lookup() {
        let shared = Transliterator::from_default_shared_data().unwrap();
        assert!(shared.legacy.dictionary_image.is_some());
        assert!(shared.legacy.ranked.exact_index.is_empty());
        assert!(shared.legacy.ranked.alias_index.is_empty());
        assert!(shared.legacy.ranked.gram_index.is_empty());
        assert!(shared.legacy.by_roman.is_empty());
        assert!(shared.legacy.by_normalized.is_empty());
        assert!(shared.legacy.by_target.is_empty());
        assert!(shared.legacy.target_frequency.is_empty());
        assert!(shared.legacy.roman_normalized.is_empty());
        assert!(shared.legacy.roman_prefix_index.is_empty());
        assert!(shared.legacy.ranked.word_unigrams.is_empty());
        assert!(shared.legacy.ranked.word_bigrams.is_empty());
        assert!(shared.legacy.ranked.corpus_word_unigrams.is_empty());
        assert!(shared.legacy.ranked.corpus_word_bigrams.is_empty());
        assert!(shared.legacy.ranked.corpus_surface_unigrams.is_empty());
        assert!(shared.legacy.ranked.tag_unigrams.is_empty());
        assert!(shared.legacy.ranked.tag_bigrams.is_empty());

        let transliterator = Transliterator::from_shared_data_with_config(
            &shared,
            DecoderConfig::default().with_mode(DecoderMode::Wfst),
        );
        let history = HashMap::new();
        assert_eq!(
            transliterator
                .suggest("khnhomttov", &history)
                .first()
                .map(String::as_str),
            Some("ខ្ញុំទៅ")
        );
        assert!(transliterator
            .suggest("kit", &history)
            .iter()
            .any(|candidate| candidate == "គិត"));
    }

    #[test]
    fn default_shared_data_uses_dictionary_image_for_composer_table() {
        let shared = Transliterator::from_default_shared_data().unwrap();
        assert!(shared.composer.is_image_backed_for_tests());

        let heap = ComposerTable::from_entries(shared.legacy.entries());
        for input in [
            "khnhomttov",
            "meannekbongtte",
            "sakampheapttenglay",
            "knhhomttovsalarien",
            "khomtaekitmnakaeng",
        ] {
            assert_eq!(shared.composer.analyze(input), heap.analyze(input), "{input}");
        }
    }

    #[test]
    fn default_phase_a_uses_dictionary_image_for_legacy_lookup_maps() {
        let transliterator = Transliterator::from_default_phase_a_data(DecoderConfig::legacy()).unwrap();
        assert!(transliterator.legacy.dictionary_image.is_some());
        assert!(transliterator.legacy.by_roman.is_empty());
        assert!(transliterator.legacy.by_normalized.is_empty());
        assert!(transliterator.legacy.by_target.is_empty());
        assert!(transliterator.legacy.target_frequency.is_empty());
        assert!(transliterator.legacy.roman_normalized.is_empty());
        assert!(transliterator.legacy.roman_prefix_index.is_empty());

        let suggestions = transliterator.suggest("jea", &HashMap::new());
        assert_eq!(suggestions.first().map(String::as_str), Some("ជា"));
    }

    #[test]
    fn default_dictionary_image_preserves_public_transliterator_outputs() {
        let entries = parse_compiled_lexicon(DEFAULT_COMPILED_DATA).unwrap();
        let corpus_stats = parse_compiled_khpos_stats(DEFAULT_COMPILED_KHPOS_STATS).unwrap();
        let next_word = parse_compiled_next_word_stats(DEFAULT_COMPILED_NEXT_WORD_STATS).unwrap();
        let heap_legacy = Arc::new(LegacyData::from_entries_with_stats(entries, corpus_stats, next_word));
        let heap_shared = SharedTransliteratorData {
            legacy: Arc::clone(&heap_legacy),
            composer: Arc::new(ComposerTable::from_entries(heap_legacy.entries())),
        };
        let image_shared = Transliterator::from_default_shared_data().unwrap();
        let heap = Transliterator::from_shared_data_with_config(&heap_shared, DecoderConfig::default());
        let image = Transliterator::from_shared_data_with_config(&image_shared, DecoderConfig::default());
        let history = HashMap::new();

        for input in [
            "jea",
            "tver",
            "khnhomttov",
            "meannekbongtte",
            "quality",
            "leonhard",
            "b_eh",
        ] {
            assert_eq!(image.suggest(input, &history), heap.suggest(input, &history), "{input}");
            assert_eq!(
                image.exact_match_targets(input),
                heap.exact_match_targets(input),
                "{input}"
            );
        }
        assert_eq!(
            image.exact_match_roman_variants("jea", "ជា"),
            heap.exact_match_roman_variants("jea", "ជា")
        );
        assert_eq!(
            image.best_prefix_consumption("cheamnouslaor", "ជា"),
            heap.best_prefix_consumption("cheamnouslaor", "ជា")
        );
    }

    #[test]
    fn loads_embedded_khpos_stats() {
        if std::env::var("KHMERIME_SKIP_KHPOS_TESTS").as_deref() == Ok("1") {
            return;
        }
        let stats = parse_compiled_khpos_stats(DEFAULT_COMPILED_KHPOS_STATS).unwrap();
        assert!(stats.word_unigrams.get("ខ្ញុំ").copied().unwrap_or(0) > 0);
        assert!(stats.surface_unigrams.get("ខ្ញុំ").copied().unwrap_or(0) > 0);
        assert!(stats.surface_unigrams.get("ខ្ញុំទៅ").copied().unwrap_or(0) > 0);
        assert!(
            stats
                .word_bigrams
                .get(&(String::from("ខ្ញុំ"), String::from("ទៅ")))
                .copied()
                .unwrap_or(0)
                > 0
        );
        assert_eq!(stats.dominant_tag("ខ្ញុំ"), Some("PRO"));
        assert!(stats
            .dominant_word_tags
            .get("ខ្ញុំ")
            .map(|entry| entry.support > 0)
            .unwrap_or(false));
    }

    #[test]
    fn ranked_lexicon_assigns_boundary_tags_for_phrase_entries() {
        let stats = parse_compiled_khpos_stats(DEFAULT_COMPILED_KHPOS_STATS).unwrap();
        let ranked = RankedLexicon::from_entries(
            &[
                Entry {
                    roman: "khnhom".to_owned(),
                    target: "ខ្ញុំ".to_owned(),
                    frequency: 1,
                    frequency_lang: "km".to_owned(),
                },
                Entry {
                    roman: "khnhomttov".to_owned(),
                    target: "ខ្ញុំ ទៅ".to_owned(),
                    frequency: 1,
                    frequency_lang: "km".to_owned(),
                },
            ],
            stats.clone(),
        );

        let single = ranked.entries.iter().find(|entry| entry.target == "ខ្ញុំ").unwrap();
        assert_eq!(single.first_tag.as_deref(), stats.dominant_tag("ខ្ញុំ"));
        assert_eq!(single.last_tag.as_deref(), stats.dominant_tag("ខ្ញុំ"));

        let phrase = ranked.entries.iter().find(|entry| entry.target == "ខ្ញុំ ទៅ").unwrap();
        assert_eq!(phrase.first_tag.as_deref(), stats.dominant_tag("ខ្ញុំ"));
        assert_eq!(phrase.last_tag.as_deref(), stats.dominant_tag("ទៅ"));
    }

    #[test]
    fn reproduces_expected_suggestions() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let jea = transliterator.suggest("jea", &HashMap::new());
        assert_eq!(jea.first().map(String::as_str), Some("ជា"));
        assert_eq!(
            jea.iter().take(5).map(String::as_str).collect::<Vec<_>>(),
            vec!["ជា", "ជះ", "ជាវ", "ជាម", "ជាយ"]
        );
        assert_eq!(jea.last().map(String::as_str), Some("jea"));

        let tver = transliterator.suggest("tver", &HashMap::new());
        assert!(tver.iter().any(|candidate| candidate == "ធ្វើ"));
        assert!(!tver.is_empty());
        assert_eq!(tver.last().map(String::as_str), Some("tver"));
    }

    #[test]
    fn learned_history_reorders_candidates() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let mut history = HashMap::new();
        history.insert("ទេ".to_owned(), 5);
        history.insert("តែ".to_owned(), 1);
        let suggestions = transliterator.suggest("te", &history);
        assert_eq!(suggestions.first().map(String::as_str), Some("ទេ"));
        assert_eq!(suggestions.get(1).map(String::as_str), Some("តែ"));
        assert!(suggestions.iter().any(|candidate| candidate == "តើ"));
        assert_eq!(suggestions.last().map(String::as_str), Some("te"));
    }

    #[test]
    fn lexicon_packs_overlay_exact_matches_before_base_lexicon() {
        let transliterator = Transliterator::from_tsv_str("komputer\tកុំព្យូទ័រ\n").unwrap();
        let personal = khmerime_config::LexiconPack {
            id: "personal".to_owned(),
            version: "1".to_owned(),
            entries: HashMap::from([("komputer".to_owned(), vec!["កំព្យូទ័រខ្ញុំ".to_owned()])]),
        };
        let tech_terms = khmerime_config::LexiconPack {
            id: "tech-terms".to_owned(),
            version: "1".to_owned(),
            entries: HashMap::from([("komputer".to_owned(), vec!["កំព្យូទ័របច្ចេកទេស".to_owned()])]),
        };

        let suggestions =
            transliterator.suggest_with_lexicon_packs("Kom-Puter", &HashMap::new(), &[personal, tech_terms]);

        assert_eq!(
            suggestions.iter().take(3).map(String::as_str).collect::<Vec<_>>(),
            vec!["កំព្យូទ័រខ្ញុំ", "កំព្យូទ័របច្ចេកទេស", "កុំព្យូទ័រ"]
        );
    }

    #[test]
    fn default_data_includes_google_secondary_source_entries() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let suggestions = transliterator.suggest("quality", &HashMap::new());
        assert!(suggestions.iter().any(|candidate| candidate == "គុណភាព"));
        assert_eq!(suggestions.last().map(String::as_str), Some("quality"));
    }

    #[test]
    fn english_words_are_suggested_only_when_typed_exactly() {
        for mode in [crate::decoder::DecoderMode::Legacy, crate::decoder::DecoderMode::Wfst] {
            let transliterator =
                Transliterator::from_default_data_with_config(DecoderConfig::default().with_mode(mode)).unwrap();
            let suggests = |input: &str, target: &str| {
                transliterator
                    .suggest(input, &HashMap::new())
                    .iter()
                    .any(|candidate| candidate == target)
            };

            for (english, target) in [("broke", "ខូច"), ("extra", "បន្ថែម"), ("quality", "គុណភាព")]
            {
                assert!(suggests(english, target), "{mode:?}: {english}");
            }
            for (near_miss, target) in [
                ("brok", "ខូច"),
                ("brokee", "ខូច"),
                ("brorke", "ខូច"),
                ("extr", "បន្ថែម"),
                ("qualit", "គុណភាព"),
                ("qualitty", "គុណភាព"),
            ] {
                assert!(!suggests(near_miss, target), "{mode:?}: {near_miss}");
            }
        }
    }

    #[test]
    fn unknown_roman_query_still_offers_raw_literal() {
        let fixture = "jea\tជា\n";
        let transliterator = Transliterator::from_tsv_str(fixture).unwrap();
        let suggestions = transliterator.suggest("leonhard", &HashMap::new());
        assert_eq!(suggestions.last().map(String::as_str), Some("leonhard"));
    }

    #[test]
    fn period_suggestions_include_khmer_and_latin_punctuation_alternatives() {
        let transliterator = Transliterator::from_default_data().unwrap();
        assert_eq!(
            transliterator.suggest(".", &HashMap::new()),
            vec![
                "។".to_owned(),
                "៕".to_owned(),
                ".".to_owned(),
                "?".to_owned(),
                "!".to_owned(),
                "…".to_owned(),
            ]
        );
    }

    #[test]
    fn shadow_mode_preserves_legacy_output() {
        let legacy = Transliterator::from_default_data().unwrap();
        let shadow = Transliterator::from_default_data_with_config(
            DecoderConfig::default()
                .with_mode(crate::decoder::DecoderMode::Shadow)
                .with_shadow_log(false),
        )
        .unwrap();

        assert_eq!(
            shadow.suggest("jea", &HashMap::new()),
            legacy.suggest("jea", &HashMap::new())
        );
    }

    #[test]
    fn supports_top_row_keycap_suggestions() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let history = HashMap::new();
        let expectations = [
            // Unshifted digits → Khmer digits
            ("1", "១"),
            ("2", "២"),
            ("3", "៣"),
            ("4", "៤"),
            ("5", "៥"),
            ("6", "៦"),
            ("7", "៧"),
            ("8", "៨"),
            ("9", "៩"),
            ("0", "០"),
            // US keyboard Shift+digit (NiDA-compatible)
            ("!", "!"),
            ("@", "ៗ"),
            ("#", "\u{17CA}"),
            ("$", "៛"),
            ("%", "័"),
            ("^", "៌"),
            ("&", "៍"),
            ("*", "៏"),
            ("(", "\u{17CE}"),
            (")", "\u{17D1}"),
            // OEM key legacy entries
            ("\"", "ៗ"),
            ("'", "័"),
            ("=", "៌"),
            ("~", ")"),
        ];

        for (input, expected) in expectations {
            assert_eq!(
                transliterator.suggest(input, &history),
                vec![expected.to_owned()],
                "keycap suggestion mismatch for key {input:?}"
            );
        }
    }

    #[test]
    fn maps_multi_digit_queries_to_khmer_digits() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let history = HashMap::new();
        assert_eq!(transliterator.suggest("21212", &history), vec!["២១២១២".to_owned()]);
        assert_eq!(transliterator.suggest("09876", &history), vec!["០៩៨៧៦".to_owned()]);
    }

    #[test]
    fn phase_a_compiled_lexicon_produces_legacy_suggestions() {
        let compiled = compile_test_lexicon(&[("jea", "ជា"), ("jeat", "ជាត"), ("jeam", "ជាម")]);
        let transliterator = Transliterator::from_compiled_lexicon_bytes(&compiled, DecoderConfig::default()).unwrap();
        let suggestions = transliterator.suggest("jea", &HashMap::new());
        assert!(!suggestions.is_empty());
        assert_eq!(suggestions[0], "ជា");
    }

    #[test]
    fn normalize_preserves_underscore_for_disambiguation() {
        assert_eq!(normalize("b_eh"), "b_eh");
        assert_eq!(normalize("B_EH"), "b_eh");
    }

    #[test]
    fn token_bounds_supports_keycap_sequences() {
        assert_eq!(Transliterator::token_bounds("21212", 5, false), 0..5);
        assert_eq!(Transliterator::token_bounds("bong 21212", 10, false), 5..10);
        assert_eq!(Transliterator::token_bounds("bong!", 5, false), 4..5);
        assert_eq!(Transliterator::token_bounds("bong 2", 6, false), 5..6);
    }

    #[test]
    fn token_bounds_treats_underscore_as_part_of_roman_token() {
        assert_eq!(Transliterator::token_bounds("b_eh", 4, false), 0..4);
        assert_eq!(Transliterator::token_bounds("foo b_eh", 8, false), 4..8);
    }

    #[test]
    fn suggest_distinguishes_entries_with_underscore() {
        let fixture = "beh\tបេះ\nb_eh\tប៊ិះ\n";
        let transliterator = Transliterator::from_tsv_str(fixture).unwrap();
        let history = HashMap::new();
        assert_eq!(
            transliterator.suggest("b_eh", &history).first().map(String::as_str),
            Some("ប៊ិះ")
        );
    }

    #[test]
    fn exact_match_targets_only_return_exact_roman_mappings() {
        let fixture = "barko\tបាកូ\nbark\tប៉ប្រោក\n";
        let transliterator = Transliterator::from_tsv_str(fixture).unwrap();
        assert_eq!(transliterator.exact_match_targets("barko"), vec!["បាកូ".to_owned()]);
        assert_eq!(transliterator.exact_match_targets("BARK"), vec!["ប៉ប្រោក".to_owned()]);
    }

    #[test]
    fn default_lexicon_stabilizes_mdongmkal() {
        let transliterator = Transliterator::from_default_data().unwrap();

        assert_eq!(
            transliterator.exact_match_targets("mdongmkal"),
            vec!["ម្ដងម្កាល".to_owned()]
        );
        assert_eq!(
            transliterator
                .suggest("mdongmkal", &HashMap::new())
                .first()
                .map(String::as_str),
            Some("ម្ដងម្កាល")
        );
    }

    #[test]
    fn exact_match_roman_variants_for_target_include_aliases() {
        let fixture = "jea\tជា\nchea\tជា\njear\tជារ\n";
        let transliterator = Transliterator::from_tsv_str(fixture).unwrap();
        assert_eq!(
            transliterator.exact_match_roman_variants("jea", "ជា"),
            vec!["jea".to_owned(), "chea".to_owned()]
        );
    }

    #[test]
    fn best_prefix_consumption_prefers_longest_matching_target_roman() {
        let transliterator = Transliterator::from_default_data().unwrap();
        assert_eq!(
            transliterator.best_prefix_consumption("cheamnouslaor", "ជា").as_deref(),
            Some("chea")
        );
    }

    #[test]
    fn shadow_observation_exposes_bounded_decoder_results() {
        let transliterator = Transliterator::from_default_data_with_config(
            DecoderConfig::default().with_mode(crate::decoder::DecoderMode::Shadow),
        )
        .unwrap();

        let observation = transliterator.shadow_observation("jea", &HashMap::new());
        assert_ne!(observation.mismatch, crate::decoder::ShadowMismatch::WfstUnavailable);
        assert_eq!(observation.wfst_top.as_deref(), Some("ជា"));
    }

    #[test]
    fn replaces_current_token_like_the_editor() {
        let applied = Transliterator::apply_suggestion("jea ", 4, "ជា", true);
        assert_eq!(
            applied,
            AppliedSuggestion {
                text: "ជា".to_owned(),
                caret: 2,
            }
        );
    }

    #[test]
    fn composes_exact_phrase_chunks_before_fuzzy_whole_token_matches() {
        let transliterator = Transliterator::from_default_data().unwrap();
        let suggestions = transliterator.suggest("khnhomttov", &HashMap::new());
        let first = suggestions.first().map(String::as_str);
        assert!(matches!(first, Some("ខ្ញុំ ទៅ" | "ខ្ញុំទៅ")));
    }

    #[test]
    fn search_variants_cover_repeated_letters_and_soft_finals() {
        let repeated = roman_search_variants("knhhom");
        assert!(repeated.iter().any(|variant| variant == "knhom"));

        let finals = roman_search_variants("sronors");
        assert!(finals.iter().any(|variant| variant == "sronaoh"));
    }

    #[test]
    fn search_variants_cover_ue_eu_aliases() {
        let eu = roman_search_variants("heub");
        let ue = roman_search_variants("hueb");
        assert!(eu.iter().any(|variant| variant == "heb"));
        assert!(ue.iter().any(|variant| variant == "heb"));
    }

    #[test]
    fn search_variants_cover_common_rule_collisions() {
        let j = roman_search_variants("jea");
        let ch = roman_search_variants("chea");
        assert!(j.iter().any(|variant| variant == "chea"));
        assert!(ch.iter().any(|variant| variant == "jea"));

        let p = roman_search_variants("pa");
        let bb = roman_search_variants("bba");
        assert!(p.iter().any(|variant| variant == "bba"));
        assert!(bb.iter().any(|variant| variant == "pa"));

        let t = roman_search_variants("ta");
        let tt = roman_search_variants("tta");
        assert!(t.iter().any(|variant| variant == "tta"));
        assert!(tt.iter().any(|variant| variant == "ta"));
    }

    #[test]
    fn suggest_recovers_targets_from_common_collision_typos() {
        let fixture = "chea\tជា\nbbong\tបង\nttae\tតែ\nhueb\tហួប\n";
        let transliterator = Transliterator::from_tsv_str(fixture).unwrap();
        let history = HashMap::new();

        assert_eq!(
            transliterator.suggest("jea", &history).first().map(String::as_str),
            Some("ជា")
        );
        assert_eq!(
            transliterator.suggest("pong", &history).first().map(String::as_str),
            Some("បង")
        );
        assert_eq!(
            transliterator.suggest("tae", &history).first().map(String::as_str),
            Some("តែ")
        );
        assert_eq!(
            transliterator.suggest("heub", &history).first().map(String::as_str),
            Some("ហួប")
        );
    }

    #[test]
    fn search_variants_cover_kit_git_aliases() {
        let variants = roman_search_variants("kit");
        assert!(variants.iter().any(|variant| variant == "git"));
    }

    #[test]
    fn next_word_context_mapping_matches_marker_rules() {
        assert_eq!(map_next_word_context_token(""), "<oth>");
        assert_eq!(map_next_word_context_token("123"), "<num>");
        assert_eq!(map_next_word_context_token("៨៩"), "<num>");
        assert_eq!(map_next_word_context_token("hello"), "<oth>");
        assert_eq!(map_next_word_context_token("<s>"), "<s>");
        assert_eq!(map_next_word_context_token("ខ្មែរ"), "ខ្មែរ");
    }

    #[test]
    fn next_word_suggestions_prioritize_context_then_history_then_unigram() {
        let transliterator = transliterator_with_next_word(
            &[("khmer", "ខ្មែរ")],
            test_next_word_stats(
                &[("ជា", 80), ("ក្នុង", 70), ("នេះ", 60)],
                &[("ខ្មែរ", "ជា", 12), ("ខ្មែរ", "ក្នុង", 12)],
            ),
        );
        let mut history = HashMap::new();
        history.insert("ក្នុង".to_owned(), 3);

        let suggestions = transliterator.next_word_suggestions("ខ្មែរ", false, &history);
        assert_eq!(suggestions.first().map(String::as_str), Some("ក្នុង"));
        assert_eq!(suggestions.get(1).map(String::as_str), Some("ជា"));
        assert!(suggestions.iter().any(|word| word == "នេះ"));
    }

    #[test]
    fn next_word_suggestions_suppress_sentence_start() {
        let transliterator = transliterator_with_next_word(
            &[("khmer", "ខ្មែរ")],
            test_next_word_stats(&[("ជា", 10)], &[("<s>", "ជា", 20)]),
        );
        let suggestions = transliterator.next_word_suggestions("<s>", true, &HashMap::new());
        assert!(suggestions.is_empty());
    }

    #[test]
    fn infer_next_word_context_suffix_extracts_tail_from_concatenated_khmer() {
        let transliterator = transliterator_with_next_word(
            &[("khmer", "ខ្មែរ")],
            test_next_word_stats(&[("ធ្វើ", 10)], &[("ទៅ", "លើ", 25), ("ការ", "ធ្វើ", 20), ("ខ្ញុំ", "ទៅ", 15)]),
        );
        assert_eq!(
            transliterator.infer_next_word_context_suffix("ខ្ញុំទៅ"),
            Some("ទៅ".to_owned())
        );
        assert_eq!(
            transliterator.infer_next_word_context_suffix("គាត់ធ្វើការ"),
            Some("ការ".to_owned())
        );
        assert_eq!(transliterator.infer_next_word_context_suffix("abc"), None);
    }
}
