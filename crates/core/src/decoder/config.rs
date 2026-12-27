use super::DecoderMode;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum SpanProposalMode {
    #[default]
    Disabled,
    /// Test-only built-in provider used to prove that external span proposals
    /// can participate in the weighted-span lattice before wiring a real model.
    StaticTest,
    /// A pluggable span-proposal provider, registered at startup by a separate provider build
    /// (`register_span_proposal_provider`); inert when none is registered.
    Model,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DecoderConfig {
    pub mode: DecoderMode,
    pub max_candidates: usize,
    /// Size of the legacy suggestion pool collected before ranking, and the
    /// resulting visible cap. Drives how many candidates the **Candidate List**
    /// can show. Kept separate from `max_candidates` so raising the visible
    /// count does not re-rank the weighted-span decoder's legacy pool.
    pub max_suggestions: usize,
    pub shadow_log: bool,
    pub shadow_sample_bps: u16,
    // Compatibility field names: these limits apply to WeightedSpanDecoder.
    pub wfst_min_confidence_bps: u16,
    pub wfst_max_latency_ms: u64,
    pub beam_max_span_len: usize,
    pub beam_lengths_per_start: usize,
    pub beam_retrieval_shortlist: usize,
    pub beam_candidates_per_span: usize,
    pub beam_width: usize,
    pub chunk_score_weight: i32,
    pub segmentation_score_weight: i32,
    pub context_score_weight: i32,
    pub pos_score_weight: i32,
    /// Weight of how often neighbouring words occur together. Lets a whole phrase, not each word
    /// alone, decide between readings of the same letters.
    pub pair_score_weight: i32,
    pub history_score_weight: i32,
    pub interactive_mode: bool,
    pub span_proposal_mode: SpanProposalMode,
}

impl DecoderConfig {
    pub fn legacy() -> Self {
        Self::default()
    }

    pub fn with_mode(mut self, mode: DecoderMode) -> Self {
        self.mode = mode;
        self
    }

    pub fn with_shadow_log(mut self, shadow_log: bool) -> Self {
        self.shadow_log = shadow_log;
        self
    }

    pub fn with_shadow_sample_bps(mut self, shadow_sample_bps: u16) -> Self {
        self.shadow_sample_bps = shadow_sample_bps.min(10_000);
        self
    }

    pub fn with_span_proposal_mode(mut self, mode: SpanProposalMode) -> Self {
        self.span_proposal_mode = mode;
        self
    }

    pub fn with_static_span_proposals(self) -> Self {
        self.with_span_proposal_mode(SpanProposalMode::StaticTest)
    }

    pub fn shadow_interactive() -> Self {
        Self {
            mode: DecoderMode::Shadow,
            max_candidates: 20,
            max_suggestions: 20,
            shadow_log: false,
            shadow_sample_bps: 10_000,
            wfst_min_confidence_bps: 6500,
            wfst_max_latency_ms: 250,
            beam_max_span_len: 6,
            beam_lengths_per_start: 4,
            beam_retrieval_shortlist: 8,
            beam_candidates_per_span: 4,
            beam_width: 4,
            chunk_score_weight: 1,
            segmentation_score_weight: 1,
            context_score_weight: 0,
            pos_score_weight: 0,
            pair_score_weight: 1,
            history_score_weight: 1,
            interactive_mode: true,
            span_proposal_mode: SpanProposalMode::Disabled,
        }
    }
}

impl Default for DecoderConfig {
    fn default() -> Self {
        Self {
            mode: DecoderMode::Legacy,
            max_candidates: 10,
            max_suggestions: 15,
            shadow_log: false,
            shadow_sample_bps: 10_000,
            wfst_min_confidence_bps: 6500,
            wfst_max_latency_ms: 60_000,
            beam_max_span_len: 10,
            beam_lengths_per_start: 10,
            beam_retrieval_shortlist: 24,
            beam_candidates_per_span: 4,
            beam_width: 6,
            chunk_score_weight: 1,
            segmentation_score_weight: 1,
            context_score_weight: 1,
            pos_score_weight: 1,
            pair_score_weight: 0,
            history_score_weight: 1,
            interactive_mode: false,
            span_proposal_mode: SpanProposalMode::Disabled,
        }
    }
}
