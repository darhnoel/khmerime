//! Roman Cursor: the insertion point inside a mobile Composition's roman.
//!
//! Sliding along the space bar moves it; printable keys insert at it and
//! Backspace deletes the letter before it. `None` means "at the end".

use crate::adapter_contract::SessionResult;
use crate::ime_session::ImeSession;

impl ImeSession {
    /// Move the Roman Cursor by `delta` chars, clamped to `0..=len`. Reaching the end stores
    /// `None`. Not consumed (and nothing changes) when no roman is composed or Segment Edit Mode
    /// is active.
    pub fn move_roman_cursor(&mut self, delta: i32) -> SessionResult {
        if self.composition_raw.is_empty() || self.segment_edit_state.is_some() {
            return SessionResult::default();
        }
        let len = self.composition_raw.chars().count();
        let target = (self.effective_roman_cursor() as i64 + i64::from(delta)).clamp(0, len as i64) as usize;
        self.roman_cursor = (target < len).then_some(target);
        SessionResult {
            consumed: true,
            ..SessionResult::default()
        }
    }

    /// The Roman Cursor as `Some(k)` when it sits before the end of the roman, `None` when it is
    /// at the end.
    pub fn roman_cursor(&self) -> Option<usize> {
        self.roman_cursor
            .filter(|&cursor| cursor < self.composition_raw.chars().count())
    }

    /// Cursor position in chars, with "at the end" resolved to the roman's length.
    fn effective_roman_cursor(&self) -> usize {
        self.roman_cursor()
            .unwrap_or_else(|| self.composition_raw.chars().count())
    }

    /// Insert `ch` at the Roman Cursor and move the cursor past it.
    pub(crate) fn insert_at_roman_cursor(&mut self, ch: char) {
        let at = self.effective_roman_cursor();
        let byte = char_to_byte_index(&self.composition_raw, at);
        self.composition_raw.insert(byte, ch);
        self.roman_cursor = Some(at + 1);
        self.normalize_roman_cursor();
    }

    /// Delete the char before the Roman Cursor. Returns false (changing nothing) when the cursor
    /// is at the start.
    pub(crate) fn delete_before_roman_cursor(&mut self) -> bool {
        let at = self.effective_roman_cursor();
        if at == 0 {
            return false;
        }
        let byte = char_to_byte_index(&self.composition_raw, at - 1);
        self.composition_raw.remove(byte);
        self.roman_cursor = Some(at - 1);
        self.normalize_roman_cursor();
        true
    }

    /// Store `None` when the cursor has reached the end of the roman.
    fn normalize_roman_cursor(&mut self) {
        self.roman_cursor = self.roman_cursor();
    }
}

fn char_to_byte_index(text: &str, char_index: usize) -> usize {
    text.char_indices()
        .nth(char_index)
        .map(|(byte, _)| byte)
        .unwrap_or(text.len())
}

#[cfg(test)]
mod tests {
    use crate::test_support::{session, type_ascii};

    #[test]
    fn mid_roman_edit_inserts_and_deletes_at_the_cursor() {
        let mut s = session();
        type_ascii(&mut s, "knhomtouphsar");
        for _ in 0..5 {
            assert!(s.move_roman_cursor(-1).consumed);
        }
        assert_eq!(s.roman_cursor(), Some(8));
        s.process_key_event(0xFF08, 0, 0); // Backspace
        assert_eq!(s.composition_raw, "knhomtophsar");
        assert_eq!(s.roman_cursor(), Some(7));
        type_ascii(&mut s, "v");
        assert_eq!(s.composition_raw, "knhomtovphsar");
        assert_eq!(s.snapshot().roman_cursor, Some(8));
    }

    #[test]
    fn mid_roman_edit_decodes_like_fresh_typing() {
        let mut edited = session();
        type_ascii(&mut edited, "knhomtouphsar");
        for _ in 0..5 {
            edited.move_roman_cursor(-1);
        }
        edited.process_key_event(0xFF08, 0, 0);
        type_ascii(&mut edited, "v");
        let mut fresh = session();
        type_ascii(&mut fresh, "knhomtovphsar");
        assert_eq!(edited.snapshot().phrase_candidates, fresh.snapshot().phrase_candidates);
        assert_eq!(
            edited.process_key_event(0xFF0D, 0, 0).commit_text,
            fresh.process_key_event(0xFF0D, 0, 0).commit_text
        );
    }

    #[test]
    fn cursor_clamps_at_both_ends() {
        let mut s = session();
        type_ascii(&mut s, "abc");
        s.move_roman_cursor(-10);
        assert_eq!(s.roman_cursor(), Some(0));
        s.move_roman_cursor(10);
        assert_eq!(s.roman_cursor(), None);
    }

    #[test]
    fn backspace_at_the_start_changes_nothing() {
        let mut s = session();
        type_ascii(&mut s, "abc");
        s.move_roman_cursor(-3);
        assert!(s.process_key_event(0xFF08, 0, 0).consumed);
        assert_eq!(s.composition_raw, "abc");
        assert_eq!(s.roman_cursor(), Some(0));
    }

    #[test]
    fn move_with_nothing_composed_is_not_consumed() {
        let mut s = session();
        assert!(!s.move_roman_cursor(-1).consumed);
    }

    #[test]
    fn move_in_segment_edit_mode_changes_nothing() {
        let mut s = session();
        type_ascii(&mut s, "khnhomtovkhnhom"); // 3 segments (see segment_edit_mode.rs tests)
        s.move_roman_cursor(-2);
        s.process_key_event(0xFF09, 0, 0); // Tab -> Segment Edit Mode
        assert_eq!(s.roman_cursor(), None);
        let before = s.snapshot();
        assert!(!s.move_roman_cursor(-1).consumed);
        assert_eq!(s.snapshot(), before);
    }

    #[test]
    fn commit_clears_the_cursor() {
        let mut s = session();
        type_ascii(&mut s, "abc");
        s.move_roman_cursor(-2);
        s.process_key_event(0xFF0D, 0, 0); // Enter commits
        type_ascii(&mut s, "ka");
        assert_eq!(s.composition_raw, "ka");
        assert_eq!(s.roman_cursor(), None);
    }

    #[test]
    fn phrase_pick_keeps_the_cursor() {
        let mut s = session();
        type_ascii(&mut s, "khnhomtovkhnhom");
        assert!(s.snapshot().phrase_candidates.len() > 1);
        s.move_roman_cursor(-2);
        s.select_phrase(1);
        assert_eq!(s.roman_cursor(), Some(13));
    }

    #[test]
    fn deferred_printable_inserts_at_the_cursor() {
        let mut s = session();
        type_ascii(&mut s, "knhomtophsar");
        for _ in 0..5 {
            s.move_roman_cursor(-1);
        }
        s.process_printable_deferred('v');
        assert_eq!(s.composition_raw, "knhomtovphsar");
        assert_eq!(s.roman_cursor(), Some(8));
    }
}
