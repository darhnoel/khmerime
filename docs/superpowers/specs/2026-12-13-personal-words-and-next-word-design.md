# Personal words and next-word suggestions (iOS and Android keyboards)

Mockups referenced below live in
[`2026-12-13-personal-words-and-next-word/`](2026-12-13-personal-words-and-next-word/).
They show the Android keyboard; iOS follows the same layout. Labels in the mockups are
English placeholders: every label ships in Khmer (see Open questions).

## Intent

Two features the phone keyboards still lack, built as one design because they share
the suggestion row and the personal data on the device.

1. **Personal words.** Names and slang the keyboard can't spell. Today, typing `meyli`
   for the name ម៉ីលិ gives ម៉ែលី or ម៉ៃលី, and no roman spelling produces ម៉ីលិ at all
   (same for `sorali` → សុរាលិ). The person needs a way to spell the word once, letter by
   letter, and get it back from the same roman every time after.
2. **Next-word suggestions.** After a word is committed, offer likely next words in the
   first row, so a sentence can be built by tapping.

Success: someone can save their friend's name in a few taps without leaving the text
field, and a common phrase like ខ្ញុំចង់ទៅ can be finished from the row.

## Goals

- Spell any Khmer word directly while typing, starting from the keyboard's guess.
- Saved words come back first (★) for their roman, on both platforms.
- A minimal saved-words list in each companion app: view, add, edit, delete, search,
  export.
- Next-word predictions in the first row after a committed word, and "ways to start"
  in an empty field.
- Everything personal stays on the phone.
- Learned suggestions can be forgotten one at a time.

## Non-goals

- Importing word lists (Export only, for now).
- Syncing personal words between devices or with the web app.
- Changing the desktop or web IMEs.
- Words containing spaces (a saved word is one word).
- Saved words appearing by themselves inside longer phrase guesses (follow-up).

## Anti-goals (failure even if it works)

- A spelling screen that needs the person to know romanisation rules or Unicode order.
- Predictions that steal Space or Enter: a person typing fast never gets a word they
  didn't tap.
- Generic filler (បាន ជា មាន …) shown as if it were a prediction.
- Anything learned from password fields, or anything leaving the device.
- Visible spaces between Khmer words.

## Constraints

- Keyboards draw only inside their own area: every popup and card sits inside the
  keyboard (Android `PopupWindow` outside the IME window is out).
- Khmer has no word spaces: inserted predictions join with no space.
- Terms from `CONTEXT.md`: **Lexicon Pack** (the saved words are the personal pack),
  **Learned History**, **Config Store**, **Ignore List**. Avoid "user dictionary" in
  code and docs.
- Storage format: the existing `khmerime_config` pack TSV (`roman\tKhmer`, via
  `parse_pack_entries` / `serialize_pack_entries`, keys via `normalize_pack_key`).
- iOS keyboard and app share data through the App Group `group.com.khmerime`
  (`RequestsOpenAccess` is already true). Android keyboard and app are one package and
  share app storage.
- Exact key widths get tuned on a device build; the mockups fix the arrangement, not
  the pixels.

## Approaches considered

### Personal words

1. **Fix one piece of the guess** (tap a segment, choose another candidate for it).
   Rejected: only works when the right piece exists among candidates; ម៉ីលិ has no roman
   that yields លិ.
2. **Spell it on the standard Khmer layout.** Rejected: most people typing roman don't
   know the Khmer keyboard layout.
3. **Spell it on an alphabet-order keyboard, starting from the guess (chosen).** Khmer
   speakers learned the alphabet chart in school, so the order is familiar; starting
   from the guess means most fixes are one or two letters.

### Next-word row

1. **A separate prediction bar above the keys.** Rejected: competes with the digits row
   and makes the keyboard taller.
2. **Share the digits row, switching by state.** Rejected: the row flickers between
   digits and words, and digits disappear when they're wanted.
3. **First row becomes the suggestion row; digits move to long-press on Q–P (chosen).**
   One stable row whose content follows the typing state; digits stay one long-press
   away and in the 123 layer.

### Removing learned data

1. **Only "clear all history" in settings.** Rejected as the main tool: one bad
   suggestion shouldn't cost everything learned.
2. **Long-press a suggestion → Forget (chosen),** with clear-all kept in settings as a
   last resort.

## Part 1 — Personal words (build first)

### Entry: ✎ in the preedit strip

While composing, the preedit strip (roman on top, segmented Khmer preview below) gets a
✎ button at its right end. Tapping it opens spell mode with the current guess loaded.
See `01-guess-wrong.png` for the starting state.

**Which word ✎ spells (decided by the owner):** when the composition is one word, ✎
spells the whole guess and its whole roman becomes the saved key. When the composition
is a phrase, the person taps a segment first (existing Segment Edit Mode); ✎ then spells
that segment and the segment's roman becomes the key.

**Where ★ appears in this release:** when the whole composition, or a tapped segment,
matches a saved roman key. A saved word showing up by itself inside a longer phrase guess
(e.g. `knhomchongmeyli`) needs the engine's word splitter to use the personal pack; that
is a follow-up after Part 1.

### Spell mode (`02-spelling-keyboard.png`)

**Strip:** ✕ (cancel) on the left; the roman on top; the Khmer spelling with a cursor
below, prefilled with the guess; **Save** on the right. Move the cursor by tapping or
dragging along the word in the strip (no arrow keys).

**Keys:** an alphabet-order keyboard with three tabs, labelled by their first letters:
**ក ខ គ** | **ា ិ ់** | **ឥ ១ ។**. No space key.

- **Consonant tab** (10 across, school-chart pairs):
  - ក ខ គ ឃ ង | ច ឆ ជ ឈ ញ
  - ដ ឋ ឌ ឍ ណ | ត ថ ទ ធ ន
  - ប ផ ព ភ ម | យ រ ល វ ស
  - last row, symmetric: ហ ឡ អ (normal keys, columns 1–3), **្** wide in the centre
    (tracks 4–8), ⌫ three keys wide on the right.
- **Subscript:** ្ is a one-shot toggle. While on, consonant keys show their subscript
  shapes; letters with no subscript form (ឡ) are dimmed. The next consonant inserts
  ្ + consonant and the toggle turns off.
- **Auto tab switch:** after a consonant is typed, the vowel tab opens.
- **Vowel tab** (8 across):
  - ា ិ ី ឹ ឺ ុ ូ ួ
  - ើ ឿ ៀ េ ែ ៃ ោ ៅ
  - ុំ ំ ាំ ះ ុះ េះ ោះ ៈ
  - last row: ្ ់ ៉ ៊ ៍ ័ ៌ ⌫ (eight single keys). ្ is here too, so a cluster like ស្រី
    is typed without going back to the consonant tab (decided by the owner).
- **Third tab** (10 across):
  - ០ ១ ២ ៣ ៤ ៥ ៦ ៧ ៨ ៩
  - ឥ ឦ ឧ ឩ ឪ ឫ ឬ ឭ ឮ ឯ
  - ឰ ឱ ឲ ឳ ៏ ៎ ៗ ៛ « »
  - last row: ។ ៕ ៖ ? ! . - ' then ⌫.

**Fixing a letter inside a syllable:** tap a syllable in the strip. It gets a blue box,
and its parts (e.g. ម ៉ ែ) replace the tab labels. Pick a part; the next key pressed
replaces it, and the keys shown follow the part's type (consonant, vowel, sign).

**Save:** stores `roman → Khmer` in the personal pack, commits the Khmer word into the
text field, and returns to normal typing. ✕ returns to the guess with nothing saved.

**Next time:** the same roman gives the saved word first in the candidate row, marked
★. In Smart mode the ★ word stays first after the model refines the candidates, so the
personal pack is applied on the refine path too (iOS `scheduleModelRefine` /
`merge_phrase_outputs_first`), not only on the plain candidate path.

### Saved-words list in the app (`03-saved-list.png`, `04-saved-list-large.png`)

Reached from the settings row ពាក្យរក្សាទុក, which shows the count.

- One line per word: Khmer on the left, roman muted on the right. Newest first. No
  dividers, arrows or floating buttons.
- **+** in the header adds a blank row at the top.
- Tap a row to edit it in place, with Delete and Done. The Khmer field uses the same
  spelling keyboard.
- Swipe left, or Delete in the edit card, to delete. Every delete first asks in a confirm
  box: title «លុបពាក្យនេះ?», the word as the message (Khmer and roman, `មីលី · meyli`), and
  the buttons «លុប» (red, deletes) and «បោះបង់» (keeps the word; dismissing the box does
  the same). The confirm box is the one safety step.
- Empty state, one line: "While typing, tap ✎ to save a word the keyboard spells
  wrong."
- From about 30 words: an always-visible search field with the count ("512", "4 of
  512"), matching roman or Khmer and highlighting the match; a thin scroll thumb.
- **⋯ menu: Export only** — one file of roman–Khmer pairs in the pack TSV format, through
  the platform share sheet.
- Two spellings for the same roman are allowed as separate entries; both appear ★ for
  that roman, newest first.
- **Storage order (builder's call, settled in review):** the saved-words file is the
  pack TSV with lines kept in the order they were saved; newest = last line. Add an
  order-preserving read/write next to `parse_pack_entries` / `serialize_pack_entries`
  (which use a HashMap and sort). No timestamps. Export writes the same lines.

### Keeping the list safe

- **App updates keep everything.** Saved words and learned data live in persistent app
  storage (Android app files / SharedPreferences, iOS App Group container), never in a
  cache folder the system can purge. Every later version reads the files earlier
  versions wrote; a format change ships with a migration and a test that loads an old
  file.
- **Uninstalling deletes the list.** The phone's own backup brings it back: Android
  Auto Backup (already on, `allowBackup="true"`) and iCloud device backup include the
  saved-words file. Export is the manual copy.
- Builder's call, settled here: learned history stays out of phone backups (it rebuilds
  itself and is the more private of the two); saved words go in.

## Part 2 — Next-word suggestions (build second)

### The first row (`05-next-word.png`, `06-ways-to-start.png`)

The digits row becomes the suggestion row. Digits ១–០ move to long-press on Q–P, with
small corner hints on those keys; the 123 layer keeps them too.

| State | Row shows |
|---|---|
| Composing | transliteration candidates (as today) |
| After a committed word | next-word predictions for that word |
| Empty field / sentence start | "ways to start": ខ្ញុំ បាទ ចាស សួស្តី អរគុណ យើង …; the person's own openers rise as they're used |
| No good prediction (unknown previous word) | digits, as a fallback |

- **Ways to start** (builder's call, settled in review): a short hand-picked list shipped
  in core (ខ្ញុំ បាទ ចាស សួស្តី អរគុណ យើង …), ranked by learned counts.
  `PRIORITY_SEEDS` / `starter_suggestions` holds single letters and is unsuitable.
  "Sentence start" = empty field, or the cursor right after ។ ៕ ? ! or a new line.
  `05-next-word.png` panel 3 predates this decision: a blank field shows ways to start,
  and digits appear only after an unknown word.
- Next-word behaves the same with Smart mode on or off.
- Tapping a prediction inserts it with no space and shows predictions for it, so a
  sentence can be chained.
- Placing the cursor after existing text uses `infer_next_word_context_suffix` to find
  the previous word.
- Pointer-only: Space and Enter never accept a prediction.
- "No good prediction" means the previous word has no word-pair data and no learned
  pairs; the unigram backfill in `next_word_suggestions` (which produces បាន ជា មាន …)
  is suppressed on phones.

### Learning on the phone

- Persist learned word counts (today's in-memory history) and new learned word-pair
  counts on the device. Nothing is sent anywhere.
- Learning is skipped in password fields and fields that ask for no personalised
  learning (Android `IME_FLAG_NO_PERSONALIZED_LEARNING` and password input types; iOS
  `isSecureTextEntry`).
- Learned pairs rank above the built-in word-pair data for the same previous word.
- Learning is always on (decided by the owner, for simplicity): no on/off switch. Forget
  and clear word history are the controls.

### Forget (`07-forget.png`)

Long-press a suggestion that came from the person — a learned word or pair, or a ★
saved word — to show a small card inside the keyboard, under the chip, with
**⊘ Forget**. Afterwards the row shows "X forgotten · Undo" for a few seconds.

- Learned word/pair: erases that learned count or pair. The word stays in the built-in
  dictionary.
- Saved word: removes it from the saved-words list (Undo restores it).
- Built-in suggestions: long-press does nothing.

### Settings

- ការទស្សន៍ទាយពាក្យបន្ទាប់ (next word) and សម្អាតប្រវត្តិពាក្យ (clear word history)
  replace their "coming soon" labels.
- Clear word history erases all learned counts and pairs after a confirmation. Saved
  words are untouched.

### Data clean-up before shipping

The built-in word-pair data has glitches (after មាន it suggests វី). Builder's call,
settled in review: filter the compiled `NextWordStats` by rule — keep only predictions
that are whole words in the base lexicon — and fix the known glitches; a full corpus
rebuild is out of scope. Spot-check the top predictions for the 50 most common previous
words with the owner before Part 2 ships.

## What exists today (for the builder)

- **Core** (`crates/core/src/roman_lookup/transliterator.rs`):
  `suggest_with_lexicon_packs`, `lexicon_pack_exact_matches`, `merge_lexicon_packs`
  (packs ranked above the base lexicon), `next_word_suggestions(previous_token,
  sentence_start, history)`, `infer_next_word_context_suffix`, `starter_suggestions`
  (from `PRIORITY_SEEDS`), `learn` (unigram counts). Word-pair data lives in
  `legacy_data.rs` (`NextWordStats`). There is no learned word-pair store yet.
- **Config** (`khmerime_config`): `LexiconPack`, `parse_pack_entries`,
  `serialize_pack_entries`, `normalize_pack_key`. Only the web app uses packs today
  (`apps/dioxus-app` `candidate_pipeline.rs`, `saved_words.rs`).
- **Session** (`crates/session`): learns unigrams in memory only
  (`commit_rules.rs` → `Transliterator::learn`). It exposes neither packs nor next-word
  suggestions.
- **Bridges:** Android JNI in `adapters/android-ime/src/lib.rs`
  (`Java_com_khmerime_input_KhmerImeSession_*`); iOS UniFFI in
  `adapters/ios-keyboard/src` (generated Swift in
  `swift/KhmerIMEKeyboard/Generated/`).
- **UI:** Android views in `adapters/android-ime/app/src/main/java/com/khmerime/views/`
  (PreeditStripView, QuickAccessRowView, SuggestionChipView, KeyPreviewPopup …);
  settings in `fragment_settings.xml` / `SettingsFragment`. iOS in
  `swift/KhmerIMEKeyboard/{Input,Layout,Views}`; settings in `SettingsViewController`.
  Both settings screens already have the three "coming soon" rows.
- **Not yet handled anywhere:** password / no-learning fields.

## Work the design implies

1. Session API: load/save the personal pack, rank pack matches first (★), add/remove a
   pack entry.
2. Session API: next-word suggestions for the current context, ways-to-start, learned
   pairs, forget one word/pair, clear all learned data, persistence of learned data.
3. Bridge both APIs through JNI and UniFFI.
4. Storage files in the shared area of each platform.
5. Spell-mode keyboard and ✎ entry on both platforms.
6. Saved-words list in both apps.
7. First-row redesign, digits on long-press, Forget card.
8. Word-pair data clean-up.

Build Part 1 (items 1, 3, 4, 5, 6) first, then Part 2. Each part gets its own plan.

## Left to the builder

- Exact key sizes and spacing (tune on device).
- File names and locations inside the shared storage; how keyboard and app notice each
  other's changes.
- The data structure for learned word pairs and how counts are capped or decayed.
- How many predictions fit in the row per screen width.
- Long-press timing and the Undo timeout (a few seconds).
- The Export file name.

## Open questions (for the owner)

1. Name of the saved-words feature in Khmer. Decided: ពាក្យរក្សាទុក on the phone apps,
   which keeps it distinct from the desktop Ignore List's ពាក្យផ្ទាល់ខ្លួន. The save-failed
   message is មិនអាចរក្សាទុកបាន.
2. Khmer wording for every new label: Save, ✕ hint, Forget, "X forgotten · Undo",
   the delete confirm box (decided: «លុបពាក្យនេះ?», «លុប», «បោះបង់»), the empty-state
   line, search placeholder, Export, confirmation text for clearing history.
