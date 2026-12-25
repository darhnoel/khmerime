use std::io::{BufRead, BufReader, Write};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::time::{Duration, Instant};

use serde_json::Value;

const KEYPRESS_P95_BUDGET: Duration = Duration::from_millis(20);
const KEYPRESS_MAX_BUDGET: Duration = Duration::from_millis(50);

#[derive(Clone, Copy)]
struct LatencyInput {
    label: &'static str,
    text: &'static str,
}

const LEXICON_TOKEN_LATENCY_INPUTS: &[LatencyInput] = &[
    LatencyInput {
        label: "short:ka",
        text: "ka",
    },
    LatencyInput {
        label: "token:khmer",
        text: "khmer",
    },
    LatencyInput {
        label: "token:khnhom",
        text: "khnhom",
    },
];

const COMPOSITION_PHRASE_LATENCY_INPUTS: &[LatencyInput] = &[
    LatencyInput {
        label: "phrase:khnhomttov",
        text: "khnhomttov",
    },
    LatencyInput {
        label: "phrase:gettengos",
        text: "gettengos",
    },
    LatencyInput {
        label: "phrase:jeanggettengos",
        text: "jeanggettengos",
    },
    LatencyInput {
        label: "phrase:nihjeasnadaiborkbrae",
        text: "nihjeasnadaiborkbrae",
    },
];

#[derive(Debug)]
struct LatencySummary {
    count: usize,
    p50: Duration,
    p95: Duration,
    max: Duration,
    max_label: String,
}

fn bridge_path() -> &'static str {
    env!("CARGO_BIN_EXE_khmerime_ibus_bridge")
}

fn spawn_bridge() -> (Child, ChildStdin, BufReader<std::process::ChildStdout>) {
    spawn_bridge_with_args(&[])
}

fn spawn_bridge_with_args(args: &[&str]) -> (Child, ChildStdin, BufReader<std::process::ChildStdout>) {
    let mut command = Command::new(bridge_path());
    command.args(args);
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .expect("spawn bridge");
    let stdin = child.stdin.take().expect("stdin");
    let stdout = child.stdout.take().expect("stdout");
    (child, stdin, BufReader::new(stdout))
}

fn spawn_full_bridge() -> (Child, ChildStdin, BufReader<std::process::ChildStdout>) {
    spawn_bridge_with_args(&["--synchronous-full-startup"])
}

fn spawn_full_bridge_deferred_preview() -> (Child, ChildStdin, BufReader<std::process::ChildStdout>) {
    spawn_bridge_with_args(&["--synchronous-full-startup", "--deferred-segmented-preview"])
}

/// The bridge as the IBus adapter actually launches it — `--deferred-segmented-preview` — with
/// the in-tree deterministic span-proposal provider armed. `static-test` keeps this runnable in
/// the public build: no model, no private crate, but the same `SpanProposalMode` code path a real
/// provider takes.
fn spawn_deferred_bridge_with_span_proposals() -> (Child, ChildStdin, BufReader<std::process::ChildStdout>) {
    let mut command = Command::new(bridge_path());
    command
        .args(["--synchronous-full-startup", "--deferred-segmented-preview"])
        .env("KHMERIME_SPAN_PROPOSALS", "static-test");
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .expect("spawn bridge");
    let stdin = child.stdin.take().expect("stdin");
    let stdout = child.stdout.take().expect("stdout");
    (child, stdin, BufReader::new(stdout))
}

fn send_command(stdin: &mut impl Write, command: &str) {
    writeln!(stdin, "{command}").expect("write command");
    stdin.flush().expect("flush command");
}

fn read_response(stdout: &mut BufReader<impl std::io::Read>) -> Value {
    let mut line = String::new();
    stdout.read_line(&mut line).expect("read response");
    serde_json::from_str(line.trim()).expect("valid json response")
}

fn read_timed_response(stdout: &mut BufReader<impl std::io::Read>, started: Instant) -> (Value, Duration) {
    let response = read_response(stdout);
    (response, started.elapsed())
}

fn shutdown_and_assert_ok(mut child: Child, stdin: &mut ChildStdin, stdout: &mut BufReader<impl std::io::Read>) {
    send_command(stdin, r#"{"cmd":"shutdown"}"#);
    let _ = read_response(stdout);
    let status = child.wait().expect("bridge exit");
    assert!(status.success());
}

fn send_ascii_text(stdin: &mut impl Write, stdout: &mut BufReader<impl std::io::Read>, text: &str) {
    for ch in text.chars() {
        send_command(
            stdin,
            &format!(
                r#"{{"cmd":"process_key_event","keyval":{},"keycode":0,"state":0}}"#,
                ch as u32
            ),
        );
        let _ = read_response(stdout);
    }
}

fn reset_bridge_composition(stdin: &mut impl Write, stdout: &mut BufReader<impl std::io::Read>) {
    send_command(stdin, r#"{"cmd":"reset"}"#);
    let response = read_response(stdout);
    assert_eq!(response["snapshot"]["raw_preedit"], Value::String(String::new()));
}

fn measure_latency_inputs(
    stdin: &mut impl Write,
    stdout: &mut BufReader<impl std::io::Read>,
    inputs: &[LatencyInput],
) -> Vec<(Duration, String)> {
    let mut measurements = Vec::new();

    for input in inputs {
        reset_bridge_composition(stdin, stdout);
        let mut expected_raw = String::new();

        for ch in input.text.chars() {
            expected_raw.push(ch);
            let command = format!(
                r#"{{"cmd":"process_key_event","keyval":{},"keycode":0,"state":0}}"#,
                ch as u32
            );

            let started = Instant::now();
            send_command(stdin, &command);
            let (response, elapsed) = read_timed_response(stdout, started);

            assert_eq!(response["consumed"], Value::Bool(true), "input {}", input.label);
            assert_eq!(
                response["snapshot"]["raw_preedit"],
                Value::String(expected_raw.clone()),
                "input {}",
                input.label
            );
            measurements.push((elapsed, format!("{}:{ch}", input.label)));
        }
    }

    measurements
}

fn measure_standard_latency_set(stdin: &mut impl Write, stdout: &mut BufReader<impl std::io::Read>) -> LatencySummary {
    let mut measurements = measure_latency_inputs(stdin, stdout, LEXICON_TOKEN_LATENCY_INPUTS);
    measurements.extend(measure_latency_inputs(stdin, stdout, COMPOSITION_PHRASE_LATENCY_INPUTS));
    summarize_latencies(measurements)
}

fn summarize_latencies(mut measurements: Vec<(Duration, String)>) -> LatencySummary {
    assert!(!measurements.is_empty());
    measurements.sort_by_key(|(elapsed, _)| *elapsed);
    let count = measurements.len();
    let p50 = measurements[percentile_index(count, 50)].0;
    let p95 = measurements[percentile_index(count, 95)].0;
    let (max, max_label) = measurements[count - 1].clone();
    LatencySummary {
        count,
        p50,
        p95,
        max,
        max_label,
    }
}

fn percentile_index(count: usize, percentile: usize) -> usize {
    ((count * percentile).div_ceil(100)).saturating_sub(1)
}

fn assert_keypress_latency_budget(mode: &str, summary: &LatencySummary) {
    println!(
        "{mode} keypress latency: count={} p50={:.2?} p95={:.2?} max={:.2?} max_label={}",
        summary.count, summary.p50, summary.p95, summary.max, summary.max_label
    );
    assert!(
        summary.p95 <= KEYPRESS_P95_BUDGET,
        "{mode} p95 keypress latency {:.2?} exceeded {:.2?}; summary={summary:?}",
        summary.p95,
        KEYPRESS_P95_BUDGET
    );
    assert!(
        summary.max <= KEYPRESS_MAX_BUDGET,
        "{mode} max keypress latency {:.2?} exceeded {:.2?}; summary={summary:?}",
        summary.max,
        KEYPRESS_MAX_BUDGET
    );
}

#[test]
fn bridge_defaults_to_roman_input_mode() {
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let response = read_response(&mut stdout);
    assert_eq!(response["snapshot"]["input_mode"], Value::String("roman".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_phase_a_snapshot_is_available_without_full_warmup() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--disable-full-warmup"]);

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let response = read_response(&mut stdout);
    assert_eq!(response["readiness"], Value::String("phase_a".to_owned()));
    assert_eq!(response["snapshot"]["input_mode"], Value::String("roman".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_phase_a_candidates_do_not_enable_segmented_preview() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--disable-full-warmup"]);

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let response = read_response(&mut stdout);
    assert_eq!(response["readiness"], Value::String("phase_a".to_owned()));
    assert_eq!(
        response["snapshot"]["raw_preedit"],
        Value::String("nihjeasnadaiborkbrae".to_owned())
    );
    assert!(response["snapshot"]["candidates"]
        .as_array()
        .map(|items| !items.is_empty())
        .unwrap_or(false));
    assert_eq!(response["snapshot"]["segmented_active"], Value::Bool(false));
    assert_eq!(response["snapshot"]["segment_preview"], Value::Array(Vec::new()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
#[ignore = "manual local latency budget; run with --ignored --nocapture"]
fn bridge_phase_a_keypress_latency_stays_within_local_budget() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--disable-full-warmup"]);

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    let summary = measure_standard_latency_set(&mut stdin, &mut stdout);
    assert_keypress_latency_budget("phase-a", &summary);

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
#[ignore = "manual local latency budget; run with --ignored --nocapture"]
fn bridge_full_mode_keypress_latency_stays_within_local_budget() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge_deferred_preview();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    let summary = measure_standard_latency_set(&mut stdin, &mut stdout);
    assert_keypress_latency_budget("full-mode", &summary);

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_can_start_in_nida_input_mode() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--initial-input-mode", "nida"]);

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let response = read_response(&mut stdout);
    assert_eq!(response["snapshot"]["input_mode"], Value::String("nida".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_toggle_input_mode_clears_composition() {
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "jea");

    send_command(&mut stdin, r#"{"cmd":"toggle_input_mode"}"#);
    let response = read_response(&mut stdout);
    assert_eq!(response["consumed"], Value::Bool(true));
    assert_eq!(response["snapshot"]["input_mode"], Value::String("nida".to_owned()));
    assert_eq!(response["snapshot"]["raw_preedit"], Value::String(String::new()));
    assert_eq!(response["snapshot"]["candidates"], Value::Array(Vec::<Value>::new()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_input_mode_survives_focus_changes() {
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_command(&mut stdin, r#"{"cmd":"toggle_input_mode"}"#);
    let _ = read_response(&mut stdout);

    for command in [r#"{"cmd":"focus_out"}"#, r#"{"cmd":"focus_in"}"#] {
        send_command(&mut stdin, command);
        let response = read_response(&mut stdout);
        assert_eq!(response["snapshot"]["input_mode"], Value::String("nida".to_owned()));
    }

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_nida_mode_commits_direct_khmer_key() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--initial-input-mode", "nida"]);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":107,"keycode":37,"state":0}"#,
    );
    let response = read_response(&mut stdout);
    assert_eq!(response["consumed"], Value::Bool(true));
    assert_eq!(response["commit_text"], Value::String("ក".to_owned()));
    assert_eq!(response["snapshot"]["raw_preedit"], Value::String(String::new()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_nida_mode_does_not_treat_caps_uppercase_as_shift() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--initial-input-mode", "nida"]);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65,"keycode":30,"state":0}"#,
    );
    let response = read_response(&mut stdout);
    assert_eq!(response["consumed"], Value::Bool(true));
    assert_eq!(response["commit_text"], Value::String("ា".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_nida_mode_uses_nida_xml_shift_space_mapping() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--initial-input-mode", "nida"]);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":32,"keycode":57,"state":1}"#,
    );
    let response = read_response(&mut stdout);
    assert_eq!(response["consumed"], Value::Bool(true));
    assert_eq!(response["commit_text"], Value::String(" ".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_nida_mode_uses_evdev_top_letter_row() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--initial-input-mode", "nida"]);
    let keys = [
        (113, 16, "ឆ"),
        (119, 17, "ឹ"),
        (101, 18, "េ"),
        (114, 19, "រ"),
        (116, 20, "ត"),
        (121, 21, "យ"),
        (117, 22, "ុ"),
        (105, 23, "ិ"),
        (111, 24, "ោ"),
        (112, 25, "ផ"),
    ];

    for (keyval, keycode, expected) in keys {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":{keycode},"state":0}}"#),
        );
        let response = read_response(&mut stdout);
        assert_eq!(response["consumed"], Value::Bool(true));
        assert_eq!(response["commit_text"], Value::String(expected.to_owned()));
    }

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_nida_mode_does_not_map_backspace_or_enter_evdev_keycodes() {
    let (child, mut stdin, mut stdout) = spawn_bridge_with_args(&["--initial-input-mode", "nida"]);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65288,"keycode":14,"state":0}"#,
    );
    let backspace = read_response(&mut stdout);
    assert_eq!(backspace["consumed"], Value::Bool(false));
    assert_eq!(backspace["commit_text"], Value::Null);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":28,"state":0}"#,
    );
    let enter = read_response(&mut stdout);
    assert_eq!(enter["consumed"], Value::Bool(false));
    assert_eq!(enter["commit_text"], Value::Null);

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_auto_commits_backtick_as_single_keycap() {
    // A backtick has no Khmer candidate. Since `is_single_keycap_char` widened to every non-alpha
    // ASCII graphic, a lone backtick is a single-keycap auto-commit: it commits its raw self
    // immediately on the keystroke, no Enter needed and no preedit accumulated (like a digit →
    // Khmer numeral). Mirrors the macOS `session_auto_commits_backtick_as_single_keycap` test.
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":96,"keycode":0,"state":0}"#,
    );
    let commit_response = read_response(&mut stdout);
    assert_eq!(commit_response["commit_text"], Value::String("`".to_owned()));
    assert_eq!(commit_response["consumed"], Value::Bool(true));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_commits_single_keycap_digit_immediately() {
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":49,"keycode":0,"state":0}"#,
    );
    let response = read_response(&mut stdout);
    assert_eq!(response["consumed"], Value::Bool(true));
    assert_eq!(response["commit_text"], Value::String("១".to_owned()));
    assert_eq!(response["history_changed"], Value::Bool(false));
    assert_eq!(response["snapshot"]["preedit"], Value::String(String::new()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_tracks_cursor_location_callback() {
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(
        &mut stdin,
        r#"{"cmd":"set_cursor_location","x":12,"y":34,"width":56,"height":78}"#,
    );
    let response = read_response(&mut stdout);
    assert_eq!(response["snapshot"]["cursor_location"]["x"], Value::from(12));
    assert_eq!(response["snapshot"]["cursor_location"]["y"], Value::from(34));
    assert_eq!(response["snapshot"]["cursor_location"]["width"], Value::from(56));
    assert_eq!(response["snapshot"]["cursor_location"]["height"], Value::from(78));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_exposes_candidate_display_metadata() {
    let (child, mut stdin, mut stdout) = spawn_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    for keyval in ['j' as u32, 'e' as u32, 'a' as u32] {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":0,"state":0}}"#),
        );
        let _ = read_response(&mut stdout);
    }

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let snapshot = read_response(&mut stdout);
    let candidates = snapshot["snapshot"]["candidates"]
        .as_array()
        .expect("candidates should be an array");
    let display = snapshot["snapshot"]["candidate_display"]
        .as_array()
        .expect("candidate_display should be an array");
    assert_eq!(display.len(), candidates.len());
    assert!(display.iter().any(|entry| entry["recommended"] == Value::Bool(true)));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_supports_segment_focus_and_full_phrase_commit() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    for keyval in [107, 104, 110, 104, 111, 109, 116, 111, 118] {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":0,"state":0}}"#),
        );
        let _ = read_response(&mut stdout);
    }

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let snapshot = read_response(&mut stdout);
    assert_eq!(snapshot["snapshot"]["segmented_active"], Value::Bool(true));
    assert_eq!(snapshot["snapshot"]["focused_segment_index"], Value::from(0));
    assert_eq!(
        snapshot["snapshot"]["raw_preedit"],
        Value::String("khnhomtov".to_owned())
    );
    assert!(snapshot["snapshot"]["segment_preview"]
        .as_array()
        .map(|items| !items.is_empty())
        .unwrap_or(false));

    // Tab (65289) enters Segment Edit Mode on segment 0; only then does Right move focus
    // (ADR macos-imk 0004 — pre-Tab arrows are inert so the first Tab lands on segment 0).
    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65289,"keycode":0,"state":0}"#,
    );
    let _ = read_response(&mut stdout);
    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65363,"keycode":0,"state":0}"#,
    );
    let moved = read_response(&mut stdout);
    assert_eq!(moved["consumed"], Value::Bool(true));
    assert_eq!(moved["snapshot"]["focused_segment_index"], Value::from(1));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":0,"state":0}"#,
    );
    let committed = read_response(&mut stdout);
    let commit_text = committed["commit_text"]
        .as_str()
        .expect("commit text should be present");
    assert!(!commit_text.is_empty());
    assert_ne!(commit_text, "khnhomtov");

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_snapshot_exposes_phrase_candidates_for_the_phrase_level() {
    // The Phrase level of the Candidate Surface renders whole-composition
    // hypotheses, not the focused segment's words. They must reach Python.
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    let mut last = Value::Null;
    for keyval in [107, 104, 110, 104, 111, 109, 116, 111, 118] {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":0,"state":0}}"#),
        );
        last = read_response(&mut stdout);
    }

    let phrases = last["snapshot"]["phrase_candidates"]
        .as_array()
        .expect("phrase_candidates must be serialized to the adapter");
    assert!(
        !phrases.is_empty(),
        "a multi-word composition should yield phrase candidates"
    );
    assert!(
        last["snapshot"]["selected_phrase_index"].is_number(),
        "selected_phrase_index drives which row the lookup table highlights"
    );
    // Each phrase carries its own segmentation, which is what makes it a whole-phrase
    // reading rather than a word candidate.
    assert!(phrases[0]["text"].as_str().is_some_and(|text| !text.is_empty()));
    let segments = phrases[0]["segments"]
        .as_array()
        .expect("each phrase must serialize its segmentation");
    assert!(!segments.is_empty());
    assert!(
        segments.iter().all(|segment| segment["roman_hints"].is_array()),
        "each phrase segment must carry its own canonical roman variants to Python"
    );

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_select_phrase_switches_the_previewed_phrase() {
    // Rendering phrase rows without a way to pick one is a half-feature, so the
    // bridge exposes SessionCommand::SelectPhrase as its own command.
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    let mut last = Value::Null;
    for keyval in [107, 104, 110, 104, 111, 109, 116, 111, 118] {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":0,"state":0}}"#),
        );
        last = read_response(&mut stdout);
    }

    let phrase_count = last["snapshot"]["phrase_candidates"]
        .as_array()
        .map(|items| items.len())
        .unwrap_or(0);
    if phrase_count < 2 {
        // Selection needs an alternative to switch to; without one there is
        // nothing to assert and the fixture lexicon decides how many exist.
        shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
        return;
    }

    send_command(&mut stdin, r#"{"cmd":"select_phrase","index":1}"#);
    let selected = read_response(&mut stdout);

    assert_eq!(selected["ok"], Value::Bool(true));
    assert_eq!(
        selected["snapshot"]["selected_phrase_index"],
        Value::from(1),
        "selecting a phrase must move the preview to that hypothesis"
    );
    assert_eq!(
        selected["snapshot"]["segmented_active"],
        Value::Bool(true),
        "the selected phrase becomes the active Segmented Session"
    );

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_select_phrase_out_of_range_is_ignored_not_fatal() {
    // Python maps a visible row back to a session index; a stale snapshot could
    // send an index that no longer exists. That must not kill the bridge.
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    send_command(&mut stdin, r#"{"cmd":"select_phrase","index":99}"#);
    let response = read_response(&mut stdout);
    assert_eq!(response["ok"], Value::Bool(true));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_snapshot_exposes_segment_edit_mode_fields() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    for keyval in [107, 104, 110, 104, 111, 109, 116, 111, 118] {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":0,"state":0}}"#),
        );
        let _ = read_response(&mut stdout);
    }

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65289,"keycode":0,"state":0}"#,
    );
    let tab = read_response(&mut stdout);

    assert_eq!(tab["consumed"], Value::Bool(true));
    assert_eq!(tab["snapshot"]["segment_edit_active"], Value::Bool(true));
    assert_eq!(tab["snapshot"]["segment_edit_index"], Value::from(0));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_refines_long_phrase_on_enter() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":0,"state":0}"#,
    );
    let committed = read_response(&mut stdout);
    assert_eq!(committed["commit_text"], Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()));
    assert_eq!(committed["consumed"], Value::Bool(true));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_deferred_visible_refinement_updates_long_phrase_candidate() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge_deferred_preview();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let live = read_response(&mut stdout);
    assert_eq!(live["snapshot"]["segmented_active"], Value::Bool(false));
    assert_ne!(
        live["snapshot"]["candidates"]
            .as_array()
            .and_then(|items| items.first()),
        Some(&Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()))
    );

    send_command(
        &mut stdin,
        r#"{"cmd":"refine_composition","raw_preedit":"nihjeasnadaiborkbrae"}"#,
    );
    let refined = read_response(&mut stdout);
    assert_eq!(
        refined["snapshot"]["candidates"]
            .as_array()
            .and_then(|items| items.first()),
        Some(&Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()))
    );

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":0,"state":0}"#,
    );
    let committed = read_response(&mut stdout);
    assert_eq!(committed["commit_text"], Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_deferred_preview_builds_synchronously_for_digit_selection() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge_deferred_preview();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "sophamongkul");

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let pre_digit = read_response(&mut stdout);
    assert_eq!(pre_digit["snapshot"]["segmented_active"], Value::Bool(false));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":50,"keycode":0,"state":0}"#,
    );
    let after_digit = read_response(&mut stdout);
    assert_eq!(after_digit["snapshot"]["segmented_active"], Value::Bool(true));
    assert_ne!(after_digit["snapshot"]["preedit"], Value::String(String::new()));
    let first_segment = &after_digit["snapshot"]["segment_preview"][0]["output"];
    assert_ne!(first_segment, &Value::String(String::new()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_deferred_preview_does_not_revert_user_segment_selection_on_refresh() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge_deferred_preview();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "sophamongkul");

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":50,"keycode":0,"state":0}"#,
    );
    let after_digit = read_response(&mut stdout);
    let selected_segment = after_digit["snapshot"]["segment_preview"][0]["output"].clone();
    let selected_preedit = after_digit["snapshot"]["preedit"].clone();
    assert_ne!(selected_segment, Value::String(String::new()));

    send_command(
        &mut stdin,
        r#"{"cmd":"refresh_segmented_preview","raw_preedit":"sophamongkul"}"#,
    );
    let _ = read_response(&mut stdout);

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let after_refresh = read_response(&mut stdout);
    assert_eq!(
        after_refresh["snapshot"]["segment_preview"][0]["output"], selected_segment,
        "stale debounced refresh must not overwrite a touched segment selection"
    );
    assert_eq!(after_refresh["snapshot"]["preedit"], selected_preedit);

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_enter_commits_visible_default_when_hidden_refinement_disagrees() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "kasanmot");

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let snapshot = read_response(&mut stdout);
    assert_eq!(snapshot["snapshot"]["preedit"], Value::String("ការសន្មត".to_owned()));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":0,"state":0}"#,
    );
    let committed = read_response(&mut stdout);
    assert_eq!(committed["commit_text"], Value::String("ការសន្មត".to_owned()));
    assert_ne!(committed["commit_text"], Value::String("កសាងម៉ូត".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_refinement_keeps_live_segmented_long_phrase_state() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let live = read_response(&mut stdout);
    assert_ne!(
        live["snapshot"]["candidates"]
            .as_array()
            .and_then(|items| items.first()),
        Some(&Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()))
    );
    assert_eq!(live["snapshot"]["segmented_active"], Value::Bool(true));

    send_command(
        &mut stdin,
        r#"{"cmd":"refine_composition","raw_preedit":"nihjeasnadaiborkbrae"}"#,
    );
    let refined = read_response(&mut stdout);
    assert_eq!(
        refined["snapshot"]["candidates"]
            .as_array()
            .and_then(|items| items.first()),
        Some(&Value::String("នេះ".to_owned()))
    );
    assert_eq!(
        refined["snapshot"]["raw_preedit"],
        Value::String("nihjeasnadaiborkbrae".to_owned())
    );
    assert_eq!(refined["snapshot"]["segmented_active"], Value::Bool(true));
    assert_eq!(refined["snapshot"]["selected_index"], Value::from(0));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":0,"state":0}"#,
    );
    let committed = read_response(&mut stdout);
    assert_eq!(committed["commit_text"], Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_ignores_stale_visible_refinement_request() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    send_command(
        &mut stdin,
        r#"{"cmd":"refine_composition","raw_preedit":"nihjeasnadai"}"#,
    );
    let stale = read_response(&mut stdout);
    assert_ne!(
        stale["snapshot"]["candidates"]
            .as_array()
            .and_then(|items| items.first()),
        Some(&Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()))
    );
    assert_eq!(
        stale["snapshot"]["raw_preedit"],
        Value::String("nihjeasnadaiborkbrae".to_owned())
    );

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_refinement_preserves_segment_focus() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    // Tab (65289) enters edit on segment 0, then Right moves focus to segment 1 (pre-Tab arrows
    // are inert, ADR macos-imk 0004).
    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65289,"keycode":0,"state":0}"#,
    );
    let _ = read_response(&mut stdout);
    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65363,"keycode":0,"state":0}"#,
    );
    let moved = read_response(&mut stdout);
    assert_eq!(moved["consumed"], Value::Bool(true));
    assert_eq!(moved["snapshot"]["focused_segment_index"], Value::from(1));

    send_command(
        &mut stdin,
        r#"{"cmd":"refine_composition","raw_preedit":"nihjeasnadaiborkbrae"}"#,
    );
    let refined = read_response(&mut stdout);
    assert_eq!(refined["snapshot"]["segmented_active"], Value::Bool(true));
    assert_eq!(refined["snapshot"]["focused_segment_index"], Value::from(1));
    assert_ne!(
        refined["snapshot"]["candidates"]
            .as_array()
            .and_then(|items| items.first()),
        Some(&Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()))
    );

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_commits_live_segmented_long_phrase_on_enter() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "nihjeasnadaiborkbrae");

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let snapshot = read_response(&mut stdout);
    assert_eq!(snapshot["snapshot"]["segmented_active"], Value::Bool(true));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65293,"keycode":0,"state":0}"#,
    );
    let committed = read_response(&mut stdout);
    assert_eq!(committed["commit_text"], Value::String("នេះជាស្នាដៃបកប្រែ".to_owned()));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

#[test]
fn bridge_consumes_up_down_during_segmented_selection() {
    let (child, mut stdin, mut stdout) = spawn_full_bridge();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);

    for keyval in [107, 104, 110, 104, 111, 109, 116, 111, 118] {
        send_command(
            &mut stdin,
            &format!(r#"{{"cmd":"process_key_event","keyval":{keyval},"keycode":0,"state":0}}"#),
        );
        let _ = read_response(&mut stdout);
    }

    send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
    let snapshot = read_response(&mut stdout);
    assert_eq!(snapshot["snapshot"]["segmented_active"], Value::Bool(true));
    assert_eq!(snapshot["snapshot"]["focused_segment_index"], Value::from(0));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65364,"keycode":0,"state":0}"#,
    );
    let down = read_response(&mut stdout);
    assert_eq!(down["consumed"], Value::Bool(true));
    assert_eq!(down["snapshot"]["segmented_active"], Value::Bool(true));
    assert_eq!(down["snapshot"]["focused_segment_index"], Value::from(0));

    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":65362,"keycode":0,"state":0}"#,
    );
    let up = read_response(&mut stdout);
    assert_eq!(up["consumed"], Value::Bool(true));
    assert_eq!(up["snapshot"]["segmented_active"], Value::Bool(true));
    assert_eq!(up["snapshot"]["focused_segment_index"], Value::from(0));

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

/// The refine must reach the visible refiner in the mode the adapter actually runs.
///
/// This is the configuration regression that hid three separate bugs: `refine_inputs`,
/// `apply_segmented_refinement`, and `refine_segmented_with_visible_refiner` each required
/// `SegmentedPreviewMode::Enabled`, while the IBus bridge passes `Deferred`. Tests that spawned
/// the bridge *without* `--deferred-segmented-preview` all passed, so a span-proposal provider was
/// unreachable in the only mode that ships.
#[test]
fn deferred_bridge_runs_the_refine_and_settles_its_pending_flag() {
    let (child, mut stdin, mut stdout) = spawn_deferred_bridge_with_span_proposals();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "khnhomtov");

    // First refine: the work is handed to a worker thread, so the bridge answers immediately and
    // reports the result as still pending rather than blocking the pipe to produce it.
    send_command(&mut stdin, r#"{"cmd":"refine_composition","raw_preedit":"khnhomtov"}"#);
    let started = read_response(&mut stdout);
    assert_eq!(started["ok"], Value::Bool(true));
    assert_eq!(
        started["refinement_pending"],
        Value::Bool(true),
        "under Deferred the refine must actually start; a silent no-op is the bug this guards"
    );

    // Poll until the worker's result has been collected. It must settle: a pending flag that
    // never clears means the adapter would poll forever.
    let mut settled = false;
    for _ in 0..40 {
        std::thread::sleep(Duration::from_millis(50));
        send_command(&mut stdin, r#"{"cmd":"snapshot"}"#);
        let response = read_response(&mut stdout);
        if response["refinement_pending"] != Value::Bool(true) {
            settled = true;
            assert!(
                !response["snapshot"]["candidates"]
                    .as_array()
                    .map(|items| items.is_empty())
                    .unwrap_or(true),
                "a settled refinement must leave candidates behind"
            );
            break;
        }
    }
    assert!(settled, "the pending refinement never completed");

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}

/// A refine must never occupy the stdio pipe. The bridge is single-threaded over one pipe, so a
/// synchronous refine makes the next keystroke queue behind it — measured at 300-600 ms of input
/// lag once a model provider is armed.
#[test]
fn deferred_bridge_answers_a_refine_without_blocking_the_pipe() {
    let (child, mut stdin, mut stdout) = spawn_deferred_bridge_with_span_proposals();

    send_command(&mut stdin, r#"{"cmd":"focus_in"}"#);
    let _ = read_response(&mut stdout);
    send_ascii_text(&mut stdin, &mut stdout, "khnhomtov");

    let started = Instant::now();
    send_command(&mut stdin, r#"{"cmd":"refine_composition","raw_preedit":"khnhomtov"}"#);
    let _ = read_response(&mut stdout);
    let refine_reply = started.elapsed();

    // The refine itself costs hundreds of milliseconds; the *answer* must not.
    assert!(
        refine_reply < Duration::from_millis(60),
        "refine reply took {refine_reply:.2?}; it is running inline and will stall typing"
    );

    // And a keystroke arriving while that work is still in flight is served promptly.
    let started = Instant::now();
    send_command(
        &mut stdin,
        r#"{"cmd":"process_key_event","keyval":97,"keycode":0,"state":0}"#,
    );
    let _ = read_response(&mut stdout);
    let keystroke = started.elapsed();
    assert!(
        keystroke < KEYPRESS_MAX_BUDGET,
        "keystroke during an in-flight refine took {keystroke:.2?}, over the {KEYPRESS_MAX_BUDGET:.2?} budget"
    );

    shutdown_and_assert_ok(child, &mut stdin, &mut stdout);
}
