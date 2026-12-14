# Keyboard chrome: idle tools, marks on A–M

Date: 2026-12-14. Branch: `kb/chrome`. Platforms: the Android and iOS keyboards.

## Intent

The two rows above the keys stay at a fixed height. When nothing is being typed, row 1 does useful work: it holds a small set of tools. The 16 Khmer marks that used to fill row 2 when idle move onto the letter keys A–M as long-press hints, the same way the digits ១–០ sit on Q–P. When idle, row 2 shows next words.

**Why:** an idle row should earn its space, and the keyboard height must never change, because a bottom-anchored keyboard that changes height makes the app's text box jump.

## Goals

- **Row 1 when idle** shows one centered pill holding three icons, separated by thin dividers: ◐ appearance, ⚙ settings, ✎ saved words. The owner chose this style (option C, `2026-12-14-keyboard-chrome-pill.png`).
- **Row 1 while composing** keeps today's view: the phrase, with ✎ on the right to open spelling mode.
- **Row 2 when idle** shows ways to start (blank field) or next words (after a word), as the next-word row does today.
- **Row 2 while composing** keeps today's view: the choices.
- **The marks row is removed.** Each of the 16 marks becomes an orange hint on a letter key, typed by long-press:

  | Key | A | S | D | F | G | H | J | K | L |
  |---|---|---|---|---|---|---|---|---|---|
  | Mark | ។ | ៕ | ៖ | ៈ | ៗ | ៘ | ៚ | ៛ | ៊ |

  | Key | Z | X | C | V | B | N | M |
  |---|---|---|---|---|---|---|---|
  | Mark | ◌័ | ◌៌ | ◌៍ | ◌៏ | ◌៎ | ◌៑ | ៙ |

- **Hints fit inside their key.** Each hint sits in the key's top-right corner. A hint wider or taller than that corner is drawn smaller until it fits; hints that already fit keep the standard hint size. No hint crosses the key's edge. Combining marks show exactly one dotted circle.
- **The keyboard height is identical** whether idle or composing, and identical to today's height.

## Non-goals

- ☺ emoji panel: its own branch, `kb/emoji`.
- 📋 clipboard: its own branch, `kb/clip`.
- Desktop keyboards and the web editor.

## Anti-goals

- Any change in keyboard height between states.
- A hint that overflows its key, or a combining mark drawn with two dotted circles.
- A slow tap on a letter key that types the mark instead of the letter.

## Approaches considered

1. **Fixed two rows, idle tools in row 1 (chosen).** The height stays put, and both rows keep a job in every state.
2. **Drop row 2 entirely.** Rejected: while composing, both the phrase row and the choices row are in use.
3. **Auto-hide row 1 when idle.** Rejected: the keyboard shrinks and grows at every word, so the app's text box jumps.

## Behavior

### Tools (row 1, idle)

Row 1 is "idle" whenever no composition is active: a blank field, after Space or a committed word, and after a caret move.

- **◐ appearance.**
  - Each tap cycles the existing appearance setting: follow phone → light → dark → follow phone. Android uses `KeyboardAppearancePreference`, iOS `KeyboardAppearancePreference`.
  - The new look applies at once, with no reopen needed.
  - The icon shows the current choice: ◐ follow phone, a sun for light, a moon for dark.
- **⚙ settings:** opens the KhmerIME app's Settings, on both platforms. Settings stay in the app; the keyboard holds no settings screens (owner's decision).
- **✎ saved words:** opens the app's Saved words screen, on both platforms. Words are still added through ✎ while composing, as today.
- **How the iPhone opens the app:**
  - iOS gives a keyboard no official way to open its app, so the keyboard opens a `khmerime://` link through the responder chain, the workaround many keyboards use. The owner accepted the App Review risk.
  - The app registers the `khmerime` URL scheme. `khmerime://settings` shows the Settings tab, and `khmerime://saved-words` shows Saved words.

### Marks on A–M

- A long-press uses the same timing and the same key popup as the digits on Q–P (350 ms).
- A long-press mid-word commits the word first, then inserts the mark, the same as the digits.
- A combining mark inserts the mark alone; the dotted circle is display only.
- Screen readers announce each mark's existing accessibility label (from today's marks row) as the key's long-press action.

### Row 2 when idle

Row 2 shows the next-word row that row 1 shows today: ways to start, or next words after a word. When the session has no next words for the text before the caret (a cleared context, an unknown previous word, English text, or text ending in digits), row 2 shows the starter words, the same row as a sentence start. With next-word prediction off, or before the session has built its first row, row 2 is empty at its usual height, and it fills when the row arrives. Its look and behavior carry over unchanged: scrolling, chips sized to their word, up to 8 words, and long-press Forget on ★.

### Other states (builder check; my calls)

- **Which modes show the tools:** the tool row shows only in Khmer mode when idle. Spelling mode, Segment Edit, Suggest Character and English mode keep today's rows.
- **Suggest Character with no candidates:** this state used to show the marks row. Its row now stays empty at the same height, and the marks stay reachable on A–M.
- **When hints show:** A–M hints follow the Q–P digit rule. They show only on the unshifted Khmer letter layer: no hints with Shift, and none in English mode.
- **◐ on Android:**
  - Applies the new look by rebuilding the input view at the same height. This only happens when idle, so no composition is lost, and the next-word row is sent again.
  - Settings and the keyboard read the same preference each time, so they stay in sync.
- **⚙ and ✎ on Android:** start a cleared task rooted at `DashboardActivity` (Settings shows first), and `SavedWordsActivity` on its parent stack so Back reaches the Dashboard; repeated taps never stack a second copy.
- **⚙ and ✎ on iOS:** open `khmerime://settings` and `khmerime://saved-words`. The app's scene delegate routes each link to its screen, both on a cold launch and when the app is already running.
- **Accessibility labels:**
  - The tool buttons use the existing strings រូបរាង, ការកំណត់ and ពាក្យរក្សាទុក.
  - The 11 marks without a label get their Unicode character names in English, matching the 5 existing labels.
  - On both platforms, the key offers a screen-reader action to type its mark.
- **Combining-mark hints:**
  - Android draws ◌ plus the mark.
  - iOS draws the bare mark, since its font adds the circle.
  - Each platform's fit test uses the font it really draws with, at the narrowest key widths: a 360 dp-wide Android phone and a 375 pt-wide iPhone (SE).
- **Tool button feedback:** the same press tint and haptic as the next-word chips, and the same glass styling.

## Constraints

- The Khmer labels above are the strings the app already ships. Any new Khmer label needs the owner's confirmation before it ships.
- Both platforms behave the same.
- AI builds install on devices only with the owner's OK.

## Left to the builder

- Icon drawing and pill size. Reference: the approved mockup, a ~480 × 100 px pill (radius = half its height) on a 1080 px-wide screen, with ~46 px vector icons about 160 px apart, the key fill and border, and the same press tint per icon segment.
- The hint corner box and the smallest size a hint may shrink to. Reference: in the approved mockup, the box is half the key width and a third of the key height, inset about 3 dp.

## Testing

- **Hint fit:** for every mark, on both platforms, the drawn bounds lie inside the key at the smallest supported key width. A pure geometry test with measured glyph sizes.
- **Long-press:** each A–M key types its mark; a short tap types the letter; mid-word commits first.
- **Tool row:** shows when idle and hides while composing, with the height unchanged.
- **◐ cycle:** the order, persistence, and the icon for each state.
- **Device check on both phones:** the look in light and dark, hint fit, and ⚙ and ✎ opening the right app screen on each platform, from a cold start and with the app already running.
