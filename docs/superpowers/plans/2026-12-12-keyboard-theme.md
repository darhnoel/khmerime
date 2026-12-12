# Keyboard Light/Dark Setting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Settings choice on iOS and Android that makes the keyboard follow the phone, stay light, or stay dark.

**Architecture:** Each platform stores the choice next to the Smart mode preference and overrides light/dark once for the whole keyboard. Android builds every keyboard view from a context with the night-mode bits forced; iOS sets `overrideUserInterfaceStyle` on the keyboard view controller. The existing colour code (`GlassColorSpec`, `isDark` checks) is unchanged.

**Tech Stack:** Kotlin (Android IME, JUnit + instrumented tests), Swift/UIKit (keyboard extension, XCTest), xcodegen.

**Spec:** `docs/superpowers/specs/2026-12-12-keyboard-theme-design.md`

## Global Constraints

- Stored value key `keyboard_appearance`, values `"system"`, `"light"`, `"dark"`; missing or unknown value means `"system"`.
- Android store: `SharedPreferences` named `khmerime_settings` (same as `SmartModePreference`).
- iOS store: App Group `UserDefaults(suiteName: "group.com.khmerime")` (same as `SmartModePreference`).
- Labels (Khmer): row **រូបរាង**; choices in this order **តាមទូរស័ព្ទ** (system) · **ភ្លឺ** (light) · **ងងឹត** (dark).
- The keyboard reads the choice each time it opens.
- Commit only when the user asks; no Co-Authored-By trailer in this repo.
- New iOS source and test files go in the test target of `adapters/ios-keyboard/swift/project.yml`; run `xcodegen generate` after.

## Review Focus

- Suggestion chips come from a service-scoped pool (`candidateChipPool`); chips created before a theme change must not keep the old colours. `onCreateInputView` already clears the pool; Task 2 Step 5 makes its factory use `keyboardContext`; Task 5 Step 4 checks suggestions on device after switching.
- The key preview popup is created with its own context; it must use the forced mode too. Task 2 Step 5 builds it from `keyboardContext`; Task 5 Step 4 checks a long-press preview in each mode.
- With "follow phone", switching the phone between light and dark while the keyboard is open must still recolour it (the framework rebuilds the input view on config change). Task 5 Step 4 checks it on the Pixel.
- On iOS, a host field that asks for a dark keyboard (`keyboardAppearance = .dark`) while the choice is light must show light. Covered by Task 4's override (the override wins over the host's request); checked on device in Task 5.
- A stored value from a future version (e.g. `"sepia"`) must fall back to follow phone, not crash. Tests in Tasks 1 and 4.

---

### Task 1: Android appearance preference

**Files:**
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/input/KeyboardAppearance.kt`
- Test: `adapters/android-ime/app/src/test/java/com/khmerime/KeyboardAppearanceTest.kt`

**Interfaces:**
- Produces:
  - `enum class KeyboardAppearance(val key: String) { System("system"), Light("light"), Dark("dark") }`
  - `KeyboardAppearance.fromKey(key: String?): KeyboardAppearance` (unknown/null → `System`)
  - `KeyboardAppearance.isDark(systemDark: Boolean): Boolean`
  - `object KeyboardAppearancePreference { fun get(context: Context): KeyboardAppearance; fun set(context: Context, value: KeyboardAppearance) }`

- [ ] **Step 1: Write the failing tests** in `KeyboardAppearanceTest`:
  - `fromKeyReadsEachStoredValue`: `fromKey("system") == System`, `"light" → Light`, `"dark" → Dark`.
  - `unknownOrMissingValueFollowsThePhone`: `fromKey(null) == System`, `fromKey("sepia") == System`.
  - `systemFollowsThePhone`: `System.isDark(true) == true`, `System.isDark(false) == false`.
  - `lightAndDarkIgnoreThePhone`: `Light.isDark(true) == false`, `Dark.isDark(false) == true`.
- [ ] **Step 2: Run and see them fail**
  Run (from `adapters/android-ime`, `JAVA_HOME` = Android Studio JBR): `./gradlew :app:testDebugUnitTest --tests 'com.khmerime.KeyboardAppearanceTest'`
  Expected: compile failure, `KeyboardAppearance` unresolved.
- [ ] **Step 3: Implement `KeyboardAppearance.kt`** with the interfaces above; the preference mirrors `SmartModePreference` (same prefs name, key `keyboard_appearance`).
- [ ] **Step 4: Run the tests again.** Expected: 4 pass.

### Task 2: Android keyboard uses the chosen mode

**Files:**
- Create: `adapters/android-ime/app/src/main/java/com/khmerime/views/KeyboardContext.kt`
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/service/KhmerInputMethodService.kt` (view creation: `onCreateInputView` ~155-200, chip pool factory ~86, `KeyPreviewPopup(this)` ~176, `LinearLayout(this)` ~255, `factory.makeKeyView(this, …)` ~330, `TouchForwardingSpacer(this, …)` ~361; add `onStartInputView`)
- Test: `adapters/android-ime/app/src/androidTest/java/com/khmerime/views/KeyboardContextTest.kt`

**Interfaces:**
- Consumes: `KeyboardAppearance`, `KeyboardAppearancePreference` (Task 1).
- Produces: `fun keyboardContext(base: Context, dark: Boolean): Context` — a `ContextThemeWrapper` over `base` with `applyOverrideConfiguration` setting `uiMode` night bits to `UI_MODE_NIGHT_YES` or `UI_MODE_NIGHT_NO`, everything else copied from `base.resources.configuration`.

- [ ] **Step 1: Write the failing instrumented tests** in `KeyboardContextTest` (use `InstrumentationRegistry.getInstrumentation().targetContext` as `base`):
  - `darkContextReportsNightMode`: `keyboardContext(base, true).resources.configuration.uiMode and UI_MODE_NIGHT_MASK == UI_MODE_NIGHT_YES`; same with `false` → `UI_MODE_NIGHT_NO`.
  - `viewsBuiltFromItDrawInThatMode`: a `SuggestionChipView` built from `keyboardContext(base, true)` and one from `keyboardContext(base, false)` draw their text in `style.textColor(true)` and `style.textColor(false)` respectively (read the colour the same way `SuggestionChipViewTest`/`PreeditStripThemeTest` already do).
- [ ] **Step 2: Run and see them fail**
  Run: `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.khmerime.views.KeyboardContextTest`
  Expected: compile failure, `keyboardContext` unresolved. (This uninstalls the debug APKs afterwards; reinstall for device checks.)
- [ ] **Step 3: Implement `keyboardContext`** in `KeyboardContext.kt`.
- [ ] **Step 4: Run the tests again.** Expected: 2 pass.
- [ ] **Step 5: Wire the service.** Add `private var keyboardDark: Boolean` and `private var keyboardContext: Context` (initially `this`). In `onCreateInputView`, set `keyboardDark = KeyboardAppearancePreference.get(this).isDark(systemDark)` (systemDark from `resources.configuration`), `keyboardContext = keyboardContext(this, keyboardDark)`, inflate with `LayoutInflater.from(keyboardContext)`, use `keyboardDark` for `GlassColorSpec.keyboardBackground`. Replace every view-constructing `this` listed under Files with `keyboardContext`. Override `onStartInputView(info, restarting)`: after `super`, if the resolved mode differs from `keyboardDark`, call `setInputView(onCreateInputView())` and redraw the current state the way `onCreateInputView` already does.
- [ ] **Step 6: Run all Android unit and view tests.**
  Run: `./gradlew :app:testDebugUnitTest` (expected: all pass, 204 + 4) and `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.package=com.khmerime.views` (expected: all pass).

### Task 3: Android Settings row

**Files:**
- Modify: `adapters/android-ime/app/src/main/res/layout/fragment_settings.xml` (new row after the Smart mode row and its divider)
- Modify: `adapters/android-ime/app/src/main/res/values/strings.xml`
- Modify: `adapters/android-ime/app/src/main/java/com/khmerime/dashboard/SettingsFragment.kt`

**Interfaces:**
- Consumes: `KeyboardAppearancePreference` (Task 1).
- Produces: strings `settings_appearance` = `រូបរាង`, `settings_appearance_system` = `តាមទូរស័ព្ទ`, `settings_appearance_light` = `ភ្លឺ`, `settings_appearance_dark` = `ងងឹត`; view ids `settingsAppearanceGroup` (horizontal `RadioGroup`), `settingsAppearanceSystem`, `settingsAppearanceLight`, `settingsAppearanceDark`.

- [ ] **Step 1: Add the row:** title `@string/settings_appearance` styled like the Smart mode title, then the `RadioGroup` with the three buttons in the order above, `brand_ivory` text, followed by a divider like the others.
- [ ] **Step 2: Wire `SettingsFragment`:** check the button matching `KeyboardAppearancePreference.get(ctx)`; on change, `KeyboardAppearancePreference.set(ctx, …)`.
- [ ] **Step 3: Build and check by hand.** Run `./gradlew :app:installDebug`, open the app's Settings on the Pixel: the row shows the three Khmer choices, the saved choice is selected after leaving and reopening Settings.

### Task 4: iOS appearance preference

**Files:**
- Create: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Input/KeyboardAppearancePreference.swift`
- Test: `adapters/ios-keyboard/swift/KhmerIMEKeyboardTests/Input/KeyboardAppearanceTests.swift`
- Modify: `adapters/ios-keyboard/swift/project.yml` (add both files to the test target sources next to `SmartModePreference.swift`; the app target must also compile `KeyboardAppearancePreference.swift`, check how `SmartModePreference.swift` reaches the app target and do the same)

**Interfaces:**
- Produces:
  - `enum KeyboardAppearance: String { case system, light, dark }` with `var interfaceStyle: UIUserInterfaceStyle` (`.unspecified`, `.light`, `.dark`).
  - `struct KeyboardAppearancePreference { init(defaults: UserDefaults = <App Group suite>); var appearance: KeyboardAppearance { get }; func set(_ appearance: KeyboardAppearance) }`

- [ ] **Step 1: Write the failing tests** in `KeyboardAppearanceTests` (fresh `UserDefaults(suiteName:)` per test, removed in `tearDown`, as `SmartModeTests` does):
  - `test_defaultsToFollowingThePhone`: empty defaults → `.system`, `interfaceStyle == .unspecified`.
  - `test_roundTripsEachChoice`: `set(.dark)` → `.dark`; `set(.light)` → `.light`.
  - `test_unknownStoredValueFollowsThePhone`: `defaults.set("sepia", forKey: "keyboard_appearance")` → `.system`.
  - `test_lightAndDarkMapToFixedStyles`: `.light.interfaceStyle == .light`, `.dark.interfaceStyle == .dark`.
- [ ] **Step 2: Run and see them fail**
  Run (from `adapters/ios-keyboard/swift`, after `xcodegen generate`): `xcodebuild test -project KhmerIME.xcodeproj -scheme KhmerIMEKeyboardTests -destination 'platform=iOS Simulator,id=FDED48C6-BFCE-4666-BA4C-F279438340A7' -only-testing:KhmerIMEKeyboardTests/KeyboardAppearanceTests`
  Expected: build failure, `KeyboardAppearancePreference` not found.
- [ ] **Step 3: Implement `KeyboardAppearancePreference.swift`.**
- [ ] **Step 4: Run the tests again.** Expected: 4 pass.

### Task 5: iOS keyboard and Settings use it

**Files:**
- Modify: `adapters/ios-keyboard/swift/KhmerIMEKeyboard/Controller/KeyboardViewController.swift` (add `viewWillAppear`)
- Modify: `adapters/ios-keyboard/swift/KhmerIME/Dashboard/SettingsViewController.swift`
- Modify: `adapters/ios-keyboard/swift/KhmerIME/Localizable.xcstrings`

**Interfaces:**
- Consumes: `KeyboardAppearance`, `KeyboardAppearancePreference` (Task 4).
- Produces: string keys (km) `settings.item.appearance` = `រូបរាង`, `settings.appearance.system` = `តាមទូរស័ព្ទ`, `settings.appearance.light` = `ភ្លឺ`, `settings.appearance.dark` = `ងងឹត`.

- [ ] **Step 1: Keyboard:** in `viewWillAppear(_:)`, after `super`, set `overrideUserInterfaceStyle = KeyboardAppearancePreference().appearance.interfaceStyle`.
- [ ] **Step 2: Settings:** a new first section (no header) with one row titled `settings.item.appearance` whose accessory is a `UISegmentedControl` with the three choices in order, selected from the preference, saving on `.valueChanged`. Extend `Item` with a kind (switch / segmented / detail) rather than a second Bool.
- [ ] **Step 3: Run the full iOS suite.** Expected: all pass except the two known failures (`test_sendChar_multipleChars_rendersArriveInKeystrokeOrder`, `test_forwardInput_invalidatesInFlightBackspaceRender`).
- [ ] **Step 4: Device check.** Release build on the iPhone (`xcodebuild build … -configuration Release`, `devicectl device install app`). With the phone in light mode choose ងងឹត, open a text field: the keyboard is dark. Choose ភ្លឺ with the phone in dark mode: light. Choose តាមទូរស័ព្ទ: follows the phone. Repeat on the Pixel with the Android build. Screenshot each.
