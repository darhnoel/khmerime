# Keyboard light/dark setting

## Intent

Let people choose whether the iOS and Android keyboards look light or dark, instead of
always following the phone. Only light and dark: the glass colours stay as they are.

## Goals

- A setting in each app's Settings screen with three choices: follow phone (default),
  light, dark.
- The choice applies to the whole keyboard: keys, strip, suggestions, backdrop, popups.
- People who never touch the setting see no change.

## Non-goals

- New colour schemes or a non-glass style.
- Changing the companion apps' own appearance.

## Constraints

- Stored like the Smart mode preference: Android `SharedPreferences`
  (`khmerime_settings`), iOS App Group `group.com.khmerime`, so the app writes and the
  keyboard reads.
- Labels are Khmer, as agreed: row **រូបរាង**; choices **តាមទូរស័ព្ទ** (follow phone),
  **ភ្លឺ** (light), **ងងឹត** (dark).

## Approaches

1. **Override light/dark for the whole keyboard (chosen).** Android builds the keyboard
   views from a context whose night mode is forced; iOS sets `overrideUserInterfaceStyle`
   on the keyboard's root view. Every existing light/dark check reads it, so the colour
   code is unchanged.
2. **Pass a light/dark flag to each view.** Rejected: about ten places to change, and a
   missed one leaves part of the keyboard in the wrong colour.

## Decided

- Default is follow phone.
- The keyboard reads the setting each time it opens; a change applies on the next tap
  into a text field.

## Left to the builder

- The exact Settings control on each platform (segmented control or a choice list),
  matching each screen's existing style.
- How each keyboard detects that the setting changed between openings.
