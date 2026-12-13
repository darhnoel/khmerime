# Space-bar slide cursor

![Slide on space to fix a letter, and to move the text cursor](2026-12-13-space-slide-cursor/01-space-slide.png)

## Intent

People type a whole phrase in one go (`knhomtouphsar`) and spot a typo in the middle only
when the Khmer looks wrong. Today the only fix is ⌫ back to the typo, which throws away
everything typed after it. A finger sliding along the space bar moves a cursor through the
roman letters, so one wrong letter is fixed in place: slide left to after `tou`, ⌫, type
`v`, and `knhomtovphsar` gives ខ្ញុំទៅផ្សារ.

When nothing is being composed, the same slide moves the app's own text cursor, the way
it works on the stock iOS keyboard and Gboard.

Platforms: the iOS and Android keyboards. Desktop adapters keep their current behaviour.

## Goals

- Slide on space while composing: the cursor moves one roman letter per step.
- Letters typed while the cursor sits mid-roman go in at the cursor; ⌫ deletes the
  letter before it.
- The phrase re-decodes after every edit, exactly as it does after a typed letter today.
- Space or Return commits the whole phrase, wherever the cursor sits.
- Slide on space with nothing composed (including **English Mode**): the app's text
  cursor moves one character per step.
- A plain tap on space behaves exactly as it does today.

## Non-goals

- Moving up or down between lines.
- Selecting text by sliding.
- A trackpad mode over the whole keyboard (long-press space on iOS).
- A setting to turn the slide off.

## Anti-goals

- A tap on space that turns into a slide by accident, so the space or the commit is lost.
- The app's text and the keyboard's roman getting out of step, so a commit deletes the
  wrong letters from the app.
- The app's text cursor landing inside a Khmer cluster, splitting a consonant from its
  vowel or subscript.

## Constraints

- **Composition** state and its rules live in the shared Rust session
  (`crates/session`); phones render what it returns.
- Both phones type the roman letters straight into the app's text field as you go
  (`proxy.insertText(ch)`, tracked in `romanBuffer`). A commit deletes
  `romanBuffer.length` characters before the app's caret and inserts the Khmer
  (`KhmerInputHandler.kt`, `KeyboardInputHandler.swift`).
- Android appends letters on the deferred path (`process_printable_deferred`); the decode
  runs once typing pauses.
- Desktop adapters (Linux IBus, macOS IMK, Windows TSF) send Left/Right to move
  **Segmented Session** focus. That meaning stays.
- Writing rules for any user-facing text: Khmer chrome, no visible spaces between Khmer
  words.

## Approaches

1. **Cursor in the shared engine (chosen).** The session gains a roman cursor index.
   Phones turn each slide step into a one-letter move command; typing and ⌫ act at the
   cursor inside the session. Both phones share one tested implementation, and the snapshot
   tells each phone where to draw the caret.
2. **Cursor held by each phone.** Each keyboard keeps its own index and rebuilds the roman
   by resetting the session and replaying letters. The logic is written twice, in Kotlin
   and Swift, and every edit pays a full replay.
3. **Replay keystrokes.** The phone sends ⌫ back to the cursor, the new letter, then the
   saved tail. It needs no engine change, but each fix costs many decodes and flickers.

The owner chose approach 1.

## Design

### The slide gesture (both phones)

- A touch on space starts as a press, as today.
- When the finger moves sideways past a dead zone of about 12 dp/pt before lifting, the
  press becomes a slide. The space tap is cancelled: no space, no commit.
- Each further step of about 10 dp/pt moves the cursor one place. The step size is tuned
  on a device.
- The slide starts at once, with no long-press first.
- Up and down motion is ignored. Tracking continues if the finger leaves the key, until it
  lifts.
- Each step that moves the cursor gives a light haptic tick, using the same haptic switch
  the key presses use. A step against an end gives no tick.
- While sliding, the space label shows ◀ ▶ (frame 2 of the mockup).
- With TalkBack or VoiceOver on, space stays tap-only, because the screen reader owns the
  swipe.
- The slide lives on the space key of the main keyboard layers (letters and 123/#+=). The
  spelling editor's keys keep their current behaviour.

### While composing: the roman cursor

- The cursor moves through the roman letters and stops at either end.
- The **Strip**'s roman line keeps its current text: the plain roman for a flat
  **Composition**, or the segments joined with ` · ` for a **Segmented Session**
  (`romanRowText` on both phones). It draws a caret when the cursor is before the end
  (mockup frames 2 and 3). The caret sits right after the letter it follows, so the
  ` · ` separators are skipped: `knhom · tou|phsar`. At the end, the strip looks as it
  does today.
- A typed letter goes in at the cursor, and the cursor moves past it.
- ⌫ deletes the letter before the cursor. At the start of the roman, ⌫ does nothing.
- Every edit re-decodes the whole roman, like a typed letter today. **Phrase Wheel**,
  Smart refine and ★ saved words follow the new roman as usual.
- Space and Return commit the whole phrase under the **Commit Rules**.
- Keys that join the roman today (letters, and digits typed mid-word) go in at the
  cursor. Keys that commit or leave the composition today (literal keycaps, ✦, EN, the
  Quick Access tray) keep doing so wherever the cursor sits. EN leaves the current roman
  in the app as literal text, as today.
- Picking a **Phrase Wheel** card keeps the cursor where it is. The next edit re-decodes,
  and the wheel returns to its default reading, as after a typed letter today.
- In **Phrase Edit** (Segment Edit Mode) the slide does nothing. Leaving Phrase Edit puts
  the cursor at the end.
- Anything that resets the **Composition** (commit, focus-out, EN) clears the cursor.

### The app's text field while composing

The app's caret follows the **Roman Cursor** (owner, 2026-12-13, after trying the first
build): the roman in the field shows the caret at the same place as the strip's amber `|`,
`knhomtou|phsar`.

- A slide step while composing moves the app's caret one letter, together with the
  Roman Cursor. At either end of the roman the step stops, as the Roman Cursor does.
- A letter typed mid-roman goes in at the app's caret, and ⌫ deletes the letter before
  it, so the field edit is the plain keystroke.
- A commit (Space, Return, a literal keycap, ✦, Quick Access) removes the whole roman
  around the caret: the `cursor` letters before it and the `romanBuffer.length − cursor`
  letters after it, then inserts the Khmer. EN leaves the roman in the app as literal
  text and puts the app's caret at its end.
- The external-change check passes when the text before the app's caret ends with the
  roman before the cursor and the text after it starts with the rest of the roman.
  The keyboard's own caret moves pass this check.
- Rewrites that replace the whole roman (entering Phrase Edit, a decode that changes the
  roman) clear the cursor first, so the app's caret is at the end for them, as today.

### Nothing composed: the app's text cursor

- Each step moves the app's text cursor one character left or right.
- Android: send `KEYCODE_DPAD_LEFT` / `KEYCODE_DPAD_RIGHT` key events, or set the
  selection.
- iOS: `textDocumentProxy.adjustTextPosition(byCharacterOffset:)`.
- One step is one grapheme cluster: a Khmer consonant with its vowel, sign and subscripts
  moves as one. The cursor never lands inside a cluster.
- At the start or end of the text, steps stop.

### Engine changes (`crates/session`)

- `ImeSession` gains a roman cursor: a char index into `composition_raw`, default at the
  end. Index in chars: the roman can hold digits and symbols.
- A move command shifts it by ±1, clamped to `0..=len`. It does nothing in Segment Edit
  Mode or with an empty composition.
- `handle_printable_inner` (eager and deferred paths) and `handle_backspace` act at the
  cursor. With the cursor at the end they behave byte-for-byte as today, so desktop
  adapters and their tests stay unchanged.
- `SessionSnapshot` and the phone render states (`IosRenderState`, the Android
  equivalent) carry the cursor index.
- The iOS bridge (`adapters/ios-keyboard/src/lib.rs`) and the Android bridge gain the
  move call beside `process_left` / `process_right`.

## Left to the builder

- Names: the cursor field, the move call, the snapshot field.
- Mapping the cursor's char index onto the segmented roman line, past the ` · `
  separators, with its own tests on both phones.
- How the phones keep `romanBuffer` and their own copy of the cursor in step with the
  session on the optimistic paths (iOS's immediate roman render, Android's deferred
  decode and hold-⌫ batching). The rule: after every key, the app's text, `romanBuffer`
  and the session's roman agree.
- Whether a slide step with nothing composed is decided on the phone (`romanBuffer`
  empty) or by the session's reply.
- Exact dead zone and step size, tuned on the Pixel and the iPhone.
- How to read cluster lengths around the app's caret on each platform.
- How iOS keeps the app's caret and the Roman Cursor in step while
  `documentContextBeforeInput` / `documentContextAfterInput` lag behind the keyboard's
  own edits and caret moves.

## Prior art

The stock iOS keyboard, Gboard, SwiftKey and the open-source FUTO keyboard all move the
cursor with a slide on space. A patent search found no claim on the slide itself; related
Apple patents cover swipe gestures on keys (US8059101, US8542206) and a multidirectional
swipe key (US9146672). A freedom-to-operate check by a patent attorney is worth doing
before a paid launch.
