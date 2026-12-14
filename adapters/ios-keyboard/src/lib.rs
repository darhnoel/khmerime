//! iOS custom-keyboard adapter.
//!
//! `KhmerIMESession` wraps `khmerime_session::ImeSession` behind a UniFFI-exported
//! Arc<Mutex<_>> handle. Swift calls one method per key tap; each returns a fresh
//! `IosRenderState` that drives the strip + candidate panel.

use std::sync::{Arc, Mutex, OnceLock};

use khmerime_core::{DecoderConfig, SharedTransliteratorData, SpanProposalMode, Transliterator};
use khmerime_session::{
    ForgottenPair, ImeSession, ImeSessionOptions, NativeKeyEvent, NextWordRow, NextWordRowKind, PersonalWord,
    PhraseCandidate, PhraseSegment, SegmentPreviewEntry, SegmentedPreviewMode, SessionCommand, SessionResult,
    SessionSnapshot, SpellTarget,
};

uniffi::setup_scaffolding!("khmerime_ios_keyboard");

// The spelling editor lives in its own UniFFI namespace (`khmerime_ios_spell`) so the app can link
// it alone. Re-exporting it here links its symbols into this staticlib for the keyboard.
pub use khmerime_ios_spell::{spell_layout, IosSpellKey, IosSpellSnapshot, IosSpellSyllable, KhmerSpellEditor};

// ── Key constants ────────────────────────────────────────────────────────────

const KEY_BACKSPACE: u32 = 0xFF08;
const KEY_RETURN: u32 = 0xFF0D;
const KEY_SPACE: u32 = 0x20;
const KEY_LEFT: u32 = 0xFF51;
const KEY_RIGHT: u32 = 0xFF53;
const KEY_TAB: u32 = 0xFF09;

fn key_event(keyval: u32) -> NativeKeyEvent {
    NativeKeyEvent {
        keyval,
        keycode: 0,
        state: 0,
    }
}

static SHARED_TRANSLITERATOR_DATA: OnceLock<SharedTransliteratorData> = OnceLock::new();

fn shared_transliterator_data() -> &'static SharedTransliteratorData {
    SHARED_TRANSLITERATOR_DATA
        .get_or_init(|| Transliterator::from_default_shared_data().expect("compiled-in lexicon data must be valid"))
}

const SMART_REFINE_MAX_LATENCY_MS: u64 = 2_000;

fn smart_refiner_config() -> DecoderConfig {
    let mut config = DecoderConfig::shadow_interactive().with_span_proposal_mode(SpanProposalMode::Model);
    // Smart refinement runs after a typing pause, off the keystroke hot path. The iPhone SE needs
    // more than the live decoder's 250 ms deadline for one provider inference.
    config.wfst_max_latency_ms = SMART_REFINE_MAX_LATENCY_MS;
    config
}

// ── Public UniFFI types ───────────────────────────────────────────────────────

/// One entry in the expanded segment panel / phrase bar.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosSegmentEntry {
    pub output: String,
    pub input: String,
    pub focused: bool,
}

impl From<&SegmentPreviewEntry> for IosSegmentEntry {
    fn from(s: &SegmentPreviewEntry) -> Self {
        IosSegmentEntry {
            output: s.output.clone(),
            input: s.input.clone(),
            focused: s.focused,
        }
    }
}

impl From<&PhraseSegment> for IosSegmentEntry {
    fn from(s: &PhraseSegment) -> Self {
        IosSegmentEntry {
            output: s.output.clone(),
            input: s.input.clone(),
            focused: false,
        }
    }
}

/// One card of the Phrase Wheel (ADR-0014): a whole-composition Khmer hypothesis
/// with its own segmentation.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosPhraseCandidate {
    pub text: String,
    pub segments: Vec<IosSegmentEntry>,
    /// True when the model provider contributed to this phrase — Swift shows a ✦ marker on
    /// these cards.
    pub from_model: bool,
    /// True when every word in the phrase is present in the Lexicon. Swift colours an
    /// unverified model marker red while leaving the Khmer text at its normal colour.
    pub lexicon_verified: bool,
    /// True when the phrase is a saved personal word. Swift shows a ★ on these cards.
    #[uniffi(default = false)]
    pub personal: bool,
}

impl From<&PhraseCandidate> for IosPhraseCandidate {
    fn from(c: &PhraseCandidate) -> Self {
        IosPhraseCandidate {
            text: c.text.clone(),
            segments: c.segments.iter().map(IosSegmentEntry::from).collect(),
            from_model: c.from_model,
            lexicon_verified: c.lexicon_verified,
            personal: c.personal,
        }
    }
}

/// Render state returned to Swift after every session call.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosRenderState {
    /// Khmer candidates for the focused segment.
    pub candidates: Vec<String>,
    /// Parallel to `candidates`: true for a saved personal word (Swift shows a ★).
    #[uniffi(default = [])]
    pub candidate_personal: Vec<bool>,
    /// Currently selected candidate index, if any.
    pub selected_index: Option<u64>,
    /// Raw roman preedit (what the user typed).
    pub preedit: String,
    /// Segment entries for the phrase bar (empty when no segmented session).
    pub segments: Vec<IosSegmentEntry>,
    /// Which segment owns candidate focus.
    pub focused_segment_index: Option<u64>,
    /// Non-None only immediately after Enter; Swift deletes roman buffer and
    /// inserts this concatenated Khmer string.
    pub commit_text: Option<String>,
    /// True while the user is retyping one segment's roman input in isolation.
    pub segment_edit_active: bool,
    /// Which segment is currently being edited (when segment_edit_active).
    pub segment_edit_index: Option<u64>,
    /// Ranked whole-composition hypotheses for the Phrase Wheel (ADR-0014); `[0]` is
    /// the decoder's best-ranked phrase.
    pub phrase_candidates: Vec<IosPhraseCandidate>,
    /// Index into `phrase_candidates` currently previewed by the strip.
    pub selected_phrase_index: u64,
    /// Char index of the roman cursor; `None` when it sits at the end (the usual case).
    #[uniffi(default = None)]
    pub roman_cursor: Option<u64>,
}

fn render_state(snapshot: &SessionSnapshot, result: &SessionResult) -> IosRenderState {
    IosRenderState {
        candidates: snapshot.candidates.clone(),
        candidate_personal: snapshot.candidate_display.iter().map(|entry| entry.personal).collect(),
        selected_index: snapshot.selected_index.map(|i| i as u64),
        preedit: snapshot.preedit.clone(),
        segments: snapshot.segment_preview.iter().map(IosSegmentEntry::from).collect(),
        focused_segment_index: snapshot.focused_segment_index.map(|i| i as u64),
        commit_text: result.commit_text.clone(),
        segment_edit_active: snapshot.segment_edit_active,
        segment_edit_index: snapshot.segment_edit_index.map(|i| i as u64),
        phrase_candidates: snapshot
            .phrase_candidates
            .iter()
            .map(IosPhraseCandidate::from)
            .collect(),
        selected_phrase_index: snapshot.selected_phrase_index as u64,
        roman_cursor: snapshot.roman_cursor.map(|i| i as u64),
    }
}

// ── Personal words and the spelling editor ───────────────────────────────────

/// A word the person saved: the roman they type and the Khmer they spelled for it.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosPersonalWord {
    pub roman: String,
    pub khmer: String,
}

impl From<IosPersonalWord> for PersonalWord {
    fn from(word: IosPersonalWord) -> Self {
        PersonalWord {
            roman: word.roman,
            khmer: word.khmer,
        }
    }
}

/// The word the spelling screen opens on. Passed back unchanged to `finish_spell`.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosSpellTarget {
    /// The segment being fixed, or `None` for the whole composition.
    pub segment_index: Option<u32>,
    pub roman: String,
    pub initial: String,
}

impl From<SpellTarget> for IosSpellTarget {
    fn from(target: SpellTarget) -> Self {
        IosSpellTarget {
            segment_index: target.segment_index.map(|i| i as u32),
            roman: target.roman,
            initial: target.initial,
        }
    }
}

impl From<IosSpellTarget> for SpellTarget {
    fn from(target: IosSpellTarget) -> Self {
        SpellTarget {
            segment_index: target.segment_index.map(|i| i as usize),
            roman: target.roman,
            initial: target.initial,
        }
    }
}

// ── Next-word row and learned words ──────────────────────────────────────────

/// What a next-word row offers: ways to start a sentence, words that follow the previous word,
/// or digits (no words to offer).
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum IosNextWordKind {
    Start,
    Next,
    Digits,
}

/// One word in a next-word row. `learned` is true when it comes from the person's own pairs.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct IosNextWordItem {
    pub text: String,
    pub learned: bool,
}

/// A next-word row. `items` is empty exactly when `kind` is `Digits`.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct IosNextWordRow {
    pub kind: IosNextWordKind,
    pub items: Vec<IosNextWordItem>,
}

impl From<NextWordRow> for IosNextWordRow {
    fn from(row: NextWordRow) -> Self {
        IosNextWordRow {
            kind: match row.kind {
                NextWordRowKind::Start => IosNextWordKind::Start,
                NextWordRowKind::Next => IosNextWordKind::Next,
                NextWordRowKind::Digits => IosNextWordKind::Digits,
            },
            items: row
                .items
                .into_iter()
                .map(|item| IosNextWordItem {
                    text: item.text,
                    learned: item.learned,
                })
                .collect(),
        }
    }
}

/// A learned pair removed by `forget_learned`, kept so `restore_learned` can put it back.
/// `previous` is `"<s>"` for a learned opener.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct IosForgottenPair {
    pub previous: String,
    pub word: String,
    pub count: u32,
}

impl From<ForgottenPair> for IosForgottenPair {
    fn from(pair: ForgottenPair) -> Self {
        IosForgottenPair {
            previous: pair.previous,
            word: pair.word,
            count: pair.count,
        }
    }
}

impl From<IosForgottenPair> for ForgottenPair {
    fn from(pair: IosForgottenPair) -> Self {
        ForgottenPair {
            previous: pair.previous,
            word: pair.word,
            count: pair.count,
        }
    }
}

// ── Session handle ────────────────────────────────────────────────────────────

/// Build a fresh iOS session. The primary (live) engine is ALWAYS Standard — the keystroke hot
/// path never runs the model. When `smart`, a Model-mode **visible refiner** is attached; it runs
/// only via `refine_with_model` on a debounced pause, off the hot path. Reuses the shared, cached
/// transliterator data (cheap clone — no dictionary rebuild). The model is inert unless a provider
/// was registered via `khmerime_core::register_span_proposal_provider` (paid build only).
fn build_session(smart: bool) -> ImeSession {
    let live = Transliterator::from_shared_data_with_config(
        shared_transliterator_data(),
        DecoderConfig::shadow_interactive().with_span_proposal_mode(SpanProposalMode::Disabled),
    );
    let mut builder = ImeSession::builder(live, std::collections::HashMap::new())
        .input_mode(khmerime_session::InputMode::Roman)
        .options(ImeSessionOptions {
            segmented_preview: SegmentedPreviewMode::Enabled,
            ..Default::default()
        });
    if smart {
        let refiner =
            Transliterator::from_shared_data_with_config(shared_transliterator_data(), smart_refiner_config());
        builder = builder.visible_refiner(refiner);
    }
    builder.build()
}

/// Swift-visible session handle, exported via UniFFI.
///
/// Wraps the real `ImeSession` so every key tap goes through the full
/// romanization → segmentation → candidate ranking pipeline.
#[derive(uniffi::Object)]
pub struct KhmerIMESession {
    inner: Mutex<ImeSession>,
    // Standard/Smart toggle. Off = Standard (lexicon + fuzzy only). On = Smart, which enables
    // the injected model span-proposal provider inside the decoder. Off by default so the OSS
    // build is unchanged and a paid model is strictly opt-in.
    model_mode: std::sync::atomic::AtomicBool,
}

#[uniffi::export]
impl KhmerIMESession {
    /// Called once in `viewDidLoad`. Builds the transliterator from compiled-in
    /// data (no external files needed on iOS).
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(KhmerIMESession {
            inner: Mutex::new(build_session(false)),
            model_mode: std::sync::atomic::AtomicBool::new(false),
        })
    }

    /// Whether Smart (model) mode is currently enabled. The settings UI renders the toggle
    /// from this.
    pub fn is_model_mode(&self) -> bool {
        self.model_mode.load(std::sync::atomic::Ordering::Relaxed)
    }

    /// Toggle Standard/Smart. Rebuilds the view; Smart attaches the Model-mode visible refiner
    /// (the keystroke hot path stays Standard either way). The current composition is reset (this
    /// is a settings action, not a mid-typing one). Inert without a registered provider — never
    /// panics.
    pub fn set_model_mode(&self, enabled: bool) {
        let mut session = self.inner.lock().unwrap();
        // Saved personal words, the learned words and the field's learning setting belong to the
        // person, not the engine: carry them into the new session.
        let personal_words = session.personal_words().to_vec();
        let learned_words = session.learned_words_tsv();
        let learning_enabled = session.learning_enabled();
        *session = build_session(enabled);
        session.set_personal_words(personal_words);
        session.set_learned_words(&learned_words);
        session.set_learning_enabled(learning_enabled);
        drop(session);
        self.model_mode.store(enabled, std::sync::atomic::Ordering::Relaxed);
    }

    /// Debounced model refine: re-decode the composition with the Model-mode visible refiner, OFF
    /// the keystroke hot path. `expected_raw` is the roman the caller captured when it *scheduled*
    /// the refine; the session's staleness guard (`composition_raw != expected_raw`) drops the refine
    /// if a keystroke changed the composition in between — so a stale async result never renders over
    /// newer input. No-op/current-state when empty; inert when Smart is off or no provider registered.
    pub fn refine_with_model(&self, expected_raw: String) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        if !expected_raw.is_empty() {
            s.refine_segmented_with_visible_refiner(&expected_raw);
        }
        render_state(&s.snapshot(), &SessionResult::default())
    }

    /// Replace the personal words (oldest first) and re-render. Saved words rank first and carry
    /// a ★ flag.
    pub fn set_personal_words(&self, words: Vec<IosPersonalWord>) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        s.set_personal_words(words.into_iter().map(PersonalWord::from).collect());
        render_state(&s.snapshot(), &SessionResult::default())
    }

    /// Replace the learned history and pairs from the learned-words file body.
    pub fn set_learned_words(&self, tsv: String) {
        self.inner.lock().unwrap().set_learned_words(&tsv);
    }

    /// The learned words as the file body, for the keyboard to save.
    pub fn learned_words_tsv(&self) -> String {
        self.inner.lock().unwrap().learned_words_tsv()
    }

    /// True once after the learned words changed since the last call: the keyboard saves then.
    pub fn take_learned_changed(&self) -> bool {
        self.inner.lock().unwrap().take_learned_changed()
    }

    /// Turn learning on or off for the current field (off in password and other private fields).
    pub fn set_learning_enabled(&self, enabled: bool) {
        self.inner.lock().unwrap().set_learning_enabled(enabled);
    }

    pub fn learning_enabled(&self) -> bool {
        self.inner.lock().unwrap().learning_enabled()
    }

    /// The next-word row for the stored context.
    pub fn next_word_row(&self) -> IosNextWordRow {
        self.inner.lock().unwrap().next_word_row().into()
    }

    /// Resolve the context from the text before the caret, store it, and return its row.
    pub fn next_word_row_for_text(&self, text_before_caret: String) -> IosNextWordRow {
        self.inner
            .lock()
            .unwrap()
            .next_word_row_for_text(&text_before_caret)
            .into()
    }

    /// The person tapped `word` in the row: learn it, make it the context, return the row after it.
    pub fn accept_prediction(&self, word: String) -> IosNextWordRow {
        self.inner.lock().unwrap().accept_prediction(&word).into()
    }

    /// Remove the learned pair from the stored context to `word`; `None` for a built-in word.
    pub fn forget_learned(&self, word: String) -> Option<IosForgottenPair> {
        self.inner
            .lock()
            .unwrap()
            .forget_learned(&word)
            .map(IosForgottenPair::from)
    }

    /// Put back a pair removed by `forget_learned` (Undo).
    pub fn restore_learned(&self, pair: IosForgottenPair) {
        self.inner.lock().unwrap().restore_learned(pair.into());
    }

    /// Forget every learned word and pair.
    pub fn clear_learned(&self) {
        self.inner.lock().unwrap().clear_learned();
    }

    /// The word the spelling screen opens on, or `None` when nothing is composing.
    pub fn spell_target(&self) -> Option<IosSpellTarget> {
        self.inner.lock().unwrap().spell_target().map(IosSpellTarget::from)
    }

    /// Apply a spelled word (add it with `set_personal_words` first). A whole-composition target
    /// commits it; a segment target selects it in that segment and keeps composing.
    pub fn finish_spell(&self, target: IosSpellTarget, khmer: String) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.finish_spell(&SpellTarget::from(target), &khmer);
        render_state(&s.snapshot(), &result)
    }

    pub fn focus_in(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        s.focus_in();
        render_state(&s.snapshot(), &SessionResult::default())
    }

    pub fn focus_out(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        s.focus_out();
        render_state(&s.snapshot(), &SessionResult::default())
    }

    /// Scroll the Phrase Wheel to card `index` (ADR-0014): make that Phrase Candidate
    /// the active selection so a following Space/Enter commits it.
    pub fn select_phrase(&self, index: u64) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_command(SessionCommand::SelectPhrase(index as usize));
        render_state(&s.snapshot(), &result)
    }

    pub fn process_character(&self, ch: String) -> IosRenderState {
        let keyval = ch.chars().next().unwrap_or('?') as u32;
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(keyval));
        render_state(&s.snapshot(), &result)
    }

    /// Move the roman cursor by `delta` chars, clamped to the roman; `None` at the end.
    pub fn move_roman_cursor(&self, delta: i32) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.move_roman_cursor(delta);
        render_state(&s.snapshot(), &result)
    }

    pub fn process_backspace(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(KEY_BACKSPACE));
        render_state(&s.snapshot(), &result)
    }

    pub fn process_space(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(KEY_SPACE));
        render_state(&s.snapshot(), &result)
    }

    pub fn process_enter(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(KEY_RETURN));
        render_state(&s.snapshot(), &result)
    }

    pub fn process_left(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(KEY_LEFT));
        render_state(&s.snapshot(), &result)
    }

    pub fn process_right(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(KEY_RIGHT));
        render_state(&s.snapshot(), &result)
    }

    /// Focus segment `index` WITHOUT entering edit mode: the touch keyboard's first-tap primitive.
    /// Arrows only move focus inside edit mode, so a tap must not be simulated with them.
    /// Mirrors Android's `nativeFocusSegment`; see `ImeSession::focus_segment`.
    pub fn focus_segment(&self, index: u32) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.focus_segment(index as usize);
        render_state(&s.snapshot(), &result)
    }

    /// Toggle Segment Edit Mode on the focused segment.
    /// First call enters edit mode (next printable replaces segment roman input).
    /// Second call exits edit mode.
    pub fn process_tab(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(KEY_TAB));
        render_state(&s.snapshot(), &result)
    }

    pub fn process_digit(&self, n: u8) -> IosRenderState {
        let keyval = b'0' as u32 + n as u32;
        let mut s = self.inner.lock().unwrap();
        let result = s.process_native_key_event(key_event(keyval));
        render_state(&s.snapshot(), &result)
    }

    pub fn set_cursor_location(&self, x: i32, y: i32, width: i32, height: i32) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        s.set_cursor_location(x, y, width, height);
        render_state(&s.snapshot(), &SessionResult::default())
    }

    pub fn enter_char_pick(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        s.process_command(khmerime_session::SessionCommand::SetInputMode(
            khmerime_session::InputMode::CharPick,
        ));
        render_state(&s.snapshot(), &SessionResult::default())
    }

    pub fn exit_char_pick(&self) -> IosRenderState {
        let mut s = self.inner.lock().unwrap();
        s.process_command(khmerime_session::SessionCommand::SetInputMode(
            khmerime_session::InputMode::Roman,
        ));
        render_state(&s.snapshot(), &SessionResult::default())
    }
}

// ── Tests ─────────────────────────────────────────────────────────────────────
//
// All tests go through `KhmerIMESession::new()` (full compiled-in lexicon,
// `DecoderConfig::shadow_interactive()`, `SegmentedPreviewMode::Enabled`) so
// they exercise the exact same code path as the Swift extension.
//
// Key fixture facts:
//   "nhom"       — single word, no segmented session, preedit = "nhom"
//   "khnhomtov"  — two-word phrase, splits into ≥2 segments in shadow mode
//   digit outside composition → auto-commits as Khmer numeral (build_segmented
//     session returns None for a single digit, so should_auto_commit fires)

/// English-mode word completions (stateless; see `khmerime_core::english`): the
/// word being typed in, up to `limit` words out, most common first and cased like
/// the input ("Th" → "The"). Fast enough to call on the main thread.
#[uniffi::export]
pub fn english_completions(typed: String, limit: u32) -> Vec<String> {
    khmerime_core::english_completions(&typed, limit as usize)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn new_session() -> Arc<KhmerIMESession> {
        KhmerIMESession::new()
    }

    fn type_str(s: &Arc<KhmerIMESession>, input: &str) -> IosRenderState {
        let mut state = IosRenderState::default();
        for ch in input.chars() {
            state = s.process_character(ch.to_string());
        }
        state
    }

    // ── Standard/Smart model-mode toggle ─────────────────────────────────────

    // Saved personal words belong to the person: toggling Standard/Smart rebuilds the engine but
    // must carry them over.
    #[test]
    fn set_model_mode_keeps_personal_words() {
        let s = new_session();
        let words = vec![
            IosPersonalWord {
                roman: "meyli".into(),
                khmer: "ម៉ីលិ".into(),
            },
            IosPersonalWord {
                roman: "sorali".into(),
                khmer: "សុរាលិ".into(),
            },
        ];
        s.set_personal_words(words);

        s.set_model_mode(true);
        assert_eq!(s.inner.lock().unwrap().personal_words().len(), 2);
        s.set_model_mode(false);
        let inner = s.inner.lock().unwrap();
        let kept = inner.personal_words();
        assert_eq!(kept.len(), 2);
        assert_eq!(kept[0].roman, "meyli");
        assert_eq!(kept[1].khmer, "សុរាលិ");
    }

    // The learned words and the field's learning setting belong to the person too.
    #[test]
    fn set_model_mode_keeps_learned_words_and_learning_setting() {
        let s = new_session();
        let learned = "h\tខ្ញុំ\t2\np\tខ្ញុំ\tទៅ\t3\n";
        s.set_learned_words(learned.to_string());
        s.set_learning_enabled(false);

        s.set_model_mode(true);
        assert_eq!(s.learned_words_tsv(), learned);
        assert!(!s.learning_enabled());
        s.set_model_mode(false);
        assert_eq!(s.learned_words_tsv(), learned);
        assert!(!s.learning_enabled());
    }

    #[test]
    fn ios_next_word_row_maps_kinds() {
        let s = new_session();

        let digits = s.next_word_row();
        assert_eq!(digits.kind, IosNextWordKind::Digits);
        assert!(digits.items.is_empty());

        s.set_learned_words("p\t<s>\tខ្ញុំ\t2\n".to_string());
        let start = s.next_word_row_for_text(String::new());
        assert_eq!(start.kind, IosNextWordKind::Start);
        assert_eq!(start.items[0].text, "ខ្ញុំ");
        assert!(start.items[0].learned);
        assert!(start.items.iter().skip(1).all(|item| !item.learned));

        let next = s.accept_prediction("ខ្ញុំ".to_string());
        assert_eq!(next.kind, IosNextWordKind::Next);
        assert!(!next.items.is_empty());
    }

    #[test]
    fn forget_then_restore_round_trips_through_the_bridge() {
        let s = new_session();
        s.set_learned_words("p\t<s>\tខ្ញុំ\t3\n".to_string());
        s.next_word_row_for_text(String::new());

        assert!(!s.take_learned_changed(), "loading the file is not a change to save");
        let pair = s
            .forget_learned("ខ្ញុំ".to_string())
            .expect("the learned opener is forgotten");
        assert_eq!(
            pair,
            IosForgottenPair {
                previous: "<s>".into(),
                word: "ខ្ញុំ".into(),
                count: 3
            }
        );
        assert_eq!(s.learned_words_tsv(), "");
        assert!(s.take_learned_changed(), "forgetting is a change to save");
        assert!(s.forget_learned("ខ្ញុំ".to_string()).is_none());

        s.restore_learned(pair);
        assert_eq!(s.learned_words_tsv(), "p\t<s>\tខ្ញុំ\t3\n");
        s.clear_learned();
        assert_eq!(s.learned_words_tsv(), "");
    }

    #[test]
    fn personal_words_surface_as_flagged_candidates() {
        let s = new_session();
        s.set_personal_words(vec![IosPersonalWord {
            roman: "meyli".into(),
            khmer: "ម៉ីលិ".into(),
        }]);
        s.focus_in();
        let state = type_str(&s, "meyli");
        assert_eq!(state.candidates.len(), state.candidate_personal.len());
        assert!(state.candidate_personal[0]);
        assert_eq!(state.candidates[0], "ម៉ីលិ");
        assert!(state.phrase_candidates[0].personal);
    }

    #[test]
    fn spell_target_and_finish_spell_commit_the_spelled_word() {
        let s = new_session();
        s.focus_in();
        assert_eq!(s.spell_target(), None);
        type_str(&s, "meyli");
        let target = s.spell_target().expect("composing gives a target");
        assert_eq!(target.roman, "meyli");
        assert_eq!(target.segment_index, None);
        let state = s.finish_spell(target, "ម៉ីលិ".into());
        assert_eq!(state.commit_text.as_deref(), Some("ម៉ីលិ"));
    }

    // #1 tracer: a fresh session is in Standard mode (no model span proposals) by default,
    // so the OSS build's behavior is unchanged and a paid model is opt-in.
    #[test]
    fn model_mode_off_by_default() {
        let s = new_session();
        assert!(!s.is_model_mode(), "fresh session must default to Standard (model off)");
    }

    // #2 the toggle turns Smart mode on.
    #[test]
    fn set_model_mode_true_enables_smart() {
        let s = new_session();
        s.set_model_mode(true);
        assert!(s.is_model_mode(), "set_model_mode(true) must enable Smart");
    }

    #[test]
    fn smart_refiner_uses_debounced_device_budget() {
        assert_eq!(smart_refiner_config().wfst_max_latency_ms, SMART_REFINE_MAX_LATENCY_MS);
    }

    // #3 toggling back returns to Standard.
    #[test]
    fn set_model_mode_false_returns_to_standard() {
        let s = new_session();
        s.set_model_mode(true);
        s.set_model_mode(false);
        assert!(!s.is_model_mode(), "set_model_mode(false) must return to Standard");
    }

    // #4 inert safety: enabling Smart with NO provider registered (free build, or a failed model
    // load) must not panic — the decoder falls back to Standard and still produces candidates.
    #[test]
    fn smart_mode_without_provider_still_decodes() {
        let s = new_session();
        s.set_model_mode(true); // Model mode, but no provider registered in this test binary
        let state = type_str(&s, "nhom");
        assert_eq!(
            state.preedit, "nhom",
            "Standard decoding must still run under inert Smart"
        );
        assert!(
            !state.candidates.is_empty(),
            "must still surface lexicon/fuzzy candidates"
        );
    }

    // provenance: the model-assisted flag survives PhraseCandidate -> IosPhraseCandidate so Swift
    // can render the ✦ marker. (The full type->model-wins->✦ path is verified on device via the
    // Standard/Smart A/B test; scoring-dependent end-to-end assertions are too brittle to unit-test.)
    #[test]
    fn phrase_candidate_from_model_flag_survives_mapping() {
        let modelled = PhraseCandidate {
            text: "ធ្វើ".to_owned(),
            segments: vec![],
            from_model: true,
            lexicon_verified: true,
            personal: false,
        };
        assert!(IosPhraseCandidate::from(&modelled).from_model);

        let lexicon = PhraseCandidate {
            text: "ជា".to_owned(),
            segments: vec![],
            from_model: false,
            lexicon_verified: true,
            personal: false,
        };
        assert!(!IosPhraseCandidate::from(&lexicon).from_model);
    }

    #[test]
    fn phrase_candidate_lexicon_verification_survives_ios_mapping() {
        let unverified = PhraseCandidate {
            text: "គហិបតី".to_owned(),
            segments: vec![],
            from_model: true,
            lexicon_verified: false,
            personal: false,
        };

        assert!(!IosPhraseCandidate::from(&unverified).lexicon_verified);
    }

    // #5 the debounced refine is safe with no active composition (no panic, clean state).
    #[test]
    fn refine_with_model_on_empty_composition_is_safe() {
        let s = new_session();
        s.set_model_mode(true);
        let state = s.refine_with_model(String::new());
        assert!(state.preedit.is_empty());
        assert!(state.candidates.is_empty());
    }

    // #6 the debounced refine runs mid-composition off the hot path without disturbing the roman
    // preedit (inert re-decode when no provider is registered) — never panics.
    #[test]
    fn refine_with_model_mid_composition_preserves_preedit() {
        let s = new_session();
        s.set_model_mode(true);
        let typed = type_str(&s, "nhom");
        assert_eq!(typed.preedit, "nhom");
        let refined = s.refine_with_model("nhom".to_owned());
        assert_eq!(refined.preedit, "nhom", "refine must not disturb the roman preedit");
    }

    // #7 staleness guard: a refine whose captured raw no longer matches the composition is dropped
    // (no-op), so a stale async result can never render over newer input.
    #[test]
    fn refine_with_model_drops_stale_raw() {
        let s = new_session();
        s.set_model_mode(true);
        let typed = type_str(&s, "nhom");
        assert_eq!(typed.preedit, "nhom");
        // Scheduled against "nho" but composition is now "nhom" -> guard drops it, preedit intact.
        let refined = s.refine_with_model("nho".to_owned());
        assert_eq!(
            refined.preedit, "nhom",
            "stale refine must not disturb the current composition"
        );
    }

    // ── render_state field mapping ────────────────────────────────────────────

    #[test]
    fn render_state_carries_the_roman_cursor() {
        let s = new_session();
        s.focus_in();
        let at_end = type_str(&s, "abc");
        assert_eq!(at_end.roman_cursor, None);

        let moved = s.move_roman_cursor(-1);
        assert_eq!(moved.roman_cursor, Some(2));
        let back = s.move_roman_cursor(1);
        assert_eq!(back.roman_cursor, None);
    }

    #[test]
    fn focus_in_returns_clean_state() {
        let s = new_session();
        let state = s.focus_in();
        assert_eq!(state.preedit, "");
        assert!(state.candidates.is_empty());
        assert!(state.segments.is_empty());
        assert!(state.commit_text.is_none());
        assert!(!state.segment_edit_active);
        assert!(state.segment_edit_index.is_none());
        assert!(state.focused_segment_index.is_none());
        assert!(state.selected_index.is_none());
        assert_eq!(state.selected_phrase_index, 0);
    }

    // ── phrase wheel (ADR-0014) ───────────────────────────────────────────────

    #[test]
    fn render_state_exposes_phrase_candidates_for_the_wheel() {
        let s = new_session();
        s.focus_in();
        let state = type_str(&s, "khnhomtov");
        assert!(
            !state.phrase_candidates.is_empty(),
            "phrase candidates must cross the FFI so the Phrase Wheel can render"
        );
        let top = &state.phrase_candidates[0];
        assert!(!top.text.is_empty(), "top wheel card must have Khmer text");
        assert!(
            !top.segments.is_empty(),
            "top card must carry its segmentation for the Roman Row / Level-2 editing"
        );
        // ADR-0015: WFST-sourced, so the cards are Khmer readings — not the raw roman.
        assert!(
            top.text.chars().all(|c| ('\u{1780}'..='\u{17FF}').contains(&c)),
            "wheel cards are Khmer, not roman; got {:?}",
            top.text
        );
    }

    #[test]
    fn select_phrase_makes_enter_commit_that_card() {
        let s = new_session();
        s.focus_in();
        // "khnhom" has multiple Khmer readings → >= 2 whole-phrase hypotheses.
        let state = type_str(&s, "khnhom");
        assert!(
            state.phrase_candidates.len() >= 2,
            "need >= 2 wheel cards to select among, got {:?}",
            state
                .phrase_candidates
                .iter()
                .map(|c| c.text.clone())
                .collect::<Vec<_>>()
        );
        let wanted = state.phrase_candidates[1].text.clone();
        s.select_phrase(1);
        let committed = s.process_enter().commit_text.expect("enter must commit");
        assert_eq!(committed, wanted, "wheel selection must drive the commit");
    }

    #[test]
    fn select_phrase_exposes_the_selected_phrase_index() {
        let s = new_session();
        s.focus_in();
        let state = type_str(&s, "khnhom");
        assert!(
            state.phrase_candidates.len() >= 2,
            "need >= 2 wheel cards to select among, got {:?}",
            state
                .phrase_candidates
                .iter()
                .map(|c| c.text.clone())
                .collect::<Vec<_>>()
        );

        let selected = s.select_phrase(1);
        assert_eq!(selected.selected_phrase_index, 1);
        let restored = s.select_phrase(0);
        assert_eq!(restored.selected_phrase_index, 0);
    }

    #[test]
    fn phrase_candidates_are_khmer_for_a_long_phrase_not_raw_roman() {
        // ADR-0015 regression: the wheel reads the WFST decoder, so a long multi-word
        // phrase decodes to Khmer whole-phrase readings — not the raw roman fallback
        // the old legacy source produced (the "derlengjeamouymitpheak" bug).
        let s = new_session();
        s.focus_in();
        let state = type_str(&s, "komtovna");
        let top = state.phrase_candidates.first().expect("expected a phrase candidate");
        assert_ne!(top.text, "komtovna", "the wheel must not show the raw roman input");
        assert!(
            top.text.chars().all(|c| ('\u{1780}'..='\u{17FF}').contains(&c)),
            "the top wheel hypothesis must be Khmer, not roman; got {:?}",
            top.text
        );
    }

    #[test]
    fn segmented_phrase_exposes_whole_phrase_alternatives_for_the_wheel() {
        let s = new_session();
        s.focus_in();
        let state = type_str(&s, "nhomttovsalarien");

        assert!(
            state.phrase_candidates.len() >= 2,
            "the wheel needs whole-phrase alternatives, not just focused-word candidates; got {:?}",
            state
                .phrase_candidates
                .iter()
                .map(|candidate| candidate.text.clone())
                .collect::<Vec<_>>()
        );
        assert!(
            state
                .phrase_candidates
                .iter()
                .all(|candidate| candidate.text.ends_with("សាលារៀន")),
            "alternatives should remain whole-phrase readings; got {:?}",
            state
                .phrase_candidates
                .iter()
                .map(|candidate| candidate.text.clone())
                .collect::<Vec<_>>()
        );
    }

    // ── basic composition ─────────────────────────────────────────────────────

    #[test]
    fn letter_input_builds_preedit_and_produces_candidates() {
        let s = new_session();
        s.focus_in();
        let state = type_str(&s, "nhom");
        // "nhom" is a single word; no segmented session → preedit == raw roman input.
        assert_eq!(state.preedit, "nhom");
        assert!(!state.candidates.is_empty(), "nhom must produce at least one candidate");
        assert!(state.commit_text.is_none());
    }

    #[test]
    fn period_input_exposes_khmer_and_latin_punctuation_suggestions() {
        let s = new_session();
        s.focus_in();

        let state = s.process_character(".".to_string());

        let expected = vec![
            "។".to_owned(),
            "៕".to_owned(),
            ".".to_owned(),
            "?".to_owned(),
            "!".to_owned(),
            "…".to_owned(),
        ];
        assert_eq!(state.candidates, expected);
        assert_eq!(
            state
                .phrase_candidates
                .iter()
                .map(|candidate| candidate.text.clone())
                .collect::<Vec<_>>(),
            expected,
            "mobile suggestion surface must receive all period alternatives through phrase_candidates"
        );
    }

    #[test]
    fn backspace_removes_last_raw_preedit_char() {
        let s = new_session();
        s.focus_in();
        type_str(&s, "nhom");
        // "nhom" stays in the flat session, so preedit == composition_raw.
        // After one backspace the raw input shrinks to "nho".
        let state = s.process_backspace();
        assert_eq!(state.preedit, "nho");
        assert!(state.commit_text.is_none());
    }

    #[test]
    fn enter_commits_composition_to_khmer_text() {
        let s = new_session();
        s.focus_in();
        type_str(&s, "nhom");
        let state = s.process_enter();
        let committed = state.commit_text.expect("enter must produce commit_text");
        assert!(!committed.is_empty());
        // All committed characters should be in the Khmer Unicode block (U+1780–U+17FF).
        assert!(
            committed.chars().all(|c| ('\u{1780}'..='\u{17FF}').contains(&c)),
            "committed text must be Khmer Unicode; got {committed:?}"
        );
    }

    // ── digit key behaviour ───────────────────────────────────────────────────

    #[test]
    fn digit_1_outside_composition_commits_khmer_numeral() {
        let s = new_session();
        s.focus_in();
        // '1' → Khmer numeral ១ (U+17E1). The commit fires because
        // "1" is a single keycap with exactly one candidate (the Khmer digit).
        let state = s.process_digit(1);
        assert_eq!(
            state.commit_text.as_deref(),
            Some("១"),
            "digit 1 outside composition must commit Khmer numeral ១"
        );
        assert!(state.preedit.is_empty());
    }

    #[test]
    fn digit_during_composition_does_not_commit() {
        let s = new_session();
        s.focus_in();
        type_str(&s, "nhom");
        // During composition, digit 1 selects the first candidate; it must not
        // auto-commit (that would lose the user's in-progress word).
        let state = s.process_digit(1);
        assert!(
            state.commit_text.is_none(),
            "digit during composition must not commit immediately"
        );
        assert_eq!(
            state.selected_index,
            Some(0u64),
            "digit 1 during composition must keep selected_index = 0"
        );
    }

    // ── segmentation (requires shadow_interactive + SegmentedPreviewMode::Enabled) ──

    #[test]
    fn two_word_input_produces_multiple_segments() {
        let s = new_session();
        s.focus_in();
        // "khnhomtov" → "khnhom" (ខ្ញុំ) + "tov" (ទៅ). The shadow decoder must
        // split this into ≥2 segments; failure here means shadow_interactive is inactive.
        let state = type_str(&s, "khnhomtov");
        assert!(
            state.segments.len() >= 2,
            "khnhomtov must produce ≥2 segments (got {}); \
             check DecoderConfig::shadow_interactive() is active",
            state.segments.len()
        );
    }

    #[test]
    fn each_segment_has_non_empty_input_and_output() {
        let s = new_session();
        s.focus_in();
        let state = type_str(&s, "khnhomtov");
        assert!(!state.segments.is_empty());
        for (i, seg) in state.segments.iter().enumerate() {
            assert!(!seg.input.is_empty(), "segment {i} input must not be empty");
            assert!(!seg.output.is_empty(), "segment {i} output must not be empty");
        }
    }

    // ── segment edit mode ─────────────────────────────────────────────────────

    #[test]
    fn process_tab_enters_segment_edit_mode_on_segment_0() {
        let s = new_session();
        s.focus_in();
        type_str(&s, "khnhomtov");
        let state = s.process_tab();
        assert!(
            state.segment_edit_active,
            "process_tab must set segment_edit_active = true"
        );
        assert_eq!(
            state.segment_edit_index,
            Some(0u64),
            "edit must begin on focused segment 0"
        );
    }

    #[test]
    fn segment_edit_index_equals_focused_segment_after_tab() {
        let s = new_session();
        s.focus_in();
        type_str(&s, "khnhomtov");
        // Move focus to segment 1, then enter edit mode; both indices must agree.
        s.process_right();
        let state = s.process_tab();
        assert!(state.segment_edit_active);
        assert_eq!(
            state.segment_edit_index, state.focused_segment_index,
            "segment_edit_index must match focused_segment_index on tab entry"
        );
    }

    // Tapping the 2nd word then tapping it again must edit the 2nd word. chipTapped used to move
    // focus with process_right, which the session ignores outside edit mode, so a tap could only
    // ever edit the first word.
    #[test]
    fn tapping_a_later_word_twice_edits_that_word() {
        let s = new_session();
        s.focus_in();
        let typed = type_str(&s, "khnhomtov");
        assert!(typed.segments.len() >= 2, "khnhomtov must segment into ≥2 words");

        let focused = s.focus_segment(1);
        assert_eq!(focused.focused_segment_index, Some(1u64), "first tap focuses word 2");
        assert!(!focused.segment_edit_active, "first tap only focuses; it does not edit");

        let editing = s.process_tab();
        assert!(editing.segment_edit_active, "second tap enters edit mode");
        assert_eq!(editing.segment_edit_index, Some(1u64), "edit mode is on word 2");
    }

    #[test]
    fn second_tab_exits_segment_edit_mode() {
        let s = new_session();
        s.focus_in();
        type_str(&s, "khnhomtov");
        s.process_tab();
        let state = s.process_tab();
        assert!(
            !state.segment_edit_active,
            "second process_tab must exit segment edit mode"
        );
        assert!(state.segment_edit_index.is_none());
    }

    // ── CharPick mode ─────────────────────────────────────────────────────────

    #[test]
    fn enter_char_pick_switches_mode_and_clears_composition() {
        let s = new_session();
        type_str(&s, "nhom");

        let state = s.enter_char_pick();

        assert!(state.preedit.is_empty(), "preedit must clear on entering CharPick");
        assert!(state.candidates.is_empty(), "no candidates until a key is typed");
    }

    #[test]
    fn process_character_in_char_pick_mode_returns_relation_candidates() {
        let s = new_session();
        s.enter_char_pick();

        let state = s.process_character("k".to_string());

        assert!(
            state.candidates.iter().any(|c| c == "ក"),
            "candidates must include ក for 'k', got: {:?}",
            state.candidates
        );
        assert!(
            state.candidates.iter().any(|c| c == "្ក"),
            "candidates must include ្ក for 'k', got: {:?}",
            state.candidates
        );
        assert!(state.preedit.is_empty(), "preedit must stay empty in CharPick mode");
        assert!(
            state.commit_text.is_none(),
            "process_character must not commit in CharPick mode"
        );
    }

    #[test]
    fn exit_char_pick_returns_to_roman_mode() {
        let s = new_session();
        s.enter_char_pick();

        s.exit_char_pick();
        let state = s.process_character("k".to_string());

        // Back in Roman mode: 'k' builds a composition, not a char-pick lookup
        assert_eq!(state.preedit, "k", "roman mode preedit must be the typed roman letter");
    }
}
