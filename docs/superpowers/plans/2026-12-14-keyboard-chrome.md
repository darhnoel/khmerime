# Keyboard Chrome Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the Android and iOS keyboards, row 1 holds ◐ ⚙ ✎ tool buttons when idle, row 2 holds the next-word row, and the 16 Khmer marks move onto A–M as long-press hints that fit inside their keys.

**Architecture:**
- Each platform gets a pure spec for the hint marks and the tools: `QuickAccessSpec.keyMarks`, `IdleToolSpec` and `HintFit`.
- The views draw those specs. The idle next-word row moves from the strip (row 1) to the candidate row (row 2), and the marks row is deleted.
- Android opens its existing app screens.
- On iOS, an in-keyboard panel swaps in for the key area, the way spell mode's key area does, and reuses the app's stores and preferences.

**Tech Stack:** Kotlin (Android IME, JVM unit tests), Swift/UIKit (iOS keyboard extension, XCTest). No Rust changes.

**Spec:** `docs/superpowers/specs/2026-12-14-keyboard-chrome-design.md`

## Global Constraints

- The keyboard height is identical whether idle or composing, and identical to today's height.
- Key marks, in key order:
  - A–L: ។ ៕ ៖ ៈ ៗ ៘ ៚ ៛ ៊
  - Z–N: ័ ៌ ៍ ៏ ៎ ៑
  - M: ៙
  Each key inserts the bare mark.
- Each hint sits in its key's top-right corner and never crosses the key's edge. A hint that already fits keeps the standard hint size (10 sp/pt). A hint that doesn't fit shrinks until it does. Combining marks show exactly one dotted circle: Android draws ◌ plus the mark; iOS draws the bare mark, because its shaper adds the circle.
- Hints follow the Q–P digit rule: they show only on the unshifted Khmer letter layer, never with Shift or in English mode.
- Hint long-press:
  - fires at 350 ms (`HINT_LONG_PRESS_MS` / `hintHoldDuration`);
  - mid-word, commits the word first, then inserts the mark (`sendLiteralKeycap`);
  - in Suggest Character, inserts without committing.
- Tools show only in Khmer mode when idle (no composition). Spelling mode, Segment Edit, Suggest Character and English mode keep today's rows. Suggest Character with no candidates leaves row 2 empty at the same height.
- Tool order: ◐ appearance, ⚙ settings, ✎ saved words. They sit as a centered group of round buttons, using the same press tint, haptic and glass styling as the next-word chips.
- ◐ glyphs: ◐ follow phone, ☀ light, ☾ dark. A tap cycles follow phone → light → dark → follow phone, saves the preference, and applies it at once.
- Khmer copy is used verbatim from the shipped app strings:
  - រូបរាង, តាមទូរស័ព្ទ, ភ្លឺ, ងងឹត
  - ការកំណត់
  - ពាក្យរក្សាទុក
  - បញ្ញាសិប្បនិម្មិត
  - ការទស្សន៍ទាយពាក្យបន្ទាប់
  - សម្អាតប្រវត្តិពាក្យ
  - សម្អាតប្រវត្តិពាក្យ? / ពាក្យដែលក្ដារចុចបានរៀនទាំងអស់នឹងត្រូវលុប។ ពាក្យរក្សាទុកនៅដដែល។ / សម្អាត / បោះបង់
  - ពេលវាយ ចុច ✎ ដើម្បីរក្សាទុកពាក្យដែលក្ដារចុចសរសេរខុស
  - លុប

  The one new line, approved by the owner, is សូមបើក Full Access ដើម្បីប្តូរការកំណត់.
- Accessibility labels:
  - tools: រូបរាង, ការកំណត់, ពាក្យរក្សាទុក;
  - all 16 marks carry a label. The 5 existing English labels stay; the other 11 use their Unicode character names in English, for example "Khmer sign bathamasat" for ៘.
- No Co-Authored-By trailer in commits. Never stage AI build files (`AiModelProvider.kt`, `src/debug/`, `src/release/`, `jniLibs/`, `assets/`), `local.properties`, `.kotlin/`, `.superpowers/`, or the `data/` / `logo` symlinks.

## Review Focus

1. **A slow tap on A–M while typing fast:** a tap under 350 ms types the letter, in keystroke order, never the mark. Owned by Tasks 1 and 4. The existing deferred-tap tests extend to an A–M key.
2. **Learned (★) next words in row 2:** a long-press still opens Forget, now anchored to row 2. The Undo notice draws over row 2. Owned by Tasks 2 and 5.
3. **◐ while the keyboard is open:** the height stays the same, the next-word row comes back, and the forget card or notice is closed. Owned by Tasks 3 and 6.
4. **iOS panel with Full Access off:** the controls are disabled and the note shows. Nothing writes. Owned by Task 7.
5. **The widest mark (៘ on H) on the narrowest phone:** it fits inside H. Owned by Tasks 1 (pure fit) and 4 (real font on a 375 pt layout).

---

### Task 1: Android — marks on A–M as fitted long-press hints

**Files:**
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/layout/QuickAccessSpec.kt`, `layout/KeyboardLayerSpec.kt`, `views/GlassKeyView.kt`, `service/KhmerInputMethodService.kt` (the hint wiring at about line 550)
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/layout/HintFit.kt`
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/QuickAccessSpecTest.kt`, `KeyboardLayerSpecTest.kt`, and a new `HintFitTest.kt`

**Interfaces:**
- Produces:
  - `QuickAccessSpec.keyMarks: List<QuickAccessItem>`: 16 items in key order (A..L, Z..N, M). `displayText` is ◌ plus the mark for a combining mark (Unicode category Mn/Mc, which includes ៊), otherwise the bare mark. `commitText` is the bare mark. `accessibilityLabel` is non-null for every item.
  - `KeyboardKey.hintInput: String? = null`: what a long-press inserts; when null, `hint` is inserted.
  - `KeyboardKey.hintLabel: String? = null`: the key's accessibility action label.
  - `HintFit.scale(glyphWidth: Float, glyphHeight: Float, boxWidth: Float, boxHeight: Float): Float` = `min(1f, boxWidth / glyphWidth, boxHeight / glyphHeight)`. Zero or negative glyph sizes return 1f.
  - `HintFit.box(keyWidth: Float, keyHeight: Float): Pair<Float, Float>` = `(keyWidth * 0.5f, keyHeight / 3f)`.
- `QuickAccessSpec.marks` stays in this task. Task 2 deletes it.

- [ ] **Step 1: Write the failing tests**

```kotlin
// QuickAccessSpecTest
@Test fun keyMarks_areInKeyOrder_withBareCommitText() {
    assertEquals(
        listOf("។","៕","៖","ៈ","ៗ","៘","៚","៛","៊","័","៌","៍","៏","៎","៑","៙"),
        QuickAccessSpec.keyMarks.map { it.commitText },
    )
}
@Test fun keyMarks_combiningMarksShowOneDottedCircle() {
    assertEquals("◌៊", QuickAccessSpec.keyMarks[8].displayText)
    assertEquals("◌័", QuickAccessSpec.keyMarks[9].displayText)
    assertEquals("។", QuickAccessSpec.keyMarks[0].displayText)
}
@Test fun keyMarks_allHaveAccessibilityLabels() {
    assertTrue(QuickAccessSpec.keyMarks.all { !it.accessibilityLabel.isNullOrBlank() })
}
// KeyboardLayerSpecTest
@Test fun khmerMiddleAndBottomRows_carryMarkHints() {
    val rows = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty)
    assertEquals(listOf("។","៕","៖","ៈ","ៗ","៘","៚","៛","◌៊"), rows[1].map { it.hint })
    assertEquals(listOf(null,"◌័","◌៌","◌៍","◌៏","◌៎","◌៑","៙",null), rows[2].map { it.hint })
    assertEquals("៊", rows[1][8].hintInput)
}
@Test fun englishRows_haveNoMarkHints() {
    val rows = KeyboardLayerSpec.rows(KeyboardLayer.Qwerty, ShiftState.Off)
    assertTrue((rows[1] + rows[2]).all { it.hint == null })
}
// HintFitTest
@Test fun aGlyphThatFits_keepsItsSize() = assertEquals(1f, HintFit.scale(10f, 10f, 20f, 15f))
@Test fun aWideGlyph_shrinksToTheBoxWidth() = assertEquals(0.5f, HintFit.scale(40f, 10f, 20f, 15f))
@Test fun aTallGlyph_shrinksToTheBoxHeight() = assertEquals(0.5f, HintFit.scale(10f, 30f, 20f, 15f))
@Test fun box_isHalfTheWidthAndAThirdOfTheHeight() = assertEquals(20f to 15f, HintFit.box(40f, 45f))
```

- [ ] **Step 2: Run and verify they fail.** Run `cd adapters/android-ime && JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" ./gradlew :app:testDebugUnitTest --tests '*QuickAccessSpecTest' --tests '*KeyboardLayerSpecTest' --tests '*HintFitTest'`. Expected: compile failure (`keyMarks`, `hintInput`, `HintFit` undefined).

- [ ] **Step 3: Implement.**
  - **Specs:** add `keyMarks` with the labels, `hintInput`, `hintLabel` and `HintFit`. Pass mark hints to `letters("asdfghjkl"…)` and `letters("zxcvbnm"…)` when `shift == null`.
  - **`GlassKeyView.drawHint`:**
    - measure the hint with `hintPaint.getTextBounds` at the 10 sp base size;
    - compute `HintFit.box` from the key's visual width and height minus `HINT_MARGIN_DP` on both sides;
    - set `textSize = base * HintFit.scale(...)`;
    - draw in the top-right corner, keeping the existing margin.
  - **Long-press:** `onHintLongPress` passes `key.hintInput ?: key.hint`.
  - **Accessibility:** add a custom accessibility action labelled `hintLabel` that does the same.

- [ ] **Step 4: Run** `JAVA_HOME=… make platform-test-android`. Expected: 0 failures.

- [ ] **Step 5: Commit** `feat(android): Khmer marks on A–M as long-press hints that fit their keys`

### Task 2: Android — idle tools in row 1, next words in row 2, marks row removed

**Files:**
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/layout/IdleToolSpec.kt`
- Modify: `views/PreeditStripView.kt` (remove `showIdleWords` / the word scroll, add `showIdleTools`), `service/KhmerInputMethodService.kt` (`renderIdleKhmerTray`, `renderQuickAccessMarks`, `applyChrome`, `onNextWordLongPress`), `res/layout/keyboard.xml` (remove `quick_access_row`), `input/KeyboardAppearance.kt`
- Delete: `views/QuickAccessRowView.kt`, `QuickAccessSpec.marks` and its tests
- Test: new `IdleToolSpecTest.kt`, `KeyboardAppearanceTest.kt`, `QuickAccessSpecTest.kt`

**Interfaces:**
- Consumes: `NextWordItem`, `SuggestionRowSpec.content`, `RowContent`, `ForgetCardView.attachTo(anchor, row)` from kb/next.
- Produces:
  - `enum class IdleTool { Appearance, Settings, SavedWords }`
  - `object IdleToolSpec`:
    - `val tools: List<IdleTool>` (that order);
    - `fun glyph(tool: IdleTool, appearance: KeyboardAppearance): String`;
    - `@StringRes fun label(tool: IdleTool): Int`, using `R.string.settings_appearance`, `R.string.dashboard_tab_settings` and `R.string.settings_custom_words`.
  - `fun KeyboardAppearance.next(): KeyboardAppearance`
  - `PreeditStripView.showIdleTools(appearance: KeyboardAppearance, onTap: (IdleTool) -> Unit)`
  - `KhmerInputMethodService.onIdleTool(tool: IdleTool)`: an empty hook here, filled in by Task 3.

- [ ] **Step 1: Write the failing tests**

```kotlin
@Test fun tools_areAppearanceSettingsSavedWords() =
    assertEquals(listOf(IdleTool.Appearance, IdleTool.Settings, IdleTool.SavedWords), IdleToolSpec.tools)
@Test fun appearanceGlyph_followsTheChoice() {
    assertEquals("◐", IdleToolSpec.glyph(IdleTool.Appearance, KeyboardAppearance.System))
    assertEquals("☀", IdleToolSpec.glyph(IdleTool.Appearance, KeyboardAppearance.Light))
    assertEquals("☾", IdleToolSpec.glyph(IdleTool.Appearance, KeyboardAppearance.Dark))
    assertEquals("⚙", IdleToolSpec.glyph(IdleTool.Settings, KeyboardAppearance.Dark))
    assertEquals("✎", IdleToolSpec.glyph(IdleTool.SavedWords, KeyboardAppearance.Dark))
}
@Test fun next_cyclesSystemLightDark() {
    assertEquals(KeyboardAppearance.Light, KeyboardAppearance.System.next())
    assertEquals(KeyboardAppearance.Dark, KeyboardAppearance.Light.next())
    assertEquals(KeyboardAppearance.System, KeyboardAppearance.Dark.next())
}
```

- [ ] **Step 2: Run and verify they fail** with the Task 1 gradle command (`--tests '*IdleToolSpecTest' --tests '*KeyboardAppearanceTest'`). Expected: compile failure.

- [ ] **Step 3: Implement.**
  - **Row 1, idle:** `showIdleTools` draws three round buttons, centered as a group, each with its glyph, label and tap feedback. ✎ for composing is unchanged.
  - **Row 2, idle:** `renderIdleKhmerTray` draws `SuggestionRowSpec.content(...)` in the candidate row through `candidateChipPool`:
    - each word is a chip sized to its word, in a row that scrolls;
    - a tap calls `acceptPrediction`;
    - a learned word answers a long-press;
    - `RowContent.Digits` draws the digits in the same row.
  - **Forget anchor:** `onNextWordLongPress` anchors the card with `row = candidateScroll`.
  - **Suggest Character with no candidates:** `renderQuickAccessMarks` becomes an empty row 2.
  - **Clean-up:** delete the marks row, its layout entry, `QuickAccessSpec.marks` and its tests.

- [ ] **Step 4: Add the Review Focus 2 test.** In `ForgetCardAttachmentTest`, add `noticeFollowingANextWordCard_drawsOverTheCandidateRow`: attach with a stand-in row and assert that the notice draws over that row. Then run `make platform-test-android`. Expected: 0 failures.

- [ ] **Step 5: Commit** `feat(android): idle tools in row 1 and next words in row 2`

### Task 3: Android — tool actions

**Files:**
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/layout/IdleToolAction.kt`
- Modify: `service/KhmerInputMethodService.kt`
- Test: new `IdleToolActionTest.kt`

**Interfaces:**
- Consumes: `IdleTool`, `KeyboardAppearance.next()`, `onIdleTool` (Task 2).
- Produces: `sealed interface IdleToolAction { data class SetAppearance(val appearance: KeyboardAppearance); data object OpenSettings; data object OpenSavedWords }` and `fun IdleToolAction.Companion.forTool(tool: IdleTool, current: KeyboardAppearance): IdleToolAction` (or a top-level `idleToolAction(tool, current)`).

- [ ] **Step 1: Write the failing test**

```kotlin
@Test fun appearanceTool_setsTheNextAppearance() =
    assertEquals(IdleToolAction.SetAppearance(KeyboardAppearance.Dark), idleToolAction(IdleTool.Appearance, KeyboardAppearance.Light))
@Test fun settingsTool_opensSettings() =
    assertEquals(IdleToolAction.OpenSettings, idleToolAction(IdleTool.Settings, KeyboardAppearance.System))
@Test fun savedWordsTool_opensSavedWords() =
    assertEquals(IdleToolAction.OpenSavedWords, idleToolAction(IdleTool.SavedWords, KeyboardAppearance.System))
```

- [ ] **Step 2: Run and verify it fails.**

- [ ] **Step 3: Implement `onIdleTool`** by switching on `idleToolAction(tool, KeyboardAppearancePreference.get(this))`.
  - **SetAppearance:**
    - save the new appearance;
    - rebuild the input view with `setInputView(onCreateInputView())`, at the same height;
    - re-run `renderIdleKhmerTray` so the next-word row comes back;
    - `forgetFlow.reset()` is already called on rebuild.
  - **OpenSettings:** `startActivity(Intent(this, DashboardActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))`.
  - **OpenSavedWords:** the same, with `SavedWordsActivity`.

- [ ] **Step 4: Run** `make platform-test-android`. Expected: 0 failures.

- [ ] **Step 5: Commit** `feat(android): ◐ cycles the look live, ⚙ and ✎ open the app`

### Task 4: iOS — marks on A–M as fitted long-press hints

**Files:**
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Layout/KeyboardChrome.swift` (`QuickAccessSpec`), `Layout/KeyboardLayerFactory.swift`, `Views/KeyStyle.swift` (`GlassKeyButton` hint layout and accessibility)
- Create: `KhmerIMEKeyboard/Layout/HintFit.swift`
- Test: `KhmerIMEKeyboardTests/Layout/KeyboardChromeTests.swift`, `Layout/KeyboardLayerFactoryTests.swift`, `Views/GlassKeyButtonTests.swift`, and a new `Layout/HintFitTests.swift`

**Interfaces:**
- Produces:
  - `QuickAccessSpec.keyMarks: [QuickAccessItem]`: the same order as Android. `displayText` equals `commitText`, the bare mark. Every item has an `accessibilityLabel`.
  - `KeyboardLayerFactory.middleRowHints` and `.bottomRowHints`, plus `khmerHint(forLetter:)` covering A–M.
  - `enum HintFit { static func scale(glyph: CGSize, box: CGSize) -> CGFloat; static func box(forKey: CGSize) -> CGSize }`, with the same formulas as Android.
  - `GlassKeyButton.hintAccessibilityLabel: String?`, exposed as a `UIAccessibilityCustomAction`.

- [ ] **Step 1: Write the failing tests**

```swift
func test_keyMarks_areInKeyOrder_bare() {
    XCTAssertEqual(QuickAccessSpec.keyMarks.map(\.commitText),
        ["។","៕","៖","ៈ","ៗ","៘","៚","៛","៊","័","៌","៍","៏","៎","៑","៙"])
    XCTAssertEqual(QuickAccessSpec.keyMarks.map(\.displayText), QuickAccessSpec.keyMarks.map(\.commitText))
    XCTAssertTrue(QuickAccessSpec.keyMarks.allSatisfy { !($0.accessibilityLabel ?? "").isEmpty })
}
func test_khmerMiddleAndBottomRows_haveMarkHints() { /* hints(in:) helper: a..l → first 9, z..n → next 6, m → ៙ */ }
func test_englishRows_haveNoMarkHints_andKhmerRestoresThem() { /* applyEnglishShift(.off) then nil */ }
func test_hintFit_shrinksOnlyWhatOverflows() {
    XCTAssertEqual(HintFit.scale(glyph: CGSize(width: 10, height: 10), box: CGSize(width: 20, height: 15)), 1)
    XCTAssertEqual(HintFit.scale(glyph: CGSize(width: 40, height: 10), box: CGSize(width: 20, height: 15)), 0.5)
}
func test_everyMarkHint_fitsInsideItsKey_onAnIPhoneSEWidth() {
    // Build the Khmer qwerty layer in a 375-pt-wide root, lay it out, then for every A–M key:
    // XCTAssertTrue(key.bounds.contains(hintLabelFrame)) and hint font size <= GlassColorSpec.keyHintFontSize
}
func test_markKey_slowTapUnder350ms_typesTheLetter() { /* GlassKeyButtonTests pattern on an "h" key with hint ៘ */ }
```

- [ ] **Step 2: Run and verify they fail.** Run `make platform-build-ios && make platform-test-ios`. Expected: compile failures in the new tests.

- [ ] **Step 3: Implement.**
  - Add `keyMarks` with the labels, the factory hints, `HintFit`, and `layoutHintLabel` sizing from `sizeThatFits` at the base font.
  - Shrink the font by `scale`, then re-measure.
  - Add the custom accessibility action.
  - `wireHintKeys` already covers every `letterKeyTag` key.

- [ ] **Step 4: Run** `make platform-build-ios && make platform-test-ios`. Expected: only the 2 baseline failures, `test_sendChar_multipleChars_rendersArriveInKeystrokeOrder` and `test_forwardInput_invalidatesInFlightBackspaceRender`.

- [ ] **Step 5: Commit** `feat(ios): Khmer marks on A–M as long-press hints that fit their keys`

### Task 5: iOS — idle tools in row 1, next words in row 2, marks row removed

**Files:**
- Create: `KhmerIMEKeyboard/Layout/IdleToolSpec.swift`, `KhmerIMEKeyboard/Input/ChromeCopy.swift`
- Modify:
  - `Views/KeyboardRootView.swift`: the `KeyboardStripDisplaying` protocol and `showQuickAccess`;
  - `Views/StripView.swift`: drop the idle word row, add the tools;
  - `Views/CandidateRowView.swift` and `Views/CandidateSurfaceView.swift`: add the idle word row and drop the marks;
  - `Controller/KeyboardViewController.swift`: `renderChrome`, `case .quickAccess` and `.charPickQuickAccess`;
  - `Layout/KeyboardChrome.swift`: delete `QuickAccessSpec.marks`.
- Test: `StripViewTests`, `CandidateRowViewTests`, `KeyboardRootViewTests`, `KeyboardChromeTests`, and a new `IdleToolSpecTests`

**Interfaces:**
- Produces:
  - `enum IdleTool: CaseIterable { case appearance, settings, savedWords }`
  - `enum IdleToolSpec`:
    - `static let tools: [IdleTool]`;
    - `static func glyph(_ tool: IdleTool, appearance: KeyboardAppearance) -> String`;
    - `static func accessibilityLabel(_ tool: IdleTool) -> String` (រូបរាង / ការកំណត់ / ពាក្យរក្សាទុក).
  - `enum ChromeCopy`: every Khmer string from Global Constraints that the keyboard target needs.
  - `KeyboardStripDisplaying.showIdleTools(appearance: KeyboardAppearance, active: IdleTool?, onTap: @escaping (IdleTool) -> Void)`
  - `KeyboardCandidateRowDisplaying.showIdleWords(_ items: [IosNextWordItem], onTap: @escaping (String) -> Void, onLongPress: @escaping (IosNextWordItem, CGRect) -> Void)`, with the same look as kb/next's StripView row, moved into the candidate row.
  - `KeyboardCandidateRowDisplaying.showIdleDigits(onSelected: @escaping (QuickAccessItem) -> Void)`
  - `KeyboardRootView.showIdleChrome(content: RowContent, appearance: KeyboardAppearance, activeTool: IdleTool?, onTool: @escaping (IdleTool) -> Void, onWordTapped: @escaping (String) -> Void, onWordLongPress: @escaping (IosNextWordItem, CGRect) -> Void, onDigit: @escaping (QuickAccessItem) -> Void)`
  - `KeyboardRootView.showCharPickEmpty()`
  - `KeyboardViewController.idleToolTapped(_ tool: IdleTool)`: an empty hook here, filled in by Tasks 6–8.

- [ ] **Step 1: Write the failing tests.**
  - The IdleToolSpec order and glyphs, as in Task 2.
  - `test_showIdleTools_drawsThreeCenteredButtons_andHidesTheSpellButton`.
  - `test_candidateRow_showIdleWords_chipsFitTheirWordsAndTheRowScrolls`, moved from StripViewTests.
  - `test_idleChrome_rowsKeepTheirHeights`: `rows == .stripAndCandidate` for `.quickAccess`.
  - `test_charPickEmpty_showsNoMarks`.
  - `test_learnedWordLongPress_inRow2_opensForgetAnchoredToRow2` (Review Focus 2).

- [ ] **Step 2: Run and verify they fail.** Expected: compile failures.

- [ ] **Step 3: Implement.** Move the scrolling word row from `StripView` into `CandidateRowView`, keeping its constants (padding 14, gap 6, max 8). Then:
  - add the tool buttons to `StripView`;
  - re-point `renderChrome` to `showIdleChrome` and `showCharPickEmpty`;
  - re-anchor the Forget card and notice to the candidate row for idle words;
  - delete the marks row path and `QuickAccessSpec.marks`.

- [ ] **Step 4: Run** the iOS build and tests. Expected: only the 2 baseline failures.

- [ ] **Step 5: Commit** `feat(ios): idle tools in row 1 and next words in row 2`

### Task 6: iOS — ◐ cycles the look live

**Files:**
- Modify: `KhmerIMEKeyboard/Input/KeyboardAppearancePreference.swift`, `Controller/KeyboardViewController.swift`
- Test: `KhmerIMEKeyboardTests/Input/KeyboardAppearanceTests.swift`

**Interfaces:**
- Consumes: `idleToolTapped` (Task 5).
- Produces:
  - `extension KeyboardAppearance { var next: KeyboardAppearance }`
  - `KeyboardViewController.applyAppearance(_ appearance: KeyboardAppearance)`. It sets `overrideUserInterfaceStyle` and `view.backgroundColor` (the three lines from `viewWillAppear`), then re-renders the chrome. `viewWillAppear` calls it too.

- [ ] **Step 1: Write the failing tests:** `test_next_cyclesSystemLightDark`, and `test_appearanceTool_savesTheNextChoice` (injected `UserDefaults`).
- [ ] **Step 2: Run and verify they fail.**
- [ ] **Step 3: Implement.** `.appearance` saves `next`, calls `applyAppearance`, closes any forget card (`endForget()`), and redraws the idle chrome so the glyph updates.
- [ ] **Step 4: Run** the iOS build and tests. Expected: only the 2 baseline failures.
- [ ] **Step 5: Commit** `feat(ios): ◐ cycles the keyboard look live`

### Task 7: iOS — in-keyboard Settings panel

**Files:**
- Create:
  - `KhmerIMEKeyboard/Layout/SettingsPanelModel.swift` (pure);
  - `KhmerIMEKeyboard/Views/ChromePanelView.swift`: hosts the pages, takes the key-area height, and scrolls inside;
  - `KhmerIMEKeyboard/Views/SettingsPanelPage.swift`.
- Modify: `Views/KeyboardRootView.swift` (add `chromePanelView` as a hidden sibling pinned like `spellKeyAreaView`, and `showPanel(_:)`), `Controller/KeyboardViewController.swift`
- Test: new `SettingsPanelModelTests`, `KeyboardRootViewTests`

**Interfaces:**
- Consumes: `idleToolTapped`, `applyAppearance`, `ChromeCopy`, `SmartModePreference`, `NextWordPreference`, `LearnedWordsStore.appGroup()?.clear()`, `hasFullAccess`.
- Produces:
  - `enum PanelPage { case settings, savedWords }`
  - `KeyboardRootView.showPanel(_ page: PanelPage?)`. With nil, the keys show. Otherwise the panel covers the key area at `metrics.idleKeyboardHeight`, and rows 1 and 2 stay.
  - `KeyboardViewController.activePanel: PanelPage?`. A tap on ⚙ toggles `.settings`. Starting to compose, or any key path that leaves idle, closes the panel.
  - `struct SettingsPanelModel`:
    - `init(smartAvailable: Bool, fullAccess: Bool, smart: Bool, appearance: KeyboardAppearance, nextWord: Bool)`;
    - `var rows: [SettingsPanelRow]`;
    - `var note: String?` (the Full Access line when `!fullAccess`);
    - `var controlsEnabled: Bool`.
  - `enum SettingsPanelRow: Equatable { case smartMode(Bool), appearance(KeyboardAppearance), nextWord(Bool), clearHistory }`
  - `KeyboardViewController.smartModeAvailable: Bool`, captured from `AiModelArming.armIfNeeded()`.

- [ ] **Step 1: Write the failing tests**

```swift
func test_rows_includeSmartModeOnlyWhenAvailable() {
    XCTAssertEqual(SettingsPanelModel(smartAvailable: false, fullAccess: true, smart: false, appearance: .system, nextWord: true).rows,
                   [.appearance(.system), .nextWord(true), .clearHistory])
    XCTAssertEqual(SettingsPanelModel(smartAvailable: true, fullAccess: true, smart: true, appearance: .dark, nextWord: false).rows.first,
                   .smartMode(true))
}
func test_withoutFullAccess_controlsAreDisabled_andTheNoteShows() {
    let m = SettingsPanelModel(smartAvailable: true, fullAccess: false, smart: false, appearance: .system, nextWord: true)
    XCTAssertFalse(m.controlsEnabled)
    XCTAssertEqual(m.note, "សូមបើក Full Access ដើម្បីប្តូរការកំណត់")
}
func test_showPanel_coversTheKeyArea_atTheSameHeight() { /* KeyboardRootView: panel frame == qwerty frame; qwerty hidden */ }
```

- [ ] **Step 2: Run and verify they fail.**

- [ ] **Step 3: Implement the page.**
  - **Smart mode:** a switch. It calls `SmartModePreference().setEnabled` and `session.setModelMode`.
  - **Appearance:** a three-way segment. It saves the choice and calls `applyAppearance`.
  - **Next-word learning:** a switch. It calls `NextWordPreference().setEnabled` and refreshes the idle row.
  - **Clear history:** opens an in-panel confirm (title, message, សម្អាត / បោះបង់; no UIAlertController). Clearing runs on a background queue, then the handler adopts an empty learned file through its existing learned-words adoption path, and the idle row refreshes.
  - **Close:** ✕, or a second tap on ⚙.
  - **Toggled state:** ⚙ shows active while the panel is open (`activeTool`).

- [ ] **Step 4: Run** the iOS build and tests. Expected: only the 2 baseline failures.

- [ ] **Step 5: Commit** `feat(ios): ⚙ opens a settings panel inside the keyboard`

### Task 8: iOS — in-keyboard Saved words page

**Files:**
- Create: `KhmerIMEKeyboard/Views/SavedWordsPanelPage.swift`, `KhmerIMEKeyboard/Layout/SavedWordsPanelModel.swift` (pure)
- Modify: `Views/ChromePanelView.swift`, `Controller/KeyboardViewController.swift`
- Test: new `SavedWordsPanelModelTests`

**Interfaces:**
- Consumes: `PanelPage.savedWords`, `showPanel`, `PersonalWordsStore.appGroup()` (`load()`, `remove(_:)`), `hasFullAccess`.
- Produces:
  - `struct SavedWordsPanelModel { init(words: [PersonalWord], fullAccess: Bool); var lines: [PersonalWord]; var emptyText: String?; var canRemove: Bool }`
  - The lines are newest first, matching the app's `SavedWordsViewController`, so `load()` is reversed.
  - `emptyText` is the app's `savedWords.empty` line.

- [ ] **Step 1: Write the failing tests:**
  - `test_lines_areNewestFirst`;
  - `test_empty_showsTheAppsEmptyLine` (`"ពេលវាយ ចុច ✎ ដើម្បីរក្សាទុកពាក្យដែលក្ដារចុចសរសេរខុស"`);
  - `test_withoutFullAccess_nothingCanBeRemoved`.
- [ ] **Step 2: Run and verify they fail.**
- [ ] **Step 3: Implement.**
  - The idle ✎ toggles `.savedWords`.
  - Each line shows the Khmer and the roman, with ⊘ labelled លុប.
  - Removing runs on the existing personal-words queue. The keyboard's personal words then reload through the existing `loadIfChanged` path.
  - Without Full Access, the page shows the Full Access note.
- [ ] **Step 4: Run** the iOS build and tests. Expected: only the 2 baseline failures.
- [ ] **Step 5: Commit** `feat(ios): ✎ opens the saved words inside the keyboard`

### Task 9: Whole-suite and device check

- [ ] **Step 1: Run** `cargo fmt --all --check && cargo test`. Expected: 0 failed.
- [ ] **Step 2: Run** `make platform-test-android`. Expected: 0 failures.
- [ ] **Step 3: Run** `make platform-build-ios && make platform-test-ios`. Expected: only the 2 baseline failures.
- [ ] **Step 4: Device check, with the owner's OK for each install (AI builds).** Check on each phone:
  - the look in light and dark;
  - every A–M hint inside its key;
  - long-press A gives ។ and long-press M gives ៙;
  - a fast tap on H types h;
  - ◐ cycles at the same height;
  - ⚙ and ✎ open the right place;
  - Forget from row 2;
  - on iOS, the panel with Full Access on and off.
