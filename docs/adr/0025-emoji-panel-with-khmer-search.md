# ADR-0025: Emoji panel with Khmer search

**Status:** Accepted (2026-12-17). Fills the ☺ key that [ADR-0022](0022-next-keyboard-globe-always-visible.md)'s 2026-12-17 revision placed in the bottom row.

## Context

The ☺ key balances the bottom row and rests while a word is typed, but it opened nothing. A Khmer keyboard can offer what other emoji panels lack: finding an emoji by typing a Khmer word with the same roman typing the keyboard already uses. Unicode publishes Khmer words for every emoji in CLDR under the Unicode License V3, which allows shipping them in the apps with the licence notice. The owner chose search inside the panel over emoji in the normal word row, which stays for Khmer words only.

## Decision

- ☺ turns the key area into an emoji grid. Row 1 keeps its tools, row 2 becomes a search bar, and the panel's bottom row is ABC, eight section buttons (Smileys & People, Animals, Food, Activities, Travel, Objects, Symbols, Flags) and ⌫.
- Tapping the search bar brings back the letter keys. Typing goes into the search field through the normal composition flow. The field shows the Khmer with the typed roman small and grey beside it, and the matching emoji fill row 2. ‹ or ☺ returns to the grid; ABC returns to the keys.
- Emoji always land in the app's text; search text never does. Learning is off while searching.
- Data: `data/emoji/emoji-km.tsv`, built by `scripts/data/emoji/build_emoji_data.py` from Unicode emoji 18.0 and CLDR `km` and `en` annotations at a pinned commit, with hand-picked first results in `data/emoji/pins-km.tsv`. Both apps ship it with `LICENSE-UNICODE.txt`.
- Results search every Khmer spelling the engine offers for the typed word, because its first spelling is often a variant missing from CLDR (*srolanh* gives ស្រលាញ់ first and ស្រឡាញ់ second). Within each spelling, pinned emoji come first, then an exact word, a word that starts with the query, and a word that contains it, each in panel order.
- The typed roman also searches the CLDR English words, so *love* or *haha* work too. English results follow all Khmer results.
- Each phone shows only emoji it can draw: iOS by OS version, Android by asking the font.
- The panel opens on Smileys & People. The keyboard stores nothing about the emoji typed.

## Consequences

- The data file adds about 320 KB to each app and loads on the first ☺ tap, which keeps the iOS extension's memory unchanged until then.
- Updating to a newer Unicode or CLDR release is a rerun of the builder with new pins in the script.
- Skin tones, emoji in the word row, and Khmer accessibility labels are later work.
