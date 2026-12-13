# Space-bar Slide Cursor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A finger sliding along the space bar moves a cursor through the roman being composed (or the app's text cursor when nothing is composed) on the iOS and Android keyboards.

**Architecture:** The shared Rust session (`crates/session`) gains a roman cursor; typing and ⌫ act at it, and the snapshot reports it. Each phone mirrors the cursor in its input handler, keeps the app's caret at the end of the roman (rewriting only the tail of the field after a mid-roman edit), draws the caret in the strip's roman line, and turns space-bar slide steps into one-step cursor moves. With nothing composed, a step moves the app's caret by one Khmer cluster.

**Tech Stack:** Rust (`khmerime_session`, JNI bridge, UniFFI bridge), Kotlin (Android IME, JUnit), Swift (iOS keyboard extension, XCTest).

**Spec:** `docs/superpowers/specs/2026-12-13-space-slide-cursor-design.md` (mockup in `docs/superpowers/specs/2026-12-13-space-slide-cursor/01-space-slide.png`)

## Global Constraints

- Roman cursor: a char index into the composition's roman. "At the end" is `None` / `null` / `nil`; every API and field below uses that convention.
- Slide dead zone **12 dp/pt**, one step per **10 dp/pt** after it (tuned on devices in Task 10).
- While sliding, the space key's label is **`◀ ▶`**.
- Strip caret: a `|` drawn in brand amber **`#E98A4E`** (Android `@color/brand_amber`).
- Khmer cluster rule: a grapheme cluster that ends in **U+17D2 KHMER SIGN COENG** joins the cluster after it (`ខ្ញុំ` is one step).
- Tasks 1–9: the app's caret stays at the end of the roman. **Tasks 11–12 change this (owner, 2026-12-13):** the app's caret follows the Roman Cursor, and a commit removes `cursor` letters before the caret and `romanBuffer.length − cursor` after it.
- Every place that empties `romanBuffer` also clears the handler's cursor.
- Desktop adapters (Linux IBus, macOS IMK, Windows TSF) behave exactly as today; with the cursor at the end the session behaves exactly as today.
- Any user-facing text is Khmer; never visible spaces between Khmer words.
- Commits: `type(scope): summary`, **no Co-Authored-By trailer** (repo rule). Never commit the worktree data links, `local.properties`, `.superpowers/`, or the AI build files.
- Known baseline: iOS `make platform-test-ios` has 2 failures that also fail on `main` (`KeyboardDispatcherTests.test_sendChar_multipleChars_rendersArriveInKeystrokeOrder`, `KeyboardInputHandlerTests.test_forwardInput_invalidatesInFlightBackspaceRender`). Every other test passes.

## Before Task 1: workspace setup

From `/Users/rathnak/Developments/khmerime/.worktrees/slide`:

```bash
for p in data/khPOS data/khmerlang-mobile-keyboard-data data/kmwiki_data logo; do
  ln -s "/Users/rathnak/Developments/khmerime/$p" "$p"
done
cp ../words/adapters/android-ime/local.properties adapters/android-ime/local.properties
cargo test -p khmerime_session 2>&1 | tail -3   # Expected: test result: ok
```

Test commands used below:
- Rust: `cargo test -p khmerime_session`, then `cargo fmt --all --check && cargo test` for the task's final run.
- Android: `make platform-test-android` (builds the host JNI library, then `:app:testDebugUnitTest`). One class: `cargo build -p khmerime_android_ime && cd adapters/android-ime && JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" ./gradlew :app:testDebugUnitTest --tests 'com.khmerime.<Class>'`.
- iOS: `make platform-build-ios && make platform-test-ios`. One class: add `-only-testing:KhmerIMEKeyboardTests/<Class>` to the `xcodebuild test` line in the Makefile target.

## Review Focus

1. Space tapped right after a mid-roman edit, before the decode lands: the app gets the Khmer for the edited roman, with no roman letters left behind. (Tasks 2, 6)
2. ⌫ held with the cursor mid-roman: deleting stops at the start of the roman; the letters after the cursor stay, in the app and in the session. (Tasks 2, 6)
3. The app changes the field under a mid-roman cursor (✖ clear, a tap elsewhere): the composition resets, and the next letter starts a fresh roman at the end. (Tasks 2, 6)
4. A slide right after a Space commit: the caret moves over the space and the Khmer, and the next Return leaves the user's space in place (the auto-space flag is cleared). (Tasks 3, 7)
5. A slide in Phrase Edit (Segment Edit Mode): nothing changes, in the app or in the session. (Tasks 2, 6)

---

### Task 1: Roman cursor in the session

**Files:**
- Create: `crates/session/src/roman_cursor.rs` (the `impl ImeSession` block and its tests)
- Modify: `crates/session/src/lib.rs` (add `mod roman_cursor;`)
- Modify: `crates/session/src/ime_session.rs` (field; `reset()`; `handle_printable_inner` line ~564 `push`; `handle_backspace` line ~609 `pop`)
- Modify: `crates/session/src/segment_edit_mode.rs` (clear the cursor where `segment_edit_state = Some(..)` is set, lines ~34 and ~139)
- Modify: `crates/session/src/adapter_contract.rs` (`SessionSnapshot`), `crates/session/src/session_snapshot.rs`
- Modify: `CONTEXT.md` (new term after **Preedit**)

**Interfaces:**
- Produces:
  - `ImeSession.roman_cursor: Option<usize>` (`pub(crate)`, `None` = at the end)
  - `pub fn move_roman_cursor(&mut self, delta: i32) -> SessionResult`: clamps to `0..=len`; storing `None` when it reaches `len`. Returns `consumed: false` and changes nothing when the composition is empty or Segment Edit Mode is active.
  - `pub fn roman_cursor(&self) -> Option<usize>`: `Some(k)` only when `k < composition_raw.chars().count()`, else `None`.
  - `SessionSnapshot.roman_cursor: Option<usize>`, filled from `roman_cursor()`.
  - Printable input (eager and deferred) inserts at the cursor and moves it past the char. ⌫ deletes the char before the cursor; at `Some(0)` it returns `consumed: true` and changes nothing.
  - `reset()` and entering Segment Edit Mode set `roman_cursor = None`.

- [ ] **Step 1: Write the failing tests** in `roman_cursor.rs` (`use crate::test_support::{session, type_ascii};`):

```rust
#[test]
fn mid_roman_edit_inserts_and_deletes_at_the_cursor() {
    let mut s = session();
    type_ascii(&mut s, "knhomtouphsar");
    for _ in 0..5 { assert!(s.move_roman_cursor(-1).consumed); }
    assert_eq!(s.roman_cursor(), Some(8));
    s.process_key_event(0xFF08, 0, 0); // Backspace
    assert_eq!(s.composition_raw, "knhomtophsar");
    assert_eq!(s.roman_cursor(), Some(7));
    type_ascii(&mut s, "v");
    assert_eq!(s.composition_raw, "knhomtovphsar");
    assert_eq!(s.snapshot().roman_cursor, Some(8));
}

#[test]
fn mid_roman_edit_decodes_like_fresh_typing() {
    let mut edited = session();
    type_ascii(&mut edited, "knhomtouphsar");
    for _ in 0..5 { edited.move_roman_cursor(-1); }
    edited.process_key_event(0xFF08, 0, 0);
    type_ascii(&mut edited, "v");
    let mut fresh = session();
    type_ascii(&mut fresh, "knhomtovphsar");
    assert_eq!(edited.snapshot().phrase_candidates, fresh.snapshot().phrase_candidates);
    assert_eq!(edited.process_key_event(0xFF0D, 0, 0).commit_text,
               fresh.process_key_event(0xFF0D, 0, 0).commit_text);
}

#[test]
fn cursor_clamps_at_both_ends() {
    let mut s = session();
    type_ascii(&mut s, "abc");
    s.move_roman_cursor(-10);
    assert_eq!(s.roman_cursor(), Some(0));
    s.move_roman_cursor(10);
    assert_eq!(s.roman_cursor(), None);
}

#[test]
fn backspace_at_the_start_changes_nothing() {
    let mut s = session();
    type_ascii(&mut s, "abc");
    s.move_roman_cursor(-3);
    assert!(s.process_key_event(0xFF08, 0, 0).consumed);
    assert_eq!(s.composition_raw, "abc");
    assert_eq!(s.roman_cursor(), Some(0));
}

#[test]
fn move_with_nothing_composed_is_not_consumed() {
    let mut s = session();
    assert!(!s.move_roman_cursor(-1).consumed);
}

#[test]
fn move_in_segment_edit_mode_changes_nothing() {
    let mut s = session();
    type_ascii(&mut s, "khnhomtovkhnhom"); // 3 segments (see segment_edit_mode.rs tests)
    s.move_roman_cursor(-2);
    s.process_key_event(0xFF09, 0, 0); // Tab -> Segment Edit Mode
    assert_eq!(s.roman_cursor(), None);
    let before = s.snapshot();
    assert!(!s.move_roman_cursor(-1).consumed);
    assert_eq!(s.snapshot(), before);
}

#[test]
fn commit_clears_the_cursor() {
    let mut s = session();
    type_ascii(&mut s, "abc");
    s.move_roman_cursor(-2);
    s.process_key_event(0xFF0D, 0, 0); // Enter commits
    type_ascii(&mut s, "ka");
    assert_eq!(s.composition_raw, "ka");
    assert_eq!(s.roman_cursor(), None);
}

#[test]
fn phrase_pick_keeps_the_cursor() {
    let mut s = session();
    type_ascii(&mut s, "khnhomtovkhnhom");
    assert!(s.snapshot().phrase_candidates.len() > 1);
    s.move_roman_cursor(-2);
    s.select_phrase(1);
    assert_eq!(s.roman_cursor(), Some(13));
}

#[test]
fn deferred_printable_inserts_at_the_cursor() {
    let mut s = session();
    type_ascii(&mut s, "knhomtophsar");
    for _ in 0..5 { s.move_roman_cursor(-1); }
    s.process_printable_deferred('v');
    assert_eq!(s.composition_raw, "knhomtovphsar");
    assert_eq!(s.roman_cursor(), Some(8));
}
```

- [ ] **Step 2: Run them to verify they fail**

Run: `cargo test -p khmerime_session roman_cursor`
Expected: compile errors (`move_roman_cursor`, `roman_cursor` not found).

- [ ] **Step 3: Implement the Interfaces above.** Index by chars (the roman can hold digits and symbols): convert the char index to a byte index with `char_indices` before `insert` / `remove`. Clamp any stored index to the current length when reading it, since other paths rewrite `composition_raw`.

- [ ] **Step 4: Add the CONTEXT.md term** after **Preedit**:

```markdown
**Roman Cursor**:
The insertion point inside a mobile **Composition**'s roman, moved by sliding along the space bar. Letters go in at it and Backspace deletes the letter before it; the whole roman re-decodes after each edit. It sits at the end by default, is cleared by any reset of the **Composition**, and is inert in **Segment Edit Mode**. The app's own caret stays at the end of the roman; the **Strip**'s roman line draws the Roman Cursor.
_Avoid_: preedit caret, inline cursor
```

- [ ] **Step 5: Run the tests**

Run: `cargo fmt --all --check && cargo test`
Expected: all pass, including `decoder_golden` and the desktop adapter tests (unchanged).

- [ ] **Step 6: Commit**

```bash
git add crates/session CONTEXT.md
git commit -m "feat(session): roman cursor for mid-phrase edits"
```

---

### Task 2: Android: move the cursor and edit mid-roman

**Files:**
- Modify: `adapters/android-ime/src/lib.rs` (`RenderState.roman_cursor`, `make_render_state`, new JNI fn; Rust test in its `#[cfg(test)]` module)
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/input/KhmerImeSession.kt`, `KhmerRenderState.kt`
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/input/RomanFieldDiff.kt`
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/input/KhmerInputHandler.kt` (`sendChar`, `sendBackspace`, `backspaceHoldFired`, `showRomanInField`, every `romanBuffer = ""`)
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/RomanFieldDiffTest.kt`, `KhmerImeSessionContractTest.kt`, `KhmerInputHandlerBehaviorTest.kt`

**Interfaces:**
- Consumes: Task 1 `move_roman_cursor(delta: i32)`, `SessionSnapshot.roman_cursor`.
- Produces:
  - JNI `Java_com_khmerime_input_KhmerImeSession_nativeMoveRomanCursor(env, obj, handle: jlong, delta: jint) -> jstring`
  - Kotlin `KhmerImeSession.moveRomanCursor(delta: Int): KhmerRenderState`
  - `KhmerRenderState.romanCursor: Int?` (`@SerializedName("roman_cursor")`, default `null`)
  - `data class FieldEdit(val deleteCount: Int, val insert: String)` and `fun romanFieldDiff(old: String, new: String): FieldEdit` (common prefix; delete the rest of `old`, insert the rest of `new`)
  - `KhmerInputHandler.romanCursor: Int?` (public get, private set)
  - `KhmerInputHandler.moveCursor(direction: Int): Boolean` (composing path in this task; the nothing-composed path comes in Task 3 and returns `false` until then). Returns whether the cursor moved.

- [ ] **Step 1: Write the failing tests**

`RomanFieldDiffTest`:
```kotlin
@Test fun backspaceMidRomanRewritesOnlyTheTail() =
    assertEquals(FieldEdit(6, "phsar"), romanFieldDiff("knhomtouphsar", "knhomtophsar"))
@Test fun letterMidRomanRewritesOnlyTheTail() =
    assertEquals(FieldEdit(5, "vphsar"), romanFieldDiff("knhomtophsar", "knhomtovphsar"))
@Test fun appendAtTheEndDeletesNothing() =
    assertEquals(FieldEdit(0, "a"), romanFieldDiff("knhom", "knhoma"))
@Test fun sameTextIsNoEdit() = assertEquals(FieldEdit(0, ""), romanFieldDiff("ab", "ab"))
```

`KhmerImeSessionContractTest.moveRomanCursorReportsTheCursor`: type `"abc"`, `moveRomanCursor(-1)` → `romanCursor == 2`; `moveRomanCursor(1)` → `romanCursor == null`.

`KhmerInputHandlerBehaviorTest` (real session, `InMemoryTextProxy`, `SynchronousDispatcher`, via the file's `makeHandler()` and `type()`):
- `slideLeftThenFixALetterKeepsTheRestOfThePhrase`: type `knhomtouphsar`; `moveCursor(-1)` ×5 all return `true`; `romanCursor == 8`; `sendBackspace()`; `sendChar("v")`; field text `== "knhomtovphsar"`; `romanCursor == 8`.
- `spaceRightAfterAMidRomanEditCommitsTheEditedPhrase` (Review Focus 1): as above, then `sendSpace()` immediately; field text equals what a second handler produces for typing `knhomtovphsar` + `sendSpace()`.
- `holdBackspaceMidRomanStopsAtTheStart` (Review Focus 2): type `abcd`; `moveCursor(-1)` ×2; `backspaceHoldFired()` ×5; `backspaceHoldEnded()`; field `== "cd"`; `romanCursor == 0`; then `sendSpace()` leaves the same field text as a second handler typing `cd` + `sendSpace()` (the session dropped exactly `ab`).
- `externalFieldChangeClearsTheCursor` (Review Focus 3): type `abc`; `moveCursor(-1)`; clear the proxy's text; `externalTextDidChange()`; `romanCursor == null`; type `ka` → field `== "ka"`.
- `slideInPhraseEditChangesNothing` (Review Focus 5): type `khnhomtovkhnhom` and get a decoded phrase the way `focusSegmentOnMultiSegmentPhraseTriggersRender` does; tap the focused segment (`focusSegment(0)`) to enter Segment Edit Mode (iOS: `chipTapped(at: 0)`); `moveCursor(-1)` returns `false`; field text and `romanCursor` unchanged.
- `moveAtTheEndOfTheRomanReturnsFalse`: type `ab`; `moveCursor(1)` returns `false`.

- [ ] **Step 2: Run them to verify they fail**

Run: `make platform-test-android`
Expected: compile failure (`romanFieldDiff`, `moveRomanCursor`, `moveCursor` unresolved).

- [ ] **Step 3: Bridge.** Add `roman_cursor: Option<u64>` to `RenderState`, set from `snapshot.roman_cursor`; add the JNI fn calling `move_roman_cursor(delta)` and returning `render_json`; add the Kotlin wrapper and field. Add a Rust test in `adapters/android-ime/src/lib.rs` that `make_render_state` carries `roman_cursor`.

- [ ] **Step 4: Handler.**
  - `showRomanInField(roman)` applies `romanFieldDiff(romanBuffer, roman)` (one `deleteBackward(count)` and one `insertText`).
  - `sendChar` with `romanCursor != null`: build the new roman with the char at the cursor, `showRomanInField` it, advance `romanCursor` (back to `null` when it reaches the end), then dispatch `processCharacterDeferred` as today.
  - `sendBackspace` / `backspaceHoldFired` with `romanCursor != null`: at `0` do nothing (no field edit, no session call, no hold count); else remove the char before the cursor through `showRomanInField`, step the cursor back, and dispatch / count as today.
  - `moveCursor(direction)` while composing (`romanBuffer` non-empty, Qwerty-family state, `lastState?.segmentEditActive != true`): compute the new cursor locally with the session's clamp rule; if it moved, store it, dispatch `session.moveRomanCursor(direction)` without rendering its reply (a move changes no candidates), redraw the strip at once (`onPendingDecode?.invoke(romanBuffer)` when `decodePending`, else `rerender()`), and return `true`.
  - Clear `romanCursor` wherever `romanBuffer` is emptied, and when a render shows `segmentEditActive`.

- [ ] **Step 5: Run the tests**

Run: `cargo test -p khmerime_android_ime && make platform-test-android`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git add adapters/android-ime
git commit -m "feat(android): move the roman cursor and fix a letter mid-phrase"
```

---

### Task 3: Android: move the app's text cursor

**Files:**
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/input/KhmerCaretStep.kt`
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/input/TextProxy.kt`, `InputConnectionProxy.kt`, `KhmerInputHandler.kt`
- Modify (test double): `adapters/android-ime/app/src/test/java/com/khmerime/InMemoryTextProxy.kt`
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/KhmerCaretStepTest.kt`, `KhmerInputHandlerBehaviorTest.kt`

**Interfaces:**
- Consumes: Task 2 `KhmerInputHandler.moveCursor(direction: Int): Boolean`.
- Produces:
  - `object KhmerCaretStep { fun left(before: String): Int; fun right(after: String): Int }`: UTF-16 length of one cluster next to the caret, `0` at the edge. Grapheme clusters from `java.text.BreakIterator.getCharacterInstance()`, then the coeng rule from Global Constraints.
  - `TextProxy.textAfterCursor: String?` (default `null`) and `TextProxy.moveCaret(offset: Int)` (default no-op; UTF-16 units, negative = left).
  - `InputConnectionProxy.moveCaret`: absolute caret from `getExtractedText(ExtractedTextRequest(), 0)` (`startOffset + selectionStart`), then `setSelection`. When that returns `null`, send one `KEYCODE_DPAD_LEFT`/`RIGHT` down+up.
  - `InMemoryTextProxy` gains a caret (default at the end); `insertText` / `deleteBackward` / `textBeforeCursor` / `textAfterCursor` act at it.

- [ ] **Step 1: Write the failing tests**

`KhmerCaretStepTest`:
```kotlin
@Test fun subscriptStaysWithItsConsonant() { assertEquals(5, KhmerCaretStep.left("ខ្ញុំ")); assertEquals(5, KhmerCaretStep.right("ខ្ញុំ")) }
@Test fun lastClusterOnly() { assertEquals(1, KhmerCaretStep.left("ទៅផ្សារ")); assertEquals(4, KhmerCaretStep.left("ទៅផ្សា")) }
@Test fun doubleSubscriptIsOneStep() = assertEquals(6, KhmerCaretStep.right("ស្ត្រី"))
@Test fun emojiIsOneStep() { assertEquals(2, KhmerCaretStep.left("a👍")); assertEquals(2, KhmerCaretStep.right("👍a")) }
@Test fun edgesReturnZero() { assertEquals(0, KhmerCaretStep.left("")); assertEquals(0, KhmerCaretStep.right("")) }
```

`KhmerInputHandlerBehaviorTest`:
- `slideWithNothingComposedMovesTheCaretOneCluster`: proxy text `ខ្ញុំទៅ`, caret at the end; `moveCursor(-1)` → `true`, caret before `ទៅ`; `moveCursor(-1)` → caret at 0; `moveCursor(-1)` → `false`; `moveCursor(1)` → caret after `ខ្ញុំ`.
- `slideAfterSpaceKeepsTheUsersSpace` (Review Focus 4): type `knhom`, `sendSpace()`; `moveCursor(-1)`; `moveCursor(1)`; `sendReturn()`; the text before the newline still ends with the space.
- `slideInEnglishModeMovesTheCaret`: `toggleEnglish()`; type `ab`; `moveCursor(-1)` → caret between `a` and `b`.

- [ ] **Step 2: Run them to verify they fail**

Run: `make platform-test-android`
Expected: compile failure (`KhmerCaretStep` unresolved).

- [ ] **Step 3: Implement.** `moveCursor` with an empty `romanBuffer` (Qwerty family or English): step = `KhmerCaretStep.left(textBeforeCursor)` or `.right(textAfterCursor)`; `0` → return `false`; else `proxy.moveCaret(±step)`, set `trailingSpace = false`, refresh English suggestions in English mode, return `true`. In SuggestCharacter or Panel state return `false`.

- [ ] **Step 4: Run the tests**

Run: `make platform-test-android`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add adapters/android-ime
git commit -m "feat(android): slide moves the text cursor when nothing is typed"
```

---

### Task 4: Android: caret in the strip's roman line

**Files:**
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/layout/KeyboardPresentationSpec.kt`
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/views/PreeditStripView.kt` (`render`, `showPendingRoman`)
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/service/KhmerInputMethodService.kt` (`renderState`, `renderPendingDecode` pass `handler.romanCursor`)
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/KeyboardPresentationSpecTest.kt`

**Interfaces:**
- Consumes: Task 2 `KhmerInputHandler.romanCursor: Int?`.
- Produces: `KeyboardPresentationSpec.romanRowCaretOffset(state: KhmerRenderState, romanBuffer: String, cursor: Int?): Int?`: the char offset into `romanRowText(state, romanBuffer)` where the caret goes. `null` when `cursor` is `null`, in Segment Edit Mode, or when `cursor` is past the row's roman. A cursor on a segment boundary sits after the letter it follows, before the ` · `.

- [ ] **Step 1: Write the failing tests** (segments built as `KhmerSegmentEntry(input = …)`):

```kotlin
@Test fun flatRomanCaret() = assertEquals(8, KeyboardPresentationSpec.romanRowCaretOffset(KhmerRenderState(), "knhomtouphsar", 8))
@Test fun caretSkipsTheSeparator() = assertEquals(11, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "touphsar"), "knhomtouphsar", 8))
@Test fun caretOnABoundarySitsAfterTheLetter() {
    assertEquals(5, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "touphsar"), "knhomtouphsar", 5))
    assertEquals(11, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "tov", "phsar"), "knhomtovphsar", 8))
}
@Test fun caretAtTheStart() = assertEquals(0, KeyboardPresentationSpec.romanRowCaretOffset(segs("knhom", "tov"), "knhomtov", 0))
@Test fun noCaret() {
    assertNull(KeyboardPresentationSpec.romanRowCaretOffset(KhmerRenderState(), "abc", null))
    assertNull(KeyboardPresentationSpec.romanRowCaretOffset(segs("ab", "c").copy(segmentEditActive = true, segmentEditIndex = 0), "abc", 1))
    assertNull(KeyboardPresentationSpec.romanRowCaretOffset(segs("ab"), "abcd", 3)) // stale, shorter state
}
```

- [ ] **Step 2: Run them to verify they fail**

Run: the one-class Android command with `KeyboardPresentationSpecTest`
Expected: compile failure (`romanRowCaretOffset` unresolved).

- [ ] **Step 3: Implement** the function, then in `PreeditStripView` insert `|` at the offset as a `SpannableString` with a `ForegroundColorSpan(@color/brand_amber)`, in both `render` and `showPendingRoman` (the latter takes the cursor too).

- [ ] **Step 4: Run the tests**

Run: `make platform-test-android`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add adapters/android-ime
git commit -m "feat(android): show the roman cursor in the strip"
```

---

### Task 5: Android: slide on the space bar

**Files:**
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/views/SpaceSlideTracker.kt`
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/views/GlassKeyView.kt` (`onTouchEvent`: `ACTION_MOVE`; tap cancelled after a slide)
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/service/KhmerInputMethodService.kt` (`gridKeyView`: wire the Space key)
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/views/SpaceSlideTrackerTest.kt`

**Interfaces:**
- Consumes: Task 3 `KhmerInputHandler.moveCursor(direction: Int): Boolean`.
- Produces:
  - `class SpaceSlideTracker(deadZone: Float, step: Float) { fun down(x: Float); fun move(x: Float): Int; val isSliding: Boolean; fun up() }`: `move` returns the signed number of new steps since the last call. Sliding starts when `|x - downX| > deadZone`; steps count from the x where sliding started, truncated toward zero.
  - `GlassKeyView.onSlideStep: ((Int) -> Boolean)?`: when set, `ACTION_MOVE` feeds the tracker (dead zone 12 dp, step 10 dp, times density), calls it once per step with `-1` or `+1`, and plays `HapticFeedbackConstants.CLOCK_TICK` for each step that returns `true`. While sliding the label is `◀ ▶`; `ACTION_UP` / `ACTION_CANCEL` restore it, and a release after a slide never taps.

- [ ] **Step 1: Write the failing tests**

```kotlin
private fun tracker() = SpaceSlideTracker(deadZone = 12f, step = 10f)
@Test fun insideTheDeadZoneIsATap() { val t = tracker(); t.down(100f); assertEquals(0, t.move(111f)); assertFalse(t.isSliding) }
@Test fun stepsCountFromWhereTheSlideStarted() {
    val t = tracker(); t.down(100f)
    assertEquals(0, t.move(113f)); assertTrue(t.isSliding)
    assertEquals(1, t.move(123f)); assertEquals(2, t.move(144f)); assertEquals(-4, t.move(103f))
}
@Test fun slidingLeft() { val t = tracker(); t.down(100f); t.move(87f); assertEquals(-1, t.move(77f)) }
@Test fun upResets() { val t = tracker(); t.down(100f); t.move(130f); t.up(); t.down(0f); assertFalse(t.isSliding); assertEquals(0, t.move(5f)) }
```

- [ ] **Step 2: Run them to verify they fail**

Run: the one-class Android command with `views.SpaceSlideTrackerTest`
Expected: compile failure.

- [ ] **Step 3: Implement** the tracker and the `GlassKeyView` hook. In `gridKeyView`, for `KeyboardKeyAction.Space` set `onSlideStep = { handler?.moveCursor(it) ?: false }` unless `AccessibilityManager.isTouchExplorationEnabled`.

- [ ] **Step 4: Run the tests**

Run: `make platform-test-android`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add adapters/android-ime
git commit -m "feat(android): slide on the space bar moves the cursor"
```

---

### Task 6: iOS: move the cursor and edit mid-roman

**Files:**
- Modify: `adapters/ios-keyboard/src/lib.rs` (`IosRenderState.roman_cursor`, `render_state`, `move_roman_cursor`; Rust test in its `#[cfg(test)]` module)
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/KeyboardSession.swift`
- Create: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/RomanFieldDiff.swift`
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/KeyboardInputHandler.swift` (`sendChar`, `backspaceTapped`, `backspaceHoldFired`, `render`, every `romanBuffer = ""`)
- Test: `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Input/RomanFieldDiffTests.swift`, `KeyboardInputHandlerTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - UniFFI `IosRenderState.roman_cursor: Option<u64>` with `#[uniffi(default = None)]`; `pub fn move_roman_cursor(&self, delta: i32) -> IosRenderState`
  - Swift `KeyboardSession.moveRomanCursor(_ delta: Int) -> IosRenderState`
  - `enum RomanFieldDiff { static func edit(from old: String, to new: String) -> (deleteCount: Int, insert: String) }`, counted in `Character`s
  - `KeyboardInputHandler.romanCursor: Int?` (`private(set)`) and `func moveCursor(_ direction: Int) -> Bool`, with the same rules as Task 2. Redraw the strip at once with `onRender?(lastState, romanBuffer)` and leave the session reply unrendered.

- [ ] **Step 1: Write the failing tests:** `RomanFieldDiffTests` with the four cases and values from Task 2. `KeyboardInputHandlerTests` with Task 2's six handler tests, in Swift names (`test_slideLeftThenFixALetter_keepsTheRestOfThePhrase`, `test_spaceRightAfterMidRomanEdit_commitsTheEditedPhrase`, `test_holdBackspaceMidRoman_stopsAtTheStart`, `test_externalFieldChange_clearsTheCursor`, `test_slideInPhraseEdit_changesNothing`, `test_moveAtTheEnd_returnsFalse`), same values and assertions against `MockTextProxy.text`.

- [ ] **Step 2: Run them to verify they fail**

Run: `make platform-build-ios && make platform-test-ios`
Expected: compile failure (`moveCursor`, `RomanFieldDiff` not found).

- [ ] **Step 3: Implement** the bridge (plus a Rust test that `render_state` carries `roman_cursor`) and the handler changes, mirroring Task 2 step 4. `render(_:)` already rewrites the field in Segment Edit Mode; route that rewrite through `RomanFieldDiff` too.

- [ ] **Step 4: Run the tests**

Run: `cargo test -p khmerime_ios_keyboard && make platform-build-ios && make platform-test-ios`
Expected: all pass except the 2 baseline failures.

- [ ] **Step 5: Commit**

```bash
git add adapters/ios-keyboard
git commit -m "feat(ios): move the roman cursor and fix a letter mid-phrase"
```

---

### Task 7: iOS: move the app's text cursor

**Files:**
- Create: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/KhmerCaretStep.swift`
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/TextProxy.swift`, `KeyboardInputHandler.swift`
- Modify (test double): `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Input/MockTextProxy.swift`
- Test: `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Input/KhmerCaretStepTests.swift`, `KeyboardInputHandlerTests.swift`

**Interfaces:**
- Consumes: Task 6 `moveCursor(_:)`.
- Produces:
  - `enum KhmerCaretStep { static func left(_ before: String) -> Int; static func right(_ after: String) -> Int }`: UTF-16 length of one cluster (Swift `Character`s, then the coeng rule), `0` at the edge.
  - `TextProxy.documentContextAfterInput: String? { get }` and `func adjustTextPosition(byCharacterOffset offset: Int)`, forwarded by `DocumentProxyWrapper`.
  - `MockTextProxy` gains a caret (default at the end); inserts and deletes act at it; `contextLags` keeps working.

- [ ] **Step 1: Write the failing tests:** `KhmerCaretStepTests` with Task 3's five cases and values. `KeyboardInputHandlerTests`: `test_slideWithNothingComposed_movesTheCaretOneCluster`, `test_slideAfterSpace_keepsTheUsersSpace`, `test_slideInEnglishMode_movesTheCaret`, with Task 3's values.

- [ ] **Step 2: Run them to verify they fail**

Run: `make platform-test-ios`
Expected: compile failure (`KhmerCaretStep` not found).

- [ ] **Step 3: Implement**, mirroring Task 3 step 3 (`trailingSpace = false`; in English mode recompute `englishWord` and refresh suggestions). Consecutive steps can run before `documentContextBeforeInput` catches up: keep the pending offset since the last `textDidChange()` and compute each step from the context shifted by it.

- [ ] **Step 4: Run the tests**

Run: `make platform-test-ios`
Expected: all pass except the 2 baseline failures.

- [ ] **Step 5: Commit**

```bash
git add adapters/ios-keyboard
git commit -m "feat(ios): slide moves the text cursor when nothing is typed"
```

---

### Task 8: iOS: caret in the strip's roman line

**Files:**
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Views/StripPresentationSpec.swift`, `StripView.swift`, `GlassColorSpec.swift`
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Controller/KeyboardViewController.swift` (the `onRender` closure passes `handler.romanCursor` to the strip)
- Test: `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Views/StripPresentationSpecTests.swift`, `GlassColorSpecTests.swift`

**Interfaces:**
- Consumes: Task 6 `romanCursor`.
- Produces:
  - `StripPresentationSpec.romanRowCaretOffset(state: IosRenderState, romanBuffer: String, cursor: Int?) -> Int?`, with the same rules as Task 4.
  - `GlassColorSpec.romanCaretColor() -> UIColor` = `#E98A4E`.

- [ ] **Step 1: Write the failing tests:** Task 4's cases and values in `StripPresentationSpecTests`, plus `test_romanCaretColor_isBrandAmber` (RGB 0xE9, 0x8A, 0x4E).

- [ ] **Step 2: Run them to verify they fail**

Run: `make platform-test-ios`
Expected: compile failure.

- [ ] **Step 3: Implement**; `StripView` sets `romanRow.attributedText` with `|` in `romanCaretColor()` at the offset.

- [ ] **Step 4: Run the tests**

Run: `make platform-test-ios`
Expected: all pass except the 2 baseline failures.

- [ ] **Step 5: Commit**

```bash
git add adapters/ios-keyboard
git commit -m "feat(ios): show the roman cursor in the strip"
```

---

### Task 9: iOS: slide on the space bar

**Files:**
- Create: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Views/SpaceSlideTracker.swift`
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Layout/KeyboardLayerFactory.swift` (space key, line ~157), `KhmerIMEKeyboard/Controller/KeyboardViewController.swift`
- Test: `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Views/SpaceSlideTrackerTests.swift`

**Interfaces:**
- Consumes: Task 7 `moveCursor(_:)`.
- Produces: `struct SpaceSlideTracker { init(deadZone: CGFloat, step: CGFloat); mutating func down(x: CGFloat); mutating func move(x: CGFloat) -> Int; var isSliding: Bool { get }; mutating func up() }`, with Task 5's semantics. The space button gets a `UIPanGestureRecognizer` (its `cancelsTouchesInView` cancels the tap once a slide starts) feeding the tracker with `translation.x`, calling `handler?.moveCursor(±1)` per step, `UISelectionFeedbackGenerator.selectionChanged()` per step that returns `true`, and showing `◀ ▶` while sliding. Install the recognizer only when `UIAccessibility.isVoiceOverRunning` is false; update it on `UIAccessibility.voiceOverStatusDidChangeNotification`.

- [ ] **Step 1: Write the failing tests:** Task 5's four tracker tests in Swift, same values.

- [ ] **Step 2: Run them to verify they fail**

Run: `make platform-test-ios`
Expected: compile failure.

- [ ] **Step 3: Implement** the tracker and the wiring.

- [ ] **Step 4: Run the tests**

Run: `make platform-test-ios`
Expected: all pass except the 2 baseline failures.

- [ ] **Step 5: Commit**

```bash
git add adapters/ios-keyboard
git commit -m "feat(ios): slide on the space bar moves the cursor"
```

---

### Task 10: Tune and check on the phones

The owner's Pixel and iPhone run the AI builds (lab `ai.mk`: `ai-android-install`; iOS via `gen_paid_spec.py`). Ask the owner before installing.

- [ ] **Step 1:** Install on both phones. On each, run through: type `knhomtouphsar`, slide left to after `tou`, ⌫, `v`, Space → ខ្ញុំទៅផ្សារ plus a space. A quick tap on space still types a space. With nothing typed, sliding over ខ្ញុំទៅ moves one whole word part per step. In Notes, Messages and a browser search field. With TalkBack / VoiceOver on, space is tap-only.
- [ ] **Step 2:** If 12/10 dp/pt feels wrong, change the constants on both phones together and record the values in the spec's "Left to the builder" line.
- [ ] **Step 3:** Commit any tuning: `git commit -m "chore(keyboard): tune the space slide"`.

---

### Task 11: Android: the app's caret follows the Roman Cursor

Spec: "The app's text field while composing" (revised 2026-12-13).

**Files:**
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/input/TextProxy.kt`, `InputConnectionProxy.kt`, `KhmerInputHandler.kt`
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/KhmerInputHandlerBehaviorTest.kt` (and the `InMemoryTextProxy` test double, which already has a caret)

**Interfaces:**
- Consumes: Task 2 `romanCursor`, `moveCursor`, `showRomanInField`; Task 3 `TextProxy.moveCaret(offset)`, `textAfterCursor`.
- Produces: `TextProxy.deleteAround(before: Int, after: Int)` (default: `moveCaret(after)` then `deleteBackward(before + after)`); `InputConnectionProxy` implements it with one `deleteSurroundingText(before, after)`.

- [ ] **Step 1: Write the failing tests** (`InMemoryTextProxy` caret = the app's caret; `fieldWithCaret` = text with `|` at the caret):
  - `slideWhileComposingMovesTheAppCaret`: type `knhomtouphsar`; `moveCursor(-1)` ×5 → field `knhomtou|phsar`.
  - `fixALetterAtTheCaret`: then `sendBackspace()`, `sendChar("v")` → field `knhomtov|phsar`, `romanCursor == 8`.
  - `spaceMidRomanCommitsTheWholePhrase`: then `sendSpace()` → field equals a second handler typing `knhomtovphsar` + `sendSpace()` (caret at the end, no roman left on either side).
  - `returnAndLiteralKeycapMidRomanRemoveTheWholeRoman`: type `abcd`, `moveCursor(-1)` ×2, Return → no `a`–`d` left in the field; same for a literal keycap.
  - `slideRightBackToTheEndPutsTheCaretAtTheEnd`: `moveCursor(-1)` ×2 then `moveCursor(1)` ×2 → caret at the end, `romanCursor == null`; a third `moveCursor(1)` returns `false` and moves nothing.
  - `ownCaretMoveIsNotAnExternalChange`: type `abc`, `moveCursor(-1)`, `externalTextDidChange()` → composition kept (`romanBuffer == "abc"`, `romanCursor == 2`).
  - `externalChangeMidRomanStillResets`: type `abc`, `moveCursor(-1)`, clear the proxy's text, `externalTextDidChange()` → `romanCursor == null`, `romanBuffer == ""`.
  - `enMidRomanLeavesTheRomanWithTheCaretAtItsEnd`: type `abc`, `moveCursor(-1)`, EN → field `abc|`.
  - `phraseEditFromAMidRomanCaretPutsTheCaretAtTheEnd`: as `slideInPhraseEditChangesNothing`, but slide left before entering Phrase Edit → the field caret sits after the roman.

- [ ] **Step 2: Run them to verify they fail.** Run: `make platform-test-android`. Expected: the new tests fail (the caret stays at the end; commits leave the tail).

- [ ] **Step 3: Implement.**
  - A slide step while composing also calls `proxy.moveCaret(direction)` (roman letters are one UTF-16 unit each).
  - A letter or ⌫ with the cursor mid-roman becomes the plain field edit at the caret (`insertText(ch)` / `deleteBackward()`); `romanBuffer` and `romanCursor` update as today.
  - Every commit path that deletes `romanBuffer.length` before the caret calls `deleteAround(cursor, romanBuffer.length - cursor)` instead (cursor `null` = `romanBuffer.length`, so the end case is unchanged).
  - EN and any path that clears the cursor while keeping the roman in the field (entering Phrase Edit, a whole-roman rewrite through `showRomanInField`) first move the caret to the end of the roman.
  - `externalTextDidChange`: pass when `textBeforeCursor` ends with `romanBuffer.substring(0, cursor)` and `textAfterCursor` starts with `romanBuffer.substring(cursor)`; when `textAfterCursor` is `null`, accept the before-check alone.
  - The Task 3 nothing-composed path stays as it is.

- [ ] **Step 4: Run the tests.** Run: `make platform-test-android`. Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add <the files above>
git commit -m "feat(android): the text caret follows the slide inside the roman"
```

---

### Task 12: iOS: the app's caret follows the Roman Cursor

Spec: "The app's text field while composing" (revised 2026-12-13).

**Files:**
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/KeyboardInputHandler.swift`
- Test: `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/KeyboardInputHandlerTests.swift` (and `MockTextProxy`, which has a caret and the Task 7 one-move-at-a-time lag mode)

**Interfaces:**
- Consumes: Task 6 `romanCursor`, `moveCursor`; Task 7 `adjustTextPosition`, `documentContextAfterInput`, the caret plan.
- Produces: nothing new for other tasks.

- [ ] **Step 1: Write the failing tests:** the nine Task 11 tests in Swift, same inputs and expected fields. Add `test_fixALetterWhileTheContextLags`: the mock applies caret moves one at a time (`appliesCaretMovesOneAtATime`); slide left ×5, ⌫, `v`, Space, then apply the pending moves → the same field as typing `knhomtovphsar` + Space.

- [ ] **Step 2: Run them to verify they fail.** Run: `make platform-test-ios`. Expected: the new tests fail; only the 2 baseline failures besides.

- [ ] **Step 3: Implement.**
  - A slide step while composing also calls `adjustTextPosition(byCharacterOffset: direction)`.
  - A letter or ⌫ with the cursor mid-roman is the plain field edit at the caret.
  - A commit first moves the caret to the end of the roman (`adjustTextPosition(+tail)`), then deletes `romanBuffer.count` as today. EN, entering Phrase Edit and whole-roman rewrites also move it to the end first.
  - `textDidChange`: pass when the context before the caret ends with the roman before the cursor and the context after starts with the rest. Account for context lag after the keyboard's own caret moves, the way Task 7's caret plan does, so an own move never resets the composition.

- [ ] **Step 4: Run the tests.** Run: `make platform-test-ios`. Expected: only the 2 baseline failures.

- [ ] **Step 5: Commit**

```bash
git add <the files above>
git commit -m "feat(ios): the text caret follows the slide inside the roman"
```

---

### Task 13: Check the caret on the phones

- [ ] Ask the owner, then install the AI builds on the Pixel and the iPhone. On each: type `knhomtouphsar`, slide left: the app's caret moves with the amber `|`. ⌫, `v`, Space → ខ្ញុំទៅផ្សារ with no roman left in the field. Try Notes, Messages and a browser search field.

