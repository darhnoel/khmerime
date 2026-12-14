//! Android IME adapter – JNI bridge.
//!
//! Every `#[no_mangle]` function corresponds to a `private external fun` on
//! `com.khmerime.input.KhmerImeSession`. The `ImeSession` is heap-allocated
//! via `Box::into_raw`; Kotlin stores the address as a `Long` (nativeHandle).
//! All session state lives in Rust; Kotlin never inspects it directly.

use std::collections::HashMap;

use jni::objects::{JClass, JObject, JString};
use jni::sys::{jboolean, jint, jlong, jstring};
use jni::JNIEnv;
use khmerime_core::{DecoderConfig, SpanProposalMode, Transliterator};
use khmerime_session::{
    parse_personal_words_tsv, ForgottenPair, ImeSession, ImeSessionOptions, InputMode, NativeKeyEvent, NextWordRow,
    NextWordRowKind, PhraseCandidate, SegmentPreviewEntry, SegmentedPreviewMode, SessionCommand, SessionResult,
    SessionSnapshot, SpellTarget,
};
use khmerime_spell::{spell_layout, SpellEditor, SpellKey, SpellSnapshot, SpellTab};
use serde::{Deserialize, Serialize};

// ── Key constants ─────────────────────────────────────────────────────────────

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

// ── Render state ──────────────────────────────────────────────────────────────

#[derive(Serialize)]
struct RenderState {
    candidates: Vec<String>,
    // Parallel to `candidates`: true for a saved personal word (the UI marks it with a ★).
    candidate_personal: Vec<bool>,
    selected_index: Option<u64>,
    preedit: String,
    segments: Vec<SegmentEntry>,
    focused_segment_index: Option<u64>,
    commit_text: Option<String>,
    segment_edit_active: bool,
    segment_edit_index: Option<u64>,
    // Ranked whole-phrase hypotheses for the Phrase Wheel (ADR-0015). The UI shows the
    // ones other than `selected_phrase_index` (which the strip previews).
    phrase_candidates: Vec<PhraseCandidateJson>,
    selected_phrase_index: u64,
    // Char index of the roman cursor; null when it sits at the end (the usual case).
    roman_cursor: Option<u64>,
}

#[derive(Serialize)]
struct PhraseCandidateJson {
    text: String,
    segments: Vec<SegmentEntry>,
    // True when the model contributed at least one span to this phrase (ADR-0016) — the UI shows a
    // ✦. Phrase-level, same as iOS. Always false for lexicon/fuzzy-only phrases.
    from_model: bool,
    // True iff every span is a real Lexicon target. When a model phrase is NOT verified, the ✦ is
    // drawn red (the unverified/out-of-Lexicon trust warning). Verified model phrases: normal ✦.
    lexicon_verified: bool,
    // True when the phrase is a saved personal word — the UI shows a ★.
    personal: bool,
}

impl From<&PhraseCandidate> for PhraseCandidateJson {
    fn from(candidate: &PhraseCandidate) -> Self {
        PhraseCandidateJson {
            text: candidate.text.clone(),
            segments: candidate
                .segments
                .iter()
                .map(|segment| SegmentEntry {
                    output: segment.output.clone(),
                    input: segment.input.clone(),
                    focused: false,
                })
                .collect(),
            from_model: candidate.from_model,
            lexicon_verified: candidate.lexicon_verified,
            personal: candidate.personal,
        }
    }
}

#[derive(Serialize)]
struct SegmentEntry {
    output: String,
    input: String,
    focused: bool,
}

impl From<&SegmentPreviewEntry> for SegmentEntry {
    fn from(segment: &SegmentPreviewEntry) -> Self {
        SegmentEntry {
            output: segment.output.clone(),
            input: segment.input.clone(),
            focused: segment.focused,
        }
    }
}

fn make_render_state(snapshot: &SessionSnapshot, result: &SessionResult) -> RenderState {
    RenderState {
        candidates: snapshot.candidates.clone(),
        candidate_personal: snapshot.candidate_display.iter().map(|entry| entry.personal).collect(),
        selected_index: snapshot.selected_index.map(|i| i as u64),
        preedit: snapshot.preedit.clone(),
        segments: snapshot.segment_preview.iter().map(SegmentEntry::from).collect(),
        focused_segment_index: snapshot.focused_segment_index.map(|i| i as u64),
        commit_text: result.commit_text.clone(),
        segment_edit_active: snapshot.segment_edit_active,
        segment_edit_index: snapshot.segment_edit_index.map(|i| i as u64),
        phrase_candidates: snapshot
            .phrase_candidates
            .iter()
            .map(PhraseCandidateJson::from)
            .collect(),
        selected_phrase_index: snapshot.selected_phrase_index as u64,
        roman_cursor: snapshot.roman_cursor.map(|i| i as u64),
    }
}

fn render_json(env: &mut JNIEnv, snapshot: &SessionSnapshot, result: &SessionResult) -> jstring {
    let json = serde_json::to_string(&make_render_state(snapshot, result)).expect("render state must serialize");
    let js = env.new_string(&json).expect("new_string must not fail");
    js.into_raw()
}

// ── Session helpers ───────────────────────────────────────────────────────────

// Smart refinement runs after a typing pause, off the keystroke hot path, so it gets a longer
// deadline than the live decoder for one provider inference.
const SMART_REFINE_MAX_LATENCY_MS: u64 = 2_000;

fn smart_refiner_config() -> DecoderConfig {
    let mut config = DecoderConfig::shadow_interactive().with_span_proposal_mode(SpanProposalMode::Model);
    config.wfst_max_latency_ms = SMART_REFINE_MAX_LATENCY_MS;
    config
}

/// Build a fresh Android session. The primary (live) engine is ALWAYS Standard — the keystroke
/// hot path never runs the model. When `smart`, a Model-mode **visible refiner** is attached; it
/// runs only via `refine_with_model` on a debounced pause, off the hot path. The model is inert
/// unless a provider was registered via `khmerime_core::register_span_proposal_provider` (paid
/// build only). Unlike iOS, Android keeps the full SearchIndex (no `no-search-index` feature).
fn build_session(smart: bool) -> ImeSession {
    let live = Transliterator::from_default_data_with_config(
        DecoderConfig::shadow_interactive().with_span_proposal_mode(SpanProposalMode::Disabled),
    )
    .expect("compiled-in lexicon must be valid");
    let mut builder = ImeSession::builder(live, HashMap::new())
        .input_mode(InputMode::Roman)
        .options(ImeSessionOptions {
            segmented_preview: SegmentedPreviewMode::Enabled,
            ..Default::default()
        });
    if smart {
        let refiner = Transliterator::from_default_data_with_config(smart_refiner_config())
            .expect("compiled-in lexicon must be valid");
        builder = builder.visible_refiner(refiner);
    }
    builder.build()
}

/// Toggle Standard/Smart by rebuilding the session in place. Smart attaches the Model-mode visible
/// refiner (the keystroke hot path stays Standard either way). The current composition is reset —
/// this is a settings action, not a mid-typing one. Inert without a registered provider; never panics.
///
/// No-op when already in the requested mode. Rebuilding re-parses the full compiled lexicon (a
/// multi-second, main-thread operation), so this MUST NOT run on every focus — `onStartInput` calls
/// it each time, and without this guard the redundant rebuild blocks the keyboard from drawing.
fn set_model_mode(session: &mut ImeSession, smart: bool) {
    if session.visible_refiner_active() == smart {
        return;
    }
    // Saved personal words, the learned words and the field's learning setting belong to the
    // person, not the engine: carry them into the new session.
    let personal_words = session.personal_words().to_vec();
    let learned_words = session.learned_words_tsv();
    let learning_enabled = session.learning_enabled();
    *session = build_session(smart);
    session.set_personal_words(personal_words);
    session.set_learned_words(&learned_words);
    session.set_learning_enabled(learning_enabled);
}

/// Debounced model refine: re-decode the composition with the Model-mode visible refiner, OFF the
/// keystroke hot path. `expected_raw` is the roman the caller captured when it *scheduled* the
/// refine; the session's staleness guard (`composition_raw != expected_raw`) drops the refine if a
/// keystroke changed the composition in between, so a stale async result never renders over newer
/// input. No-op when empty; inert when Standard or no provider is registered.
fn refine_with_model(session: &mut ImeSession, expected_raw: &str) {
    if !expected_raw.is_empty() {
        session.refine_segmented_with_visible_refiner(expected_raw);
    }
}

// Safety: `handle` must be a pointer produced by `nativeCreate` that has not
// yet been freed by `nativeDestroy`.
unsafe fn session_mut(handle: jlong) -> &'static mut ImeSession {
    &mut *(handle as *mut ImeSession)
}

// ── JNI exports ───────────────────────────────────────────────────────────────

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeCreate(_env: JNIEnv, _obj: JObject) -> jlong {
    // Always Standard on create; the service enables Smart from the saved SmartModePreference via
    // nativeSetModelMode. Inert without a registered provider, so the OSS build stays Standard.
    Box::into_raw(Box::new(build_session(false))) as jlong
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeDestroy(_env: JNIEnv, _obj: JObject, handle: jlong) {
    if handle != 0 {
        unsafe { drop(Box::from_raw(handle as *mut ImeSession)) }
    }
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeFocusIn(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    s.focus_in();
    render_json(&mut env, &s.snapshot(), &SessionResult::default())
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeFocusOut(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    s.focus_out();
    render_json(&mut env, &s.snapshot(), &SessionResult::default())
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessCharacter(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    ch: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let ch_str = env.get_string(&ch).expect("get_string must not fail");
    let keyval = ch_str.to_str().unwrap_or("?").chars().next().unwrap_or('?') as u32;
    let result = s.process_native_key_event(key_event(keyval));
    render_json(&mut env, &s.snapshot(), &result)
}

// Append a roman char WITHOUT the candidate decode. Kotlin keeps the last decoded
// suggestions visible until nativeRecomputeNow supplies current ones after a pause.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessCharacterDeferred(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    ch: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let ch_str = env.get_string(&ch).expect("get_string must not fail");
    let c = ch_str.to_str().unwrap_or("?").chars().next().unwrap_or('?');
    let result = s.process_printable_deferred(c);
    render_json(&mut env, &s.snapshot(), &result)
}

// Run the deferred candidate decode for the current composition (on typing pause).
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeRecomputeNow(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.recompute_now();
    render_json(&mut env, &s.snapshot(), &result)
}

// Move the roman cursor by `delta` chars, clamped to the roman; null at the end.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeMoveRomanCursor(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    delta: jint,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.move_roman_cursor(delta);
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessBackspace(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_native_key_event(key_event(KEY_BACKSPACE));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessSpace(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_native_key_event(key_event(KEY_SPACE));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessEnter(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_native_key_event(key_event(KEY_RETURN));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessLeft(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_native_key_event(key_event(KEY_LEFT));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessRight(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_native_key_event(key_event(KEY_RIGHT));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessTab(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_native_key_event(key_event(KEY_TAB));
    render_json(&mut env, &s.snapshot(), &result)
}

// Focus an absolute segment WITHOUT entering edit mode — the touch keyboard's
// first-tap primitive (no Tab key). See ImeSession::focus_segment.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeFocusSegment(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    index: jint,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = if index >= 0 {
        s.focus_segment(index as usize)
    } else {
        Default::default()
    };
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeProcessDigit(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    n: jint,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let digit = n.clamp(0, 9) as u32;
    let result = s.process_native_key_event(key_event(b'0' as u32 + digit));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeSelectPhrase(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    index: jint,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let result = s.process_command(SessionCommand::SelectPhrase(index.max(0) as usize));
    render_json(&mut env, &s.snapshot(), &result)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeEnterCharPick(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    s.process_command(SessionCommand::SetInputMode(InputMode::CharPick));
    render_json(&mut env, &s.snapshot(), &SessionResult::default())
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeSetModelMode(
    _env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    smart: jboolean,
) {
    let s = unsafe { session_mut(handle) };
    set_model_mode(s, smart != 0);
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeIsModelMode(
    _env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jboolean {
    let s = unsafe { session_mut(handle) };
    s.visible_refiner_active() as jboolean
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeRefineWithModel(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    expected_raw: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let raw = env.get_string(&expected_raw).expect("get_string must not fail");
    refine_with_model(s, &raw.to_string_lossy());
    render_json(&mut env, &s.snapshot(), &SessionResult::default())
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeExitCharPick(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    s.process_command(SessionCommand::SetInputMode(InputMode::Roman));
    render_json(&mut env, &s.snapshot(), &SessionResult::default())
}

// ── Personal words ────────────────────────────────────────────────────────────

// Replace the personal words from the TSV file body (oldest first) and re-render.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeSetPersonalWords(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    tsv: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let tsv: String = env.get_string(&tsv).map(Into::into).unwrap_or_default();
    s.set_personal_words(parse_personal_words_tsv(&tsv));
    render_json(&mut env, &s.snapshot(), &SessionResult::default())
}

// ── Learned words and the next-word row ───────────────────────────────────────

#[derive(Serialize)]
struct NextWordItemJson {
    text: String,
    learned: bool,
}

#[derive(Serialize)]
struct NextWordRowJson {
    kind: &'static str,
    items: Vec<NextWordItemJson>,
}

#[derive(Serialize, Deserialize)]
struct ForgottenPairJson {
    previous: String,
    word: String,
    count: u32,
}

// The row as `{"kind":"start"|"next","items":[{"text":…,"learned":…}]}`.
fn next_word_row_json(row: &NextWordRow) -> String {
    let kind = match row.kind {
        NextWordRowKind::Start => "start",
        NextWordRowKind::Next => "next",
    };
    let json = NextWordRowJson {
        kind,
        items: row
            .items
            .iter()
            .map(|item| NextWordItemJson {
                text: item.text.clone(),
                learned: item.learned,
            })
            .collect(),
    };
    serde_json::to_string(&json).expect("next-word row must serialize")
}

// The forgotten pair as JSON, or "" when nothing was forgotten.
fn forgotten_json(pair: Option<ForgottenPair>) -> String {
    match pair {
        Some(pair) => serde_json::to_string(&ForgottenPairJson {
            previous: pair.previous,
            word: pair.word,
            count: pair.count,
        })
        .expect("forgotten pair must serialize"),
        None => String::new(),
    }
}

// Puts a pair from `forgotten_json` back. JSON that does not parse restores nothing.
fn restore_learned_json(s: &mut ImeSession, json: &str) {
    if let Ok(pair) = serde_json::from_str::<ForgottenPairJson>(json) {
        s.restore_learned(ForgottenPair {
            previous: pair.previous,
            word: pair.word,
            count: pair.count,
        });
    }
}

fn jni_string(env: &mut JNIEnv, value: &JString) -> String {
    env.get_string(value).map(Into::into).unwrap_or_default()
}

fn new_jstring(env: &JNIEnv, value: &str) -> jstring {
    env.new_string(value).expect("new_string must not fail").into_raw()
}

// Replace Learned History and the learned pairs from the learned-words file body.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeSetLearnedWords(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    tsv: JString,
) {
    let s = unsafe { session_mut(handle) };
    let tsv = jni_string(&mut env, &tsv);
    s.set_learned_words(&tsv);
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeLearnedWordsTsv(
    env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    new_jstring(&env, &s.learned_words_tsv())
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeTakeLearnedChanged(
    _env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jboolean {
    let s = unsafe { session_mut(handle) };
    s.take_learned_changed() as jboolean
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeSetLearningEnabled(
    _env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    enabled: jboolean,
) {
    let s = unsafe { session_mut(handle) };
    s.set_learning_enabled(enabled != 0);
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeNextWordRow(
    env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    new_jstring(&env, &next_word_row_json(&s.next_word_row()))
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeNextWordRowForText(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    text: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let text = jni_string(&mut env, &text);
    new_jstring(&env, &next_word_row_json(&s.next_word_row_for_text(&text)))
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeAcceptPrediction(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    word: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let word = jni_string(&mut env, &word);
    new_jstring(&env, &next_word_row_json(&s.accept_prediction(&word)))
}

// The forgotten pair as JSON, or "" when `word` had no learned pair.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeForgetLearned(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    word: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let word = jni_string(&mut env, &word);
    new_jstring(&env, &forgotten_json(s.forget_learned(&word)))
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeRestoreLearned(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    json: JString,
) {
    let s = unsafe { session_mut(handle) };
    let json = jni_string(&mut env, &json);
    restore_learned_json(s, &json);
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeClearLearned(
    _env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) {
    let s = unsafe { session_mut(handle) };
    s.clear_learned();
}

#[derive(Serialize)]
struct SpellTargetJson {
    segment_index: Option<u64>,
    roman: String,
    initial: String,
}

impl From<SpellTarget> for SpellTargetJson {
    fn from(target: SpellTarget) -> Self {
        SpellTargetJson {
            segment_index: target.segment_index.map(|i| i as u64),
            roman: target.roman,
            initial: target.initial,
        }
    }
}

// The word the spelling screen opens on, as JSON, or the string "null" when nothing is composing.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeSpellTarget(
    env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let json = serde_json::to_string(&s.spell_target().map(SpellTargetJson::from)).expect("target must serialize");
    env.new_string(&json).expect("new_string must not fail").into_raw()
}

// Apply a spelled word. `segment_index` -1 means the whole composition.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerImeSession_nativeFinishSpell(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    segment_index: jint,
    roman: JString,
    initial: JString,
    khmer: JString,
) -> jstring {
    let s = unsafe { session_mut(handle) };
    let roman: String = env.get_string(&roman).map(Into::into).unwrap_or_default();
    let initial: String = env.get_string(&initial).map(Into::into).unwrap_or_default();
    let khmer: String = env.get_string(&khmer).map(Into::into).unwrap_or_default();
    let target = SpellTarget {
        segment_index: usize::try_from(segment_index).ok(),
        roman,
        initial,
    };
    let result = s.finish_spell(&target, &khmer);
    render_json(&mut env, &s.snapshot(), &result)
}

// ── Spelling editor ───────────────────────────────────────────────────────────

#[derive(Serialize)]
struct SpellSyllableJson {
    start: u64,
    end: u64,
    text: String,
}

#[derive(Serialize)]
struct SpellSnapshotJson {
    text: String,
    cursor: u64,
    tab: u8,
    coeng_armed: bool,
    syllables: Vec<SpellSyllableJson>,
    selected_syllable: Option<u64>,
    parts: Vec<String>,
    selected_part: Option<u64>,
    can_save: bool,
}

fn tab_index(tab: SpellTab) -> u8 {
    match tab {
        SpellTab::Consonants => 0,
        SpellTab::Vowels => 1,
        SpellTab::Others => 2,
    }
}

fn tab_from_index(index: jint) -> SpellTab {
    match index {
        1 => SpellTab::Vowels,
        2 => SpellTab::Others,
        _ => SpellTab::Consonants,
    }
}

impl From<&SpellSnapshot> for SpellSnapshotJson {
    fn from(snapshot: &SpellSnapshot) -> Self {
        SpellSnapshotJson {
            text: snapshot.text.clone(),
            cursor: snapshot.cursor as u64,
            tab: tab_index(snapshot.tab),
            coeng_armed: snapshot.coeng_armed,
            syllables: snapshot
                .syllables
                .iter()
                .map(|syllable| SpellSyllableJson {
                    start: syllable.start as u64,
                    end: syllable.end as u64,
                    text: syllable.text.clone(),
                })
                .collect(),
            selected_syllable: snapshot.selected_syllable.map(|i| i as u64),
            parts: snapshot.parts.clone(),
            selected_part: snapshot.selected_part.map(|i| i as u64),
            can_save: snapshot.can_save,
        }
    }
}

#[derive(Serialize)]
struct SpellKeyJson {
    text: Option<String>,
    kind: &'static str,
    width: u8,
}

fn layout_json(tab: jint) -> Vec<Vec<SpellKeyJson>> {
    spell_layout(tab_from_index(tab))
        .into_iter()
        .map(|row| {
            row.keys
                .into_iter()
                .map(|(key, width)| match key {
                    SpellKey::Text(text) => SpellKeyJson {
                        text: Some(text),
                        kind: "text",
                        width,
                    },
                    SpellKey::Coeng => SpellKeyJson {
                        text: None,
                        kind: "coeng",
                        width,
                    },
                    SpellKey::Backspace => SpellKeyJson {
                        text: None,
                        kind: "backspace",
                        width,
                    },
                })
                .collect()
        })
        .collect()
}

fn spell_json(env: &mut JNIEnv, editor: &SpellEditor) -> jstring {
    let json = serde_json::to_string(&SpellSnapshotJson::from(&editor.snapshot())).expect("snapshot must serialize");
    env.new_string(&json).expect("new_string must not fail").into_raw()
}

// Safety: `handle` must be a pointer produced by `KhmerSpellEditor.nativeCreate` that has not
// yet been freed by `nativeDestroy`.
unsafe fn editor_mut(handle: jlong) -> &'static mut SpellEditor {
    &mut *(handle as *mut SpellEditor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeCreate(
    mut env: JNIEnv,
    _obj: JObject,
    initial: JString,
) -> jlong {
    let initial: String = env.get_string(&initial).map(Into::into).unwrap_or_default();
    Box::into_raw(Box::new(SpellEditor::new(&initial))) as jlong
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeDestroy(_env: JNIEnv, _obj: JObject, handle: jlong) {
    if handle != 0 {
        unsafe { drop(Box::from_raw(handle as *mut SpellEditor)) }
    }
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeSnapshot(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativePress(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    text: JString,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    let text: String = env.get_string(&text).map(Into::into).unwrap_or_default();
    editor.press(&text);
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeToggleCoeng(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.toggle_coeng();
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeBackspace(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.backspace();
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeSetTab(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    tab: jint,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.set_tab(tab_from_index(tab));
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeSetCursor(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    index: jint,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.set_cursor(index.max(0) as usize);
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeSelectSyllable(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    index: jint,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.select_syllable(index.max(0) as usize);
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeSelectPart(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
    index: jint,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.select_part(index.max(0) as usize);
    spell_json(&mut env, editor)
}

#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeClearSelection(
    mut env: JNIEnv,
    _obj: JObject,
    handle: jlong,
) -> jstring {
    let editor = unsafe { editor_mut(handle) };
    editor.clear_selection();
    spell_json(&mut env, editor)
}

// Static: the key rows of one tab (0 Consonants, 1 Vowels, 2 Others) as JSON.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_KhmerSpellEditor_nativeLayout(
    env: JNIEnv,
    _class: JClass,
    tab: jint,
) -> jstring {
    let json = serde_json::to_string(&layout_json(tab)).expect("layout must serialize");
    env.new_string(&json).expect("new_string must not fail").into_raw()
}

#[cfg(test)]
mod tests {
    use super::*;
    use khmerime_session::PersonalWord;

    #[test]
    fn render_state_carries_the_roman_cursor() {
        let mut s = build_session(false);
        s.focus_in();
        type_str(&mut s, "abc");
        let at_end = make_render_state(&s.snapshot(), &SessionResult::default());
        assert_eq!(at_end.roman_cursor, None);

        let result = s.move_roman_cursor(-1);
        let moved = make_render_state(&s.snapshot(), &result);
        assert_eq!(moved.roman_cursor, Some(2));
        let json = serde_json::to_string(&moved).expect("render state must serialize");
        assert!(json.contains("\"roman_cursor\":2"), "json: {json}");
    }

    #[test]
    fn next_word_row_json_shape() {
        let mut s = build_session(false);
        s.set_learned_words("p\t<s>\tខ្ញុំ\t2\n");
        let row = s.next_word_row_for_text("");
        let json: serde_json::Value = serde_json::from_str(&next_word_row_json(&row)).expect("row must be JSON");
        assert_eq!(json["kind"], "start");
        let items = json["items"].as_array().expect("items must be an array");
        assert!(!items.is_empty());
        assert_eq!(items[0]["text"], "ខ្ញុំ");
        assert_eq!(items[0]["learned"], true);
        assert!(items.iter().skip(1).all(|item| item["learned"] == false));

        let cleared: serde_json::Value =
            serde_json::from_str(&next_word_row_json(&build_session(false).next_word_row())).expect("row must be JSON");
        assert_eq!(cleared["kind"], "start");
        assert!(!cleared["items"].as_array().expect("items must be an array").is_empty());
    }

    #[test]
    fn forget_json_empty_when_nothing_learned() {
        let mut s = build_session(false);
        s.next_word_row_for_text("");
        assert_eq!(forgotten_json(s.forget_learned("ខ្ញុំ")), "");
    }

    #[test]
    fn forget_then_restore_round_trips_through_json() {
        let mut s = build_session(false);
        s.set_learned_words("p\t<s>\tខ្ញុំ\t3\n");
        s.next_word_row_for_text("");
        let json = forgotten_json(s.forget_learned("ខ្ញុំ"));
        assert_eq!(json, r#"{"previous":"<s>","word":"ខ្ញុំ","count":3}"#);
        assert_eq!(s.learned_words_tsv(), "");

        restore_learned_json(&mut s, &json);
        assert_eq!(s.learned_words_tsv(), "p\t<s>\tខ្ញុំ\t3\n");
        restore_learned_json(&mut s, "not json");
    }

    #[test]
    fn smart_session_attaches_a_model_visible_refiner() {
        let standard = build_session(false);
        assert!(
            !standard.visible_refiner_active(),
            "Standard must have no model refiner"
        );

        let smart = build_session(true);
        assert!(
            smart.visible_refiner_active(),
            "Smart must attach the Model-mode visible refiner"
        );
    }

    #[test]
    fn set_model_mode_swaps_the_session_in_place() {
        let mut s = build_session(false);
        set_model_mode(&mut s, true);
        assert!(s.visible_refiner_active(), "set_model_mode(true) must enable Smart");
        set_model_mode(&mut s, false);
        assert!(
            !s.visible_refiner_active(),
            "set_model_mode(false) must return to Standard"
        );
    }

    // Regression: onStartInput calls set_model_mode on every focus. A same-mode call must NOT rebuild
    // the session (rebuilding re-parses the full lexicon on the main thread — the keyboard-load lag).
    // Proxy for "did not rebuild": an in-progress composition survives a same-mode call, but a
    // mode-change resets it.
    #[test]
    fn set_model_mode_same_mode_does_not_rebuild() {
        let mut s = build_session(false);
        s.focus_in();
        type_str(&mut s, "nhom");
        assert_eq!(s.snapshot().preedit, "nhom");

        set_model_mode(&mut s, false); // same mode → must be a no-op
        assert_eq!(
            s.snapshot().preedit,
            "nhom",
            "same-mode set_model_mode must not rebuild (composition must survive)"
        );

        set_model_mode(&mut s, true); // mode change → rebuild, composition resets
        assert_eq!(
            s.snapshot().preedit,
            "",
            "mode-change set_model_mode rebuilds the session (composition resets)"
        );
    }

    #[test]
    fn set_model_mode_keeps_personal_words() {
        let mut s = build_session(false);
        let words = vec![
            PersonalWord {
                roman: "meyli".into(),
                khmer: "ម៉ីលិ".into(),
            },
            PersonalWord {
                roman: "sorali".into(),
                khmer: "សុរាលិ".into(),
            },
        ];
        s.set_personal_words(words.clone());

        set_model_mode(&mut s, true);
        assert_eq!(s.personal_words(), words.as_slice());
        set_model_mode(&mut s, false);
        assert_eq!(s.personal_words(), words.as_slice());
    }

    #[test]
    fn set_model_mode_keeps_learned_words_and_learning_setting() {
        let mut s = build_session(false);
        let learned = "h\tខ្ញុំ\t2\np\tខ្ញុំ\tទៅ\t3\n";
        s.set_learned_words(learned);
        s.set_learning_enabled(false);

        set_model_mode(&mut s, true);

        assert_eq!(s.learned_words_tsv(), learned);
        assert!(!s.learning_enabled());
    }

    #[test]
    fn spell_snapshot_json_uses_snake_case_fields() {
        let mut editor = SpellEditor::new("ម៉ែលី");
        editor.select_syllable(0);
        editor.select_part(2);
        let json = serde_json::to_value(SpellSnapshotJson::from(&editor.snapshot())).unwrap();
        assert_eq!(json["text"], "ម៉ែលី");
        assert_eq!(json["tab"], 0);
        assert_eq!(json["coeng_armed"], false);
        assert_eq!(json["selected_syllable"], 0);
        assert_eq!(json["selected_part"], 2);
        assert_eq!(json["syllables"][1]["text"], "លី");
        assert_eq!(json["parts"][2], "ែ");
        assert_eq!(json["can_save"], true);
    }

    #[test]
    fn layout_json_first_consonant_row_has_ten_keys() {
        let rows = layout_json(0);
        assert_eq!(rows[0].len(), 10);
        let last = rows[3].last().unwrap();
        assert_eq!(serde_json::to_value(last).unwrap()["kind"], "backspace");
    }

    #[test]
    fn personal_words_surface_as_flagged_candidates() {
        let mut s = build_session(false);
        s.set_personal_words(vec![PersonalWord {
            roman: "meyli".into(),
            khmer: "ម៉ីលិ".into(),
        }]);
        s.focus_in();
        type_str(&mut s, "meyli");
        let snapshot = s.snapshot();
        let state = make_render_state(&snapshot, &SessionResult::default());
        assert_eq!(state.candidates.len(), state.candidate_personal.len());
        assert!(state.candidate_personal[0]);
        assert_eq!(state.candidates[0], "ម៉ីលិ");
        assert!(state.phrase_candidates[0].personal);
    }

    fn type_str(s: &mut ImeSession, text: &str) {
        for ch in text.chars() {
            s.process_native_key_event(key_event(ch as u32));
        }
    }

    #[test]
    fn refine_with_model_drops_stale_raw() {
        let mut s = build_session(true);
        s.focus_in();
        type_str(&mut s, "nhom");
        assert_eq!(s.snapshot().preedit, "nhom");
        // Scheduled against "nho" but composition is now "nhom" -> guard drops it, preedit intact.
        refine_with_model(&mut s, "nho");
        assert_eq!(
            s.snapshot().preedit,
            "nhom",
            "stale refine must not disturb the current composition"
        );
    }
}

// ── English suggestions ───────────────────────────────────────────────────────

// English-mode word completions (stateless; see khmerime_core::english). Returned
// as one newline-separated string so no Java array crosses JNI; words never
// contain newlines. Backs `com.khmerime.input.EnglishSuggest.nativeCompletions`.
#[no_mangle]
pub extern "C" fn Java_com_khmerime_input_EnglishSuggest_nativeCompletions(
    mut env: JNIEnv,
    _obj: JObject,
    typed: JString,
    limit: jint,
) -> jstring {
    let typed: String = env.get_string(&typed).map(Into::into).unwrap_or_default();
    let words = khmerime_core::english_completions(&typed, limit.max(0) as usize);
    env.new_string(words.join("\n"))
        .expect("new_string must not fail")
        .into_raw()
}
