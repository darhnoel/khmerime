# Personal Words (Part 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** People can spell a word the keyboard gets wrong, save it under the roman they typed, get it back first (★) from that roman on iOS and Android, and manage the saved list in each companion app.

**Architecture:** Two pieces of shared Rust: a dependency-free `khmerime_spell` crate (the spelling editor: text, cursor, syllables, parts, coeng toggle, tab rules, key layout), and personal-word support inside `khmerime_session` (an in-memory personal Lexicon Pack that pins ★ candidates first on every candidate path). Each platform owns file storage (`personal_words.tsv`) in Kotlin/Swift, pushes the word list into the session through the existing bridges, and draws the spelling keyboard and the list screen natively.

**Tech Stack:** Rust (session, new spell crate), JNI (`adapters/android-ime/src/lib.rs`), UniFFI 0.31 (`adapters/ios-keyboard/src/lib.rs`), Kotlin + JUnit4, Swift + XCTest, xcodegen.

**Spec:** `docs/superpowers/specs/2026-12-13-personal-words-and-next-word-design.md` (Part 1 and "Keeping the list safe"). Mockups in `docs/superpowers/specs/2026-12-13-personal-words-and-next-word/`.

## Global Constraints

- Branch `kb/words` in a worktree. Commits only once the owner has approved running this plan; **no `Co-Authored-By` trailer** in this repo.
- Khmer text never shows visible spaces between words. Never write Roman `u` for the ុំ vowel (ខ្ញុំ, not ខ្ញuំ).
- Every user-facing label is Khmer. Proposed wording is in **Copy** below; confirm it with the owner before the PR merges.
- Keyboards draw only inside their own area (no Android `PopupWindow` outside the IME window).
- Terms: **Lexicon Pack** (the personal pack, id `personal`), **Learned History**. Never "user dictionary" in code or docs.
- Saved-words file: `personal_words.tsv`, UTF-8, one `roman\tkhmer` per line, `\n` line ends, no header, **oldest first** (newest = last line). Android: `context.filesDir`. iOS: App Group container `group.com.khmerime`. Never a cache or no-backup folder.
- App updates keep the file; a later format change needs a migration plus a test that loads an old file.
- A saved word never contains a space; the spelling keyboard has no space key.
- Exact key widths get tuned on device; the arrangement below is fixed.
- Android Gradle needs Android Studio's bundled JDK (`JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"`).
- After adding Swift files: list them in `adapters/ios-keyboard/swift/project.yml`, then `xcodegen generate`.
- Shell scripts find the repo root with `git rev-parse --show-toplevel`.

## Copy (owner-confirmed Khmer)

| Key | Khmer | Where |
|---|---|---|
| save | រក្សាទុក | spell strip, list row |
| delete | លុប | list row editing, swipe action, delete confirm button |
| done | រួចរាល់ | list row editing |
| delete_title | លុបពាក្យនេះ? | delete confirm title |
| cancel | បោះបង់ | delete confirm, keeps the word |
| export | នាំចេញ | ⋯ menu |
| search | ស្វែងរក | list search placeholder |
| empty | ពេលវាយ ចុច ✎ ដើម្បីរក្សាទុកពាក្យដែលក្ដារចុចសរសេរខុស | empty list |
| needs_full_access | សូមបើក «ចូលប្រើពេញលេញ» ដើម្បីរក្សាទុកពាក្យ | iOS Save without Full Access |
| list_title | ពាក្យរក្សាទុក | settings row + screen title (phone apps) |
| save_failed | មិនអាចរក្សាទុកបាន | a write to the saved-words file fails |

## Rulings made while planning (cost if wrong)

- **Storage lives in Kotlin/Swift, not Rust.** The iOS companion app does not link the Rust library, and the list must work there. The spec's "order-preserving read/write next to `parse_pack_entries`" becomes the platform stores above, with the same TSV lines. Cost: two small parsers (Kotlin, Swift), pinned to one shared fixture.
- **Khmer normalization happens on load** (`khnormal` in `set_personal_words`); the file keeps what the person spelled. Cost: list shows the spelled form, commits use the normalized form (visually identical).
- **The spelling editor's logic lives in Rust (`khmerime_spell`)** so the keyboard and both apps behave identically. The iOS app links the existing xcframework for it (Task 9 measures the size cost and stops if it is large).
- **Segment case of Save:** the saved word replaces the tapped segment and the phrase stays open; whole-word case commits (spec). Cost: one extra Space for phrases.
- **iOS without Full Access:** ✎ still opens spell mode; Save shows `needs_full_access` in the strip and keeps the person in spell mode.
- **Smart-mode switch keeps saved words:** both bridges re-apply the word list after rebuilding the session.

## Review Focus

1. Personal word typed while Smart mode is on: the model refine arrives after a pause and must not push ★ off first place or change what Space commits. (Task 2 test `model_refinement_keeps_personal_first`.)
2. Toggling Smart mode in Settings rebuilds the session: saved words must still be there. (Tasks 4 and 5 bridge tests.)
3. Roman typed with different case or symbols (`Meyli`, `mey-li`) must match the saved key `meyli` via `normalize_pack_key`. (Task 2 test `personal_match_ignores_case_and_symbols`.)
4. Two spellings saved for one roman: both ★, newest first, and Space commits the newest. (Task 2 test `two_spellings_newest_first`.)
5. A corrupt or partially written file (blank lines, no tab, trailing `\r`) loads the good lines and never crashes the keyboard. (Tasks 6 and 7 store tests on the shared fixture.)

---

### Task 1: `khmerime_spell` crate — the spelling editor

**Files:**
- Create: `crates/spell/Cargo.toml` (package `khmerime_spell`, no dependencies), `crates/spell/src/lib.rs`, `crates/spell/src/syllables.rs`, `crates/spell/src/layout.rs`
- Modify: root `Cargo.toml` workspace members

**Interfaces:**
- Produces:
  ```rust
  pub enum SpellTab { Consonants, Vowels, Others }
  pub enum SpellKey { Text(String), Coeng, Backspace }   // one keycap
  pub struct SpellKeyRow { pub keys: Vec<(SpellKey, u8 /* width in columns */)> }
  pub fn spell_layout(tab: SpellTab) -> Vec<SpellKeyRow>
  pub fn tab_label(tab: SpellTab) -> &'static str        // "ក ខ គ" | "ា ិ ់" | "ឥ ១ ។"
  pub fn has_subscript_form(consonant: char) -> bool     // false only for 'ឡ'
  pub struct SpellSyllable { pub start: usize, pub end: usize, pub text: String } // char offsets
  pub struct SpellSnapshot {
      pub text: String, pub cursor: usize, pub tab: SpellTab, pub coeng_armed: bool,
      pub syllables: Vec<SpellSyllable>, pub selected_syllable: Option<usize>,
      pub parts: Vec<String>, pub selected_part: Option<usize>, pub can_save: bool,
  }
  pub struct SpellEditor { /* private */ }
  impl SpellEditor {
      pub fn new(initial: &str) -> Self;            // cursor at end, tab Consonants
      pub fn snapshot(&self) -> SpellSnapshot;
      pub fn press(&mut self, text: &str);          // a Text keycap
      pub fn toggle_coeng(&mut self);
      pub fn backspace(&mut self);
      pub fn set_tab(&mut self, tab: SpellTab);
      pub fn set_cursor(&mut self, char_index: usize); // snaps to nearest syllable boundary
      pub fn select_syllable(&mut self, index: usize);
      pub fn select_part(&mut self, index: usize);
      pub fn clear_selection(&mut self);
      pub fn text(&self) -> String;
  }
  ```

Rules the tests pin:
- **Layout** (widths in columns of 10; vowel tab rows are 8 across):
  - Consonants: `ក ខ គ ឃ ង ច ឆ ជ ឈ ញ` / `ដ ឋ ឌ ឍ ណ ត ថ ទ ធ ន` / `ប ផ ព ភ ម យ រ ល វ ស` / `ហ ឡ អ` (1 each), Coeng (4), Backspace (3).
  - Vowels: `ា ិ ី ឹ ឺ ុ ូ ួ` / `ើ ឿ ៀ េ ែ ៃ ោ ៅ` / `ុំ ំ ាំ ះ ុះ េះ ោះ ៈ` / Coeng, `់ ៉ ៊ ៍ ័ ៌`, Backspace (all 1).
  - Others: `០ … ៩` / `ឥ ឦ ឧ ឩ ឪ ឫ ឬ ឭ ឮ ឯ` / `ឰ ឱ ឲ ឳ ៏ ៎ ៗ ៛ « »` / `។ ៕ ៖ ? ! . - '` (1 each), Backspace (2).
- **Syllables:** a new syllable starts at every char that is not U+17B6–U+17D1, U+17D3, U+17DD, and not a consonant directly after U+17D2. U+17D2 + consonant belong to the syllable before.
- **Parts:** base char; each U+17D2+consonant pair as one part; every other char its own part. `ម៉ែ` → `["ម","៉","ែ"]`, `ស្រី` → `["ស","្រ","ី"]`.
- **Press:** inserts at cursor. A consonant while `coeng_armed` inserts `្`+consonant and disarms. After any consonant the tab becomes Vowels. `toggle_coeng` arms (or disarms) and sets the tab to Consonants. With a part selected, the press replaces that part (a consonant while armed replaces it with `្`+consonant), then clears the selection and puts the cursor after the replaced text.
- **Backspace:** with a part selected, deletes that part; else deletes the char before the cursor, and a `្`+consonant pair as one unit.
- `can_save` = text has at least one non-whitespace char.

- [ ] **Step 1: Write the failing tests** in `crates/spell/src/lib.rs` `#[cfg(test)]`:
  - `layout_rows_fill_ten_columns` — sum of widths per row is 10 for Consonants and Others, 8 for Vowels; consonant last row is `[ហ,ឡ,អ,Coeng×4,Backspace×3]`.
  - `meyli_fixed_from_guess` — `new("ម៉ែលី")`; `select_syllable(0)`; parts `["ម","៉","ែ"]`; `select_part(2)`; `press("ី")`; `select_syllable(1)`; `select_part(1)`; `press("ិ")`; `text() == "ម៉ីលិ"`.
  - `cluster_typed_without_leaving_vowel_tab` — `new("")`; `press("ស")` → tab Vowels; `toggle_coeng()` → tab Consonants, armed; `press("រ")` → `"ស្រ"`, disarmed, tab Vowels; `press("ី")` → `"ស្រី"`.
  - `syllables_split_on_bases` — `"ខ្ញុំស្រលាញ់"` gives syllables `["ខ្ញុំ","ស្រ","លា","ញ់"]`.
  - `cursor_snaps_to_syllable_boundary` — in `"ស្រី"`, `set_cursor(2)` gives cursor 4 (one syllable `[0,4)`; a tie goes to the end), `set_cursor(1)` gives 0.
  - `backspace_removes_coeng_pair` — `"ស្រ"` + backspace → `"ស"`.
  - `ru_has_no_subscript` — `has_subscript_form('ឡ') == false`, `has_subscript_form('រ') == true`.
  - `empty_text_cannot_save`.
- [ ] **Step 2: Run** `cargo test -p khmerime_spell` — Expected: FAIL (items not defined).
- [ ] **Step 3: Implement** the interfaces above in `lib.rs` (editor), `syllables.rs` (split + parts), `layout.rs` (rows, labels, subscript rule).
- [ ] **Step 4: Run** `cargo test -p khmerime_spell` — Expected: PASS. Then `cargo fmt --all` and `cargo clippy -p khmerime_spell -- -D warnings`.
- [ ] **Step 5: Commit** `feat(spell): spelling editor for personal words`

### Task 2: Personal words in the session (★ first on every path)

**Files:**
- Create: `crates/session/src/personal_words.rs`
- Modify: `crates/session/src/lib.rs` (mod + exports), `crates/session/src/adapter_contract.rs` (`CandidateDisplayEntry.personal`, `PhraseCandidate.personal`), `crates/session/src/ime_session.rs` (field `personal_pack: LexiconPack`, `personal_words: Vec<PersonalWord>`), `crates/session/src/segmented_session.rs` (call the pin after each candidate mutation), `crates/session/src/session_snapshot.rs` (fill `personal`)

**Interfaces:**
- Produces:
  ```rust
  pub struct PersonalWord { pub roman: String, pub khmer: String }   // Clone, Debug, PartialEq, Eq
  impl ImeSession {
      pub fn set_personal_words(&mut self, words: Vec<PersonalWord>); // oldest first; re-pins the live composition
      pub fn personal_words(&self) -> &[PersonalWord];
  }
  // adapter_contract additions:
  // CandidateDisplayEntry { .., pub personal: bool }
  // PhraseCandidate      { .., pub personal: bool }
  ```
- Internal: `pub(crate) fn pin_personal(&mut self)` — the single seam. Called at the end of `recompute_composition_state`, `replace_segment_input`, `apply_segmented_refinement`, `apply_refined_candidate`, `refine_segmented_with_visible_refiner`, and `set_personal_words`.

`set_personal_words` builds one `LexiconPack { id: "personal", version: "1", entries }`: key `normalize_pack_key(roman)`, value `khmerime_core::khnormal(khmer.trim(), "km")`, skipping empty keys/values, values ordered **newest first**, duplicates removed.

`pin_personal`:
1. `matches = Transliterator::lexicon_pack_exact_matches(&composition_raw, &[pack])`.
2. `self.candidates`: matches first, rest after, duplicates removed.
3. If matches are non-empty and `!selection_touched`: insert one `PhraseCandidate { text, segments: [PhraseSegment { input: composition_raw, output: text, roman_hints: [] }], from_model: false, lexicon_verified: true, personal: true }` per match at the front of `phrase_candidates` (remove same-text duplicates), set `selected_phrase_index = 0`, and rebuild the segmented session from phrase 0 (`rebuild_segmented_session_from_phrase_candidates`).
4. For every segment of the segmented session whose `input` has matches: put them first in `segment.candidates`, keeping the currently selected text selected (adjust `selected`).
5. While in Segment Edit Mode, apply step 4 only (steps 2–3 rebuild the segmented session and would drop the edit).

- [ ] **Step 1: Write the failing tests** in `personal_words.rs` using `test_support::session()` and `type_ascii`, with words `[("meyli","ម៉ីលិ")]` unless stated:
  - `personal_word_comes_first_and_space_commits_it` — type `meyli`; `snapshot().phrase_candidates[0].text == "ម៉ីលិ"` and `.personal`; `segment_preview` outputs concat to `"ម៉ីលិ"`; Space → `commit_text == Some("ម៉ីលិ")`.
  - `set_after_typing_repins_live_composition` — type first, then `set_personal_words`; same assertions.
  - `personal_match_ignores_case_and_symbols` — type `Meyli` → ★ first.
  - `two_spellings_newest_first` — words `[("meyli","ម៉ីលិ"),("meyli","ម៉ីលី")]`; phrase 0 is `"ម៉ីលី"`, phrase 1 `"ម៉ីលិ"`, both personal; Space commits `"ម៉ីលី"`.
  - `tapped_segment_shows_personal_candidate` — words `[("tov","ទៅៗ")]` (fixture has `tov`); type `khnhomtov`; `focus_segment(1)`; `process_key_event(Tab)`; `snapshot().candidate_display[0]` is `"ទៅៗ"` with `personal == true`; the strip still shows the phrase's original text for that segment until a candidate is chosen.
  - `non_matching_input_unchanged` — type `jea`; no candidate has `personal`.
  - `model_refinement_keeps_personal_first` — build with `segmented_default_session_like_ibus_bridge()` plus a visible refiner (reuse the refiner fixture in `test_support`), type `meyli`, call `refine_segmented_with_visible_refiner("meyli")` (session from `ImeSession::builder(..).visible_refiner(..)` with `SegmentedPreviewMode::Enabled`, reusing the refiner fixture behind `flat_default_session_with_split_refiners`); phrase 0 still `"ម៉ីលិ"`, Space commits it.
  - `empty_or_blank_entries_ignored` — words `[("", "ក"), ("ka", " ")]` → pack has no entries.
- [ ] **Step 2: Run** `cargo test -p khmerime_session personal_words` — Expected: FAIL.
- [ ] **Step 3: Implement** `PersonalWord`, the two methods, `pin_personal`, the call sites, and the `personal` flags (`CandidateDisplayEntry.personal` = candidate is in `lexicon_pack_exact_matches(candidate_input)`; every existing constructor of both structs sets `personal: false`).
- [ ] **Step 4: Run** `cargo test -p khmerime_session` and `cargo test --test decoder_golden` — Expected: all PASS (golden unchanged: personal words are empty by default).
- [ ] **Step 5: Commit** `feat(session): personal words ranked first with a ★ flag`

### Task 3: Session spell target and finish

**Files:**
- Modify: `crates/session/src/personal_words.rs`, `crates/session/src/lib.rs` (export `SpellTarget`)

**Interfaces:**
- Consumes: Task 2 `set_personal_words`, `pin_personal`.
- Produces:
  ```rust
  pub struct SpellTarget { pub segment_index: Option<usize>, pub roman: String, pub initial: String }
  impl ImeSession {
      pub fn spell_target(&self) -> Option<SpellTarget>;   // None when nothing is composing
      pub fn finish_spell(&mut self, target: &SpellTarget, khmer: &str) -> SessionResult;
  }
  ```
- `spell_target`: in Segment Edit Mode → `segment_index = Some(edit index)`, `roman` = that segment's input, `initial` = its selected text. Otherwise → `None` index, `roman = composition_raw`, `initial` = the strip text (concat of `segment_preview` outputs, or `candidates[selected_index]` with no segments).
- `finish_spell` (the caller has already added the word with `set_personal_words`): whole → commit `khnormal(khmer)`, reset, learn it into history; segment → select that word in the segment, leave Segment Edit Mode, keep composing, no commit.

- [ ] **Step 1: Write the failing tests:**
  - `spell_target_whole_word` — type `meyli` → `roman == "meyli"`, `segment_index == None`, `initial` equals the strip text.
  - `spell_target_tapped_segment` — type `khnhomtov`, focus 1, Tab → `segment_index == Some(1)`, `roman == "tov"`, `initial == "ទៅ"`.
  - `finish_whole_commits` — add word, `finish_spell` → `commit_text == Some("ម៉ីលិ")`, composition empty.
  - `finish_segment_keeps_phrase_open` — words `[("tov","ទៅៗ")]`, finish on segment 1 → `commit_text == None`, `segment_edit_active == false`, strip concat ends with `"ទៅៗ"`.
  - `no_target_when_idle`.
- [ ] **Step 2: Run** `cargo test -p khmerime_session spell` — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test -p khmerime_session` — Expected: PASS.
- [ ] **Step 5: Commit** `feat(session): spell target and save for personal words`

### Task 4: Android bridge (JNI) and Kotlin wrappers

**Files:**
- Modify: `adapters/android-ime/Cargo.toml` (dep `khmerime_spell`), `adapters/android-ime/src/lib.rs`
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/input/KhmerSpellEditor.kt`, `.../input/PersonalWord.kt`
- Modify: `.../input/KhmerImeSession.kt`, `.../input/KhmerRenderState.kt`
- Test: Rust `#[cfg(test)]` in `lib.rs`; `adapters/android-ime/app/src/test/java/com/khmerime/KhmerImeSessionContractTest.kt`, new `KhmerSpellEditorContractTest.kt`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces (JNI, all on the existing session handle unless noted):
  - `nativeSetPersonalWords(handle, tsv: JString): jstring` — the TSV file body (oldest first); returns render JSON.
  - `nativeSpellTarget(handle): jstring` — JSON `{"segment_index":int|null,"roman":str,"initial":str}` or `"null"`.
  - `nativeFinishSpell(handle, segmentIndex: jint /* -1 = whole */, roman: JString, initial: JString, khmer: JString): jstring` — render JSON incl. `commit_text`.
  - `KhmerSpellEditor` (class `com.khmerime.input.KhmerSpellEditor`, own handle): `nativeCreate(initial): jlong`, `nativeDestroy(h)`, `nativePress(h, text)`, `nativeToggleCoeng(h)`, `nativeBackspace(h)`, `nativeSetTab(h, tab: jint 0/1/2)`, `nativeSetCursor(h, index)`, `nativeSelectSyllable(h, i)`, `nativeSelectPart(h, i)`, `nativeClearSelection(h)` — each returns the `SpellSnapshot` as JSON; static `nativeLayout(tab: jint): jstring` (rows JSON `[[{"text":str|null,"kind":"text"|"coeng"|"backspace","width":int}]]`).
  - `RenderState` gains `phrase_candidates[].personal: bool` and `candidate_personal: Vec<bool>` (parallel to `candidates`, from `candidate_display`).
  - `set_model_mode` copies `personal_words()` into the rebuilt session.
  - Kotlin: `KhmerImeSession.setPersonalWords(tsv: String)`, `spellTarget(): SpellTarget?`, `finishSpell(target, khmer)`; `data class SpellTarget(segmentIndex: Int?, roman: String, initial: String)`; `KhmerSpellEditor` methods mirroring the natives and returning `SpellSnapshot` (Gson data class); `close()` calls `nativeDestroy`.
- The TSV is parsed in Rust with one helper `parse_personal_words_tsv(&str) -> Vec<PersonalWord>` in `khmerime_session::personal_words` (skip blank, untabbed, `\r`-trimmed lines). Swift gets its own parser in Task 7 because the iOS app also reads the file.

- [ ] **Step 1: Write failing tests:**
  - Rust `set_model_mode_keeps_personal_words` — set words, `set_model_mode(true)`, then `set_model_mode(false)`; `personal_words()` unchanged.
  - Rust `parse_personal_words_tsv_tolerates_bad_lines` on fixture `"meyli\tម៉ីលិ\r\n\nbroken line\nsorali\tសុរាលិ\n"` → 2 words in order.
  - Kotlin `KhmerImeSessionContractTest.personalWordFirstAndStarred` — `setPersonalWords("meyli\tម៉ីលិ")`, type `meyli`, `phraseCandidates[0].personal == true`, text `ម៉ីលិ`.
  - Kotlin `KhmerSpellEditorContractTest.meyliFix` — the Task 1 meyli sequence through the wrapper; `layout(0)` first row has 10 keys.
- [ ] **Step 2: Run** `cargo test -p khmerime_android_ime` and `make platform-test-android` — Expected: FAIL.
- [ ] **Step 3: Implement** the exports and wrappers (follow the existing `nativeFocusSegment` pattern for handle use and `render_json`).
- [ ] **Step 4: Run** both commands — Expected: PASS.
- [ ] **Step 5: Commit** `feat(android): bridge personal words and spelling editor`

### Task 5: iOS bridge (UniFFI) and Swift wrappers

**Files:**
- Modify: `adapters/ios-keyboard/Cargo.toml`, `adapters/ios-keyboard/src/lib.rs`, `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/KeyboardSession.swift`
- Test: Rust `#[cfg(test)]` in `lib.rs`; new `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Input/PersonalWordsBridgeTests.swift` (add to `project.yml`)

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces:
  - Records: `IosPersonalWord { roman, khmer }`, `IosSpellTarget { segment_index: Option<u32>, roman, initial }`, `IosSpellKey { text: Option<String>, kind: String /* text|coeng|backspace */, width: u8 }`, `IosSpellSyllable { start: u32, end: u32, text }`, `IosSpellSnapshot` (mirrors `SpellSnapshot`; `tab: u8`); `IosPhraseCandidate.personal: bool`; `IosRenderState.candidate_personal: Vec<bool>`.
  - `KhmerIMESession` methods: `set_personal_words(words: Vec<IosPersonalWord>) -> IosRenderState`, `spell_target() -> Option<IosSpellTarget>`, `finish_spell(target: IosSpellTarget, khmer: String) -> IosRenderState`. `set_model_mode` re-applies the words.
  - Object `KhmerSpellEditor` (`#[uniffi::constructor] new(initial: String)`) with `snapshot/press/toggle_coeng/backspace/set_tab/set_cursor/select_syllable/select_part/clear_selection` returning `IosSpellSnapshot`; free fn `spell_layout(tab: u8) -> Vec<Vec<IosSpellKey>>`.
  - Swift `KhmerImeSession` wrapper gains `setPersonalWords(_:)`, `spellTarget()`, `finishSpell(_:khmer:)`.

- [ ] **Step 1: Write failing tests:** Rust `set_model_mode_keeps_personal_words`; Swift `PersonalWordsBridgeTests.testPersonalWordFirst` and `testSpellEditorMeyliFix` (same values as Task 4).
- [ ] **Step 2: Run** `cargo test -p khmerime_ios_keyboard`, `make platform-build-ios`, `make platform-test-ios` — Expected: FAIL.
- [ ] **Step 3: Implement**; regenerate bindings with `make platform-build-ios` (it runs uniffi-bindgen and `xcodegen generate`).
- [ ] **Step 4: Run** the three commands — Expected: PASS.
- [ ] **Step 5: Commit** `feat(ios): bridge personal words and spelling editor`

### Task 6: Android keyboard — store, ★ chips, ✎ and spell mode

**Files:**
- Create: `.../input/PersonalWordsStore.kt`, `.../views/SpellStripView.kt`, `.../views/SpellKeyAreaView.kt`, `.../layout/SpellKeyRowSpec.kt`
- Modify: `.../service/KhmerInputMethodService.kt` (load store on `onStartInputView`, spell-mode swap in/out), `.../views/PreeditStripView.kt` (✎ button at right end while composing), `.../views/SuggestionChipView.kt` (★ marker for personal), `.../input/KhmerInputHandler.kt` (spell entry/exit/save), `res/values/strings.xml` (Copy keys)
- Test: `app/src/test/java/com/khmerime/PersonalWordsStoreTest.kt`, `SpellKeyRowSpecTest.kt`, `SuggestionStyleTest.kt` (★)

**Interfaces:**
- Consumes: Task 4 Kotlin API.
- Produces:
  - `class PersonalWordsStore(dir: File)`: `fun load(): List<PersonalWord>`, `fun loadIfChanged(): List<PersonalWord>?` (null when the file's mtime+size are unchanged), `fun add(roman: String, khmer: String)` (appends; an identical pair moves to the end), `fun remove(word: PersonalWord)`, `fun replace(old: PersonalWord, new: PersonalWord)`, `fun tsv(): String`. Writes go to `personal_words.tsv.tmp` then rename.
  - `object SpellKeyRowSpec { fun columnWidths(row: List<SpellKey>, totalWidthPx: Int): List<Int> }` — width per key = `totalWidth * key.width / columnsInRow` where columns = 10 (8 on the vowel tab).

Behaviour:
- ✎ shows at the strip's right end whenever `raw_preedit` is non-empty. Tap → `spellTarget()`; create `KhmerSpellEditor(target.initial)`; swap the strip for `SpellStripView` and the key layer for `SpellKeyAreaView` (inside `keyboardLayer`, same height).
- `SpellStripView`: ✕ left, roman top line, Khmer line with cursor, Save right (disabled when `!can_save`). Tap/drag along the Khmer line → `setCursor` at the char index under the finger. Tap a syllable → `selectSyllable`; the selected syllable gets a blue box; its parts replace the tab labels in `SpellKeyAreaView`'s tab row, and tapping a part calls `selectPart`.
- `SpellKeyAreaView`: tab row (three `tab_label`s or the parts), then the rows of `nativeLayout(tab)`. While `coeng_armed`, consonant keys show `្`+consonant and `ឡ` is dimmed and inert.
- Save → `store.add(target.roman, khmer)`; `session.setPersonalWords(store.tsv())`; `session.finishSpell(target, khmer)`; commit any `commit_text`; leave spell mode. ✕ leaves spell mode with no change.
- Candidate chips draw `★ ` (accent `#e8894e`) before the text when `personal`, in both the phrase wheel and the segment-edit candidate list.

- [ ] **Step 1: Write failing tests:** `PersonalWordsStoreTest` — `addThenLoadKeepsOrder`, `identicalPairMovesToEnd`, `loadsSharedFixtureSkippingBadLines` (fixture string from Task 4), `loadIfChangedReturnsNullWhenUntouched`, `writeIsAtomic` (tmp file gone after write); `SpellKeyRowSpecTest.consonantLastRowIsThreeFourThree` (1080 px → `[108,108,108,432,324]`); `SuggestionStyleTest.personalChipHasStar`.
- [ ] **Step 2: Run** `make platform-test-android` — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `make platform-test-android` — Expected: PASS. Then install a debug build on the emulator (`emulator-5554`) and check by hand: type `meyli` → ✎ → fix to ម៉ីលិ (per Task 1 sequence) → Save commits ម៉ីលិ; type `meyli` again → ★ ម៉ីលិ first and Space commits it; Smart mode on → same. Take screenshots for the owner.
- [ ] **Step 5: Commit** `feat(android): save personal words from the keyboard`

### Task 7: iOS keyboard — store, ★ chips, ✎ and spell mode

**Files:**
- Create: `swift/KhmerIMEKeyboard/Input/PersonalWordsStore.swift` (compiled into both the keyboard and app targets, like `SmartModePreference.swift`), `swift/KhmerIMEKeyboard/Views/SpellStripView.swift`, `swift/KhmerIMEKeyboard/Views/SpellKeyAreaView.swift`, `swift/KhmerIMEKeyboard/Layout/SpellKeyRowSpec.swift`
- Modify: `Input/KeyboardInputHandler.swift` (spell entry/exit/save), `Views/StripView.swift` (✎), `Views/PhraseWheelView.swift` and `Views/CandidateRowView.swift` (★), `Views/KeyboardRootView.swift` + `KeyboardState` + `KeyboardLayerVisibility` (new `.spell` state), `KeyboardViewController.swift` (load store in `viewWillAppear`), `Localizable` strings (Copy keys), `project.yml`
- Test: `KhmerIMEKeyboardTests/Input/PersonalWordsStoreTests.swift`, `KhmerIMEKeyboardTests/Layout/SpellKeyRowSpecTests.swift`

**Interfaces:**
- Consumes: Task 5 Swift API.
- Produces: `final class PersonalWordsStore` with `init(directory: URL)`, `static func appGroup() -> PersonalWordsStore?` (nil when the container URL is unavailable), `load() -> [IosPersonalWord]`, `loadIfChanged() -> [IosPersonalWord]?`, `add(roman:khmer:) throws`, `remove(_:) throws`, `replace(_:with:) throws`; atomic writes (`Data.write(options: .atomic)`). `enum SpellKeyRowSpec { static func columnWidths(_ row: [IosSpellKey], totalWidth: CGFloat) -> [CGFloat] }`.

Behaviour: identical to Task 6. Spell mode is a new `KeyboardState.spell`; `KeyboardRootView.apply` hides the QWERTY layer and shows `SpellKeyAreaView`. When `hasFullAccess` is false or `add` throws, Save leaves the person in spell mode and shows `needs_full_access` in the strip.

- [ ] **Step 1: Write failing tests:** the same five store tests as Task 6 (same fixture), `SpellKeyRowSpecTests.testConsonantLastRow` (390 pt → `[39,39,39,156,117]`), and `KeyboardInputHandlerTests.testSaveWithoutFullAccessStaysInSpellMode`.
- [ ] **Step 2: Run** `make platform-test-ios` — Expected: FAIL.
- [ ] **Step 3: Implement**, add files to `project.yml`, run `xcodegen generate`.
- [ ] **Step 4: Run** `make platform-test-ios` — Expected: PASS. Then run in the simulator and check the same flow as Task 6 (with Full Access on and off). Screenshots for the owner. Device installs use the AI build only.
- [ ] **Step 5: Commit** `feat(ios): save personal words from the keyboard`

### Task 8: Android saved-words screen

**Files:**
- Create: `.../dashboard/SavedWordsActivity.kt`, `.../dashboard/SavedWordsAdapter.kt`, `.../dashboard/SavedWordsFilter.kt`, `res/layout/activity_saved_words.xml`, `res/layout/item_saved_word.xml`
- Modify: `res/layout/fragment_settings.xml` (custom-words row: id, count instead of "coming soon", clickable), `.../dashboard/SettingsFragment.kt` (count + open activity), `AndroidManifest.xml` (activity; `FileProvider` for Export)
- Test: `app/src/test/java/com/khmerime/SavedWordsFilterTest.kt`

**Interfaces:**
- Consumes: Task 6 `PersonalWordsStore`; Task 4 `KhmerSpellEditor` (Khmer field editing reuses `SpellStripView` + `SpellKeyAreaView` as an in-app panel; the field has `showSoftInputOnFocus = false`).
- Produces: `object SavedWordsFilter { fun visible(words: List<PersonalWord>, query: String): List<Match> }` where `data class Match(val word: PersonalWord, val romanRange: IntRange?, val khmerRange: IntRange?)`; newest first; query matched case-insensitively against roman, and as a substring against Khmer; `const val SEARCH_THRESHOLD = 30`.

Behaviour (spec, Saved-words list): one line per word (Khmer left, roman muted right), newest first, no dividers/arrows/FAB; **+** in the header adds a blank row at the top in edit state; tap a row → edit in place with Delete and Done; swipe left or Delete opens a confirm box (`delete_title`, the word as `មីលី · meyli`, `delete` in red, `cancel`) and only `delete` there removes the word; empty state shows the `empty` line; at ≥ 30 words a thin scroll thumb shows and the search field is always visible with the count (`512`, `4 of 512` shown as `4 / 512`); ⋯ menu has Export only (share sheet, the file as-is, name `khmerime-words.tsv`). Two spellings of one roman stay separate rows. Done with an empty roman or empty Khmer is disabled.

- [ ] **Step 1: Write failing tests:** `SavedWordsFilterTest` — `newestFirst`, `matchesRomanIgnoringCase` (`MEY` finds `meyli`, range 0..2), `matchesKhmerSubstring` (`លិ` finds `ម៉ីលិ`), `emptyQueryReturnsAll`.
- [ ] **Step 2: Run** `make platform-test-android` — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** tests — Expected: PASS. On the emulator: add, edit, delete (confirm, then cancel and delete), search with a 40-word file, Export; then switch to the keyboard and confirm an edited word is ★ on the next keyboard open. Screenshots for the owner.
- [ ] **Step 5: Commit** `feat(android): saved words screen`

### Task 9: iOS saved-words screen

**Files:**
- Create: `swift/KhmerIME/Dashboard/SavedWordsViewController.swift`, `swift/KhmerIME/Dashboard/SavedWordsFilter.swift`
- Modify: `swift/KhmerIME/Dashboard/SettingsViewController.swift` (count, `didSelectRow` pushes the screen with the navigation bar shown), `swift/project.yml` (app target sources: `PersonalWordsStore.swift`, `SpellStripView.swift`, `SpellKeyAreaView.swift`, `SpellKeyRowSpec.swift`; link the Rust xcframework for `KhmerSpellEditor`)
- Test: `KhmerIMEKeyboardTests/Dashboard/SavedWordsFilterTests.swift` (or the app's test target if one exists)

**Interfaces:**
- Consumes: Task 7 store and spell views; Task 5 `KhmerSpellEditor`.
- Produces: `enum SavedWordsFilter { static func visible(_ words: [IosPersonalWord], query: String) -> [SavedWordMatch] }` with the same rules and threshold as Task 8.

Behaviour: same as Task 8, with swipe-to-delete via `UITableView` trailing actions (the action asks in a `UIAlertController`; a full swipe stops at the action) and Export via `UIActivityViewController`.

- [ ] **Step 1: Size check first.** Build the app target Release before and after linking the xcframework; record the app binary size delta. **If it grows by more than 5 MB, stop and ask the owner** (fallback options: a separate tiny xcframework for `khmerime_spell`, or editing the Khmer field with the system keyboard).
- [ ] **Step 2: Write failing tests:** the four filter tests from Task 8.
- [ ] **Step 3: Run** `make platform-test-ios` — Expected: FAIL.
- [ ] **Step 4: Implement**; `xcodegen generate`.
- [ ] **Step 5: Run** tests — Expected: PASS. Simulator check as in Task 8. Screenshots for the owner.
- [ ] **Step 6: Commit** `feat(ios): saved words screen`

### Task 10: Whole-branch check and owner review

- [ ] **Step 1: Run** `cargo fmt --all --check`, `cargo test`, `cargo test --test decoder_golden`, `make platform-test-android`, `make platform-test-ios` — Expected: all PASS.
- [ ] **Step 2:** Send the owner the screenshots from Tasks 6–9 and the **Copy** table; apply any further wording changes (list name ពាក្យរក្សាទុក and save-failed message មិនអាចរក្សាទុកបាន are decided).
- [ ] **Step 3: Commit** `chore(words): owner-confirmed Khmer labels`
