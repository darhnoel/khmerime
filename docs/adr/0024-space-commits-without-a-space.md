# ADR-0024: Space commits a Khmer word without adding a space

**Status:** Accepted (2026-12-17). Revises the Space rule that [ADR-0014](0014-phrase-wheel-replaces-default-candidate-row.md) carried over.

## Context

Khmer is written without spaces between words; a space marks a pause between phrases. On iOS and Android, Space during a Composition committed the Khmer and then typed a space after it. That rule was a default of the first iOS keyboard build (June 2026); Android copied it, and ADR-0014 kept it as "unchanged from today's iOS behavior". Users who commit with Space got a space after every word, which is wrong Khmer.

## Decision

- Space during a Composition commits the selected reading and adds nothing after it.
- Space with nothing composing types a real space. A space after a word therefore takes two taps.
- English Mode and CharPick Mode keep their Space: it types a space.
- The keyboard no longer tracks a space of its own: Enter and an accepted prediction leave every space in the field as the person typed it.

## Consequences

- Words committed one after another join with no gap, as Khmer is written.
- A next-word prediction tapped right after a Space commit joins the word before it, as before.
- Backspace right after a Space commit deletes from the committed Khmer, since no space sits after it.
