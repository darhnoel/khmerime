use super::*;

/// Words offered as next-word predictions before anything is typed.
pub const WAYS_TO_START: &[&str] = &["ខ្ញុំ", "បាទ", "ចាស", "សួស្តី", "អរគុណ", "យើង"];

/// Word pairs the corpus contains but that read as errors when offered as a prediction.
pub const NEXT_WORD_PAIR_BLOCKLIST: &[(&str, &str)] = &[("មាន", "វី"), ("ជា", "តា"), ("ការ", "ទូ"), ("ទី", "ទី")];

const MAX_NEXT_WORD_PREDICTIONS: usize = 15;
const EXCLUDED_CONTEXT_KEYS: [&str; 3] = ["<s>", "<num>", "<oth>"];

impl Transliterator {
    /// Words that follow `previous_word` in the bigram corpus, most frequent first (ties by word).
    /// Only lexicon words survive, blocklisted pairs are dropped, and unigram backfill is never added.
    pub fn next_word_predictions(&self, previous_word: &str) -> Vec<String> {
        let key = map_next_word_context_token(previous_word);
        let Some(row) = self.legacy.next_word_stats().bigrams.get(&key) else {
            return Vec::new();
        };
        let mut ranked = row.iter().collect::<Vec<_>>();
        ranked.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(&right.0)));
        ranked
            .into_iter()
            .map(|(word, _)| word)
            .filter(|word| self.has_lexicon_target(word))
            .filter(|word| !NEXT_WORD_PAIR_BLOCKLIST.contains(&(previous_word, word.as_str())))
            .take(MAX_NEXT_WORD_PREDICTIONS)
            .cloned()
            .collect()
    }

    /// True when `khmer` is a word of the lexicon.
    pub fn has_lexicon_target(&self, khmer: &str) -> bool {
        self.legacy.has_target(khmer)
    }

    /// True when the bigram corpus has a row for the context key of `word`.
    pub fn has_next_word_context(&self, word: &str) -> bool {
        self.legacy
            .next_word_stats()
            .bigrams
            .contains_key(&map_next_word_context_token(word))
    }

    /// Context keys that own a bigram row, most frequent unigram first, at most `limit` of them.
    /// Sentence-start, number and other markers are left out.
    pub fn next_word_contexts_by_frequency(&self, limit: usize) -> Vec<String> {
        let stats = self.legacy.next_word_stats();
        let mut contexts = stats
            .bigrams
            .keys()
            .filter(|key| !EXCLUDED_CONTEXT_KEYS.contains(&key.as_str()))
            .map(|key| (key, stats.unigrams.get(key).copied().unwrap_or(0)))
            .collect::<Vec<_>>();
        contexts.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(right.0)));
        contexts.into_iter().take(limit).map(|(key, _)| key.clone()).collect()
    }

    /// Fixture constructor: the lexicon comes from `tsv`, the bigram rows from `pairs`
    /// (`left`, `right`, count), and every listed word gets a unigram count of 1.
    #[cfg(not(all(target_arch = "wasm32", feature = "fetch-data")))]
    pub fn from_tsv_str_with_word_pairs(tsv: &str, pairs: &[(&str, &str, u32)], config: DecoderConfig) -> Result<Self> {
        let entries = parse_tsv(tsv)?;
        let mut unigrams = HashMap::<String, u32>::new();
        let mut bigrams = HashMap::<String, Vec<(String, u32)>>::new();
        for (left, right, count) in pairs {
            unigrams.insert((*left).to_owned(), 1);
            unigrams.insert((*right).to_owned(), 1);
            bigrams
                .entry((*left).to_owned())
                .or_default()
                .push(((*right).to_owned(), *count));
        }
        for row in bigrams.values_mut() {
            row.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(&right.0)));
        }
        let mut ranked_unigrams = unigrams
            .iter()
            .map(|(word, count)| (word.clone(), *count))
            .collect::<Vec<_>>();
        ranked_unigrams.sort_by(|left, right| right.1.cmp(&left.1).then_with(|| left.0.cmp(&right.0)));
        let next_word = NextWordStats {
            unigrams,
            bigrams,
            ranked_unigrams,
        };
        Self::from_entries_with_config(entries, CorpusStats::default(), next_word, config)
    }
}
