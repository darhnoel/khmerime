# ADR-0023: Idle tools in row 1 and key marks on the letter keys

**Status:** Accepted (2026-12-14). Supersedes the idle chrome of [ADR-0021](0021-mobile-literal-keycaps-and-quick-access-chrome.md).

## Context

ADR-0021 filled the idle mobile chrome with a Quick Access Tray: Khmer digits above scrollable mark chips. The mark chips took a whole row to offer 16 characters, and the idle row 1 held nothing else of use. The keyboard height must stay fixed between idle and composing, because a bottom-anchored keyboard that changes height makes the app's text box jump.

## Decision

- The 16 Khmer marks move onto the letter keys A–M as long-press hints, the way the digits ១–០ sit on Q–P: A–L carry ។ ៕ ៖ ៈ ៗ ៘ ៚ ៛ ៊, Z–N carry ័ ៌ ៍ ៏ ៎ ៑, and M carries ៙. A long-press at 350 ms inserts the bare mark. A tap still types the letter, and another key going down during a hold makes the held key type its letter first.
- Idle row 1 holds one pill with three tools: ◐ cycles the look (follow phone, light, dark) and applies it at once, ⚙ opens the KhmerIME app on Settings, ✎ opens the app on Saved words.
- Idle row 2 holds the next words, or the starter words when the session has none. Long-press Forget on a learned word works in row 2.
- Settings never happen inside the keyboard. ⚙ and ✎ open the app: Android starts a cleared task rooted at the Dashboard (Saved words over its parent, the Dashboard), and iOS opens `khmerime://settings` and `khmerime://saved-words`, which the app routes to the Dashboard tab or Saved words over the Dashboard. Repeated taps never stack a second copy of a screen.
- Rows are unchanged during a Composition, in spelling mode, Segment Edit, CharPick Mode, and English Mode. CharPick Mode with no candidates shows an empty row of the same height.
- Hints show only on the unshifted Khmer letter layer, fit inside their key by their ink, and a combining mark shows exactly one dotted circle: Android draws ◌ plus the mark, and iOS draws the bare mark because its shaper supplies the circle.

## Consequences

- Row count and keyboard height stay as ADR-0021 fixed them.
- The marks cost a long-press instead of a tap, and every letter key from A to M carries a hold timer, so the slow-tap rule applies to all 26 letter keys.
- The Quick Access Tray is retired; the idle chrome is the tool pill over the next-word row. The literal-keycap contract of ADR-0021 stands: digit, punctuation, and symbol keys commit exactly their label.
- On iOS the keyboard reaches its app through the responder chain, a workaround whose App Review risk the owner accepted.
