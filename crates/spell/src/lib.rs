//! Pure logic of the on-screen spelling keyboard for personal words.
//! Public types stay plain (Strings, usize, Vec, Option, enums) so they cross FFI easily.

mod layout;
mod syllables;

pub use layout::{has_subscript_form, spell_layout, tab_label};

use syllables::{is_consonant, part_ranges, split_parts, syllable_ranges};

const COENG: char = '\u{17D2}';

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpellTab {
    Consonants,
    Vowels,
    Others,
}

/// One keycap.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SpellKey {
    Text(String),
    Coeng,
    Backspace,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpellKeyRow {
    /// Each key with its width in columns.
    pub keys: Vec<(SpellKey, u8)>,
}

/// A syllable of the text; offsets are char indices.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpellSyllable {
    pub start: usize,
    pub end: usize,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpellSnapshot {
    pub text: String,
    pub cursor: usize,
    pub tab: SpellTab,
    pub coeng_armed: bool,
    pub syllables: Vec<SpellSyllable>,
    pub selected_syllable: Option<usize>,
    /// Parts of the selected syllable (empty when no syllable is selected).
    pub parts: Vec<String>,
    pub selected_part: Option<usize>,
    pub can_save: bool,
}

pub struct SpellEditor {
    chars: Vec<char>,
    cursor: usize,
    tab: SpellTab,
    coeng_armed: bool,
    selected_syllable: Option<usize>,
    selected_part: Option<usize>,
}

impl SpellEditor {
    pub fn new(initial: &str) -> Self {
        let chars: Vec<char> = initial.chars().collect();
        Self {
            cursor: chars.len(),
            chars,
            tab: SpellTab::Consonants,
            coeng_armed: false,
            selected_syllable: None,
            selected_part: None,
        }
    }

    pub fn text(&self) -> String {
        self.chars.iter().collect()
    }

    pub fn snapshot(&self) -> SpellSnapshot {
        let ranges = syllable_ranges(&self.chars);
        let syllables: Vec<SpellSyllable> = ranges
            .iter()
            .map(|&(start, end)| SpellSyllable {
                start,
                end,
                text: self.chars[start..end].iter().collect(),
            })
            .collect();
        let parts = self
            .selected_syllable
            .and_then(|i| syllables.get(i))
            .map(|syllable| split_parts(&syllable.text))
            .unwrap_or_default();
        SpellSnapshot {
            text: self.text(),
            cursor: self.cursor,
            tab: self.tab,
            coeng_armed: self.coeng_armed,
            syllables,
            selected_syllable: self.selected_syllable,
            parts,
            selected_part: self.selected_part,
            can_save: self.chars.iter().any(|c| !c.is_whitespace()),
        }
    }

    /// A Text keycap. Replaces the selected part when there is one, else inserts at the cursor.
    pub fn press(&mut self, text: &str) {
        let mut inserted: Vec<char> = text.chars().collect();
        let is_single_consonant = matches!(inserted.as_slice(), [c] if is_consonant(*c));
        if self.coeng_armed && is_single_consonant {
            inserted.insert(0, COENG);
        }
        let (start, end) = self.selected_part_range().unwrap_or((self.cursor, self.cursor));
        let len = inserted.len();
        self.chars.splice(start..end, inserted);
        self.cursor = start + len;
        self.coeng_armed = false;
        self.clear_selection();
        if is_single_consonant {
            self.tab = SpellTab::Vowels;
        }
    }

    pub fn toggle_coeng(&mut self) {
        self.coeng_armed = !self.coeng_armed;
        self.tab = SpellTab::Consonants;
    }

    pub fn backspace(&mut self) {
        if let Some((start, end)) = self.selected_part_range() {
            self.chars.drain(start..end);
            self.cursor = start;
        } else if self.cursor > 0 {
            let mut start = self.cursor - 1;
            let pair = start > 0 && is_consonant(self.chars[start]) && self.chars[start - 1] == COENG;
            if pair {
                start -= 1;
            }
            self.chars.drain(start..self.cursor);
            self.cursor = start;
        }
        self.clear_selection();
    }

    pub fn set_tab(&mut self, tab: SpellTab) {
        self.tab = tab;
    }

    /// Moves the cursor to the syllable boundary nearest `char_index`; a tie goes to the later one.
    pub fn set_cursor(&mut self, char_index: usize) {
        let mut best = 0;
        for end in syllable_ranges(&self.chars).iter().map(|&(_, end)| end) {
            if char_index.abs_diff(end) <= char_index.abs_diff(best) {
                best = end;
            }
        }
        self.cursor = best;
        self.clear_selection();
    }

    pub fn select_syllable(&mut self, index: usize) {
        if index < syllable_ranges(&self.chars).len() {
            self.selected_syllable = Some(index);
            self.selected_part = None;
        }
    }

    pub fn select_part(&mut self, index: usize) {
        let Some(&(start, end)) = self
            .selected_syllable
            .and_then(|i| syllable_ranges(&self.chars).get(i).copied())
            .as_ref()
        else {
            return;
        };
        if index < part_ranges(&self.chars[start..end]).len() {
            self.selected_part = Some(index);
        }
    }

    pub fn clear_selection(&mut self) {
        self.selected_syllable = None;
        self.selected_part = None;
    }

    /// Char range of the selected part within the whole text.
    fn selected_part_range(&self) -> Option<(usize, usize)> {
        let (syl_start, syl_end) = *syllable_ranges(&self.chars).get(self.selected_syllable?)?;
        let (start, end) = *part_ranges(&self.chars[syl_start..syl_end]).get(self.selected_part?)?;
        Some((syl_start + start, syl_start + end))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn texts(row: &SpellKeyRow) -> Vec<(String, u8)> {
        row.keys
            .iter()
            .map(|(key, width)| {
                let label = match key {
                    SpellKey::Text(text) => text.clone(),
                    SpellKey::Coeng => "<coeng>".to_string(),
                    SpellKey::Backspace => "<bs>".to_string(),
                };
                (label, *width)
            })
            .collect()
    }

    fn width(row: &SpellKeyRow) -> u32 {
        row.keys.iter().map(|(_, w)| u32::from(*w)).sum()
    }

    fn syllable_texts(editor: &SpellEditor) -> Vec<String> {
        editor.snapshot().syllables.into_iter().map(|s| s.text).collect()
    }

    #[test]
    fn layout_rows_fill_ten_columns() {
        for row in spell_layout(SpellTab::Consonants) {
            assert_eq!(width(&row), 10);
        }
        for row in spell_layout(SpellTab::Others) {
            assert_eq!(width(&row), 10);
        }
        for row in spell_layout(SpellTab::Vowels) {
            assert_eq!(width(&row), 8);
        }

        let consonants = spell_layout(SpellTab::Consonants);
        assert_eq!(consonants.len(), 4);
        let last = &consonants[3];
        assert_eq!(
            last.keys,
            vec![
                (SpellKey::Text("ហ".into()), 1),
                (SpellKey::Text("ឡ".into()), 1),
                (SpellKey::Text("អ".into()), 1),
                (SpellKey::Coeng, 4),
                (SpellKey::Backspace, 3),
            ]
        );
    }

    #[test]
    fn layout_vowels_and_others_match_spec() {
        let vowels = spell_layout(SpellTab::Vowels);
        assert_eq!(vowels.len(), 4);
        let row3: Vec<String> = texts(&vowels[2]).into_iter().map(|(t, _)| t).collect();
        assert_eq!(row3, ["ុំ", "ំ", "ាំ", "ះ", "ុះ", "េះ", "ោះ", "ៈ"]);
        let row4: Vec<String> = texts(&vowels[3]).into_iter().map(|(t, _)| t).collect();
        assert_eq!(row4, ["<coeng>", "់", "៉", "៊", "៍", "័", "៌", "<bs>"]);

        let others = spell_layout(SpellTab::Others);
        assert_eq!(others.len(), 4);
        let last = texts(&others[3]);
        assert_eq!(last.last().cloned(), Some(("<bs>".to_string(), 2)));
        assert_eq!(last.len(), 9);
    }

    #[test]
    fn tab_labels() {
        assert_eq!(tab_label(SpellTab::Consonants), "ក ខ គ");
        assert_eq!(tab_label(SpellTab::Vowels), "ា ិ ់");
        assert_eq!(tab_label(SpellTab::Others), "ឥ ១ ។");
    }

    #[test]
    fn meyli_fixed_from_guess() {
        let mut editor = SpellEditor::new("ម៉ែលី");
        editor.select_syllable(0);
        assert_eq!(editor.snapshot().parts, vec!["ម", "៉", "ែ"]);
        editor.select_part(2);
        editor.press("ី");
        editor.select_syllable(1);
        editor.select_part(1);
        editor.press("ិ");
        assert_eq!(editor.text(), "ម៉ីលិ");
    }

    #[test]
    fn cluster_typed_without_leaving_vowel_tab() {
        let mut editor = SpellEditor::new("");
        editor.press("ស");
        assert_eq!(editor.snapshot().tab, SpellTab::Vowels);
        editor.toggle_coeng();
        let snap = editor.snapshot();
        assert_eq!(snap.tab, SpellTab::Consonants);
        assert!(snap.coeng_armed);
        editor.press("រ");
        let snap = editor.snapshot();
        assert_eq!(snap.text, "ស្រ");
        assert!(!snap.coeng_armed);
        assert_eq!(snap.tab, SpellTab::Vowels);
        editor.press("ី");
        assert_eq!(editor.text(), "ស្រី");
    }

    #[test]
    fn syllables_split_on_bases() {
        let editor = SpellEditor::new("ខ្ញុំស្រលាញ់");
        assert_eq!(syllable_texts(&editor), ["ខ្ញុំ", "ស្រ", "លា", "ញ់"]);
        let snap = editor.snapshot();
        assert_eq!((snap.syllables[0].start, snap.syllables[0].end), (0, 5));
        assert_eq!((snap.syllables[1].start, snap.syllables[1].end), (5, 8));
    }

    #[test]
    fn parts_split_coeng_pairs() {
        assert_eq!(split_parts("ស្រី"), ["ស", "្រ", "ី"]);
        assert_eq!(split_parts("ម៉ែ"), ["ម", "៉", "ែ"]);
    }

    #[test]
    fn cursor_snaps_to_syllable_boundary() {
        let mut editor = SpellEditor::new("ស្រី");
        editor.set_cursor(2);
        assert_eq!(editor.snapshot().cursor, 4);
        editor.set_cursor(1);
        assert_eq!(editor.snapshot().cursor, 0);
        editor.set_cursor(99);
        assert_eq!(editor.snapshot().cursor, 4);
    }

    #[test]
    fn cursor_snaps_between_syllables() {
        let mut editor = SpellEditor::new("ខ្ញុំស្រ");
        editor.set_cursor(4);
        assert_eq!(editor.snapshot().cursor, 5);
        editor.set_cursor(6);
        assert_eq!(editor.snapshot().cursor, 5);
        editor.set_cursor(7);
        assert_eq!(editor.snapshot().cursor, 8);
    }

    #[test]
    fn backspace_removes_coeng_pair() {
        let mut editor = SpellEditor::new("ស្រ");
        editor.backspace();
        assert_eq!(editor.text(), "ស");
    }

    #[test]
    fn backspace_removes_single_char_and_stops_at_start() {
        let mut editor = SpellEditor::new("ស្រី");
        editor.backspace();
        assert_eq!(editor.text(), "ស្រ");
        let mut empty = SpellEditor::new("");
        empty.backspace();
        assert_eq!(empty.text(), "");
    }

    #[test]
    fn backspace_deletes_selected_part() {
        let mut editor = SpellEditor::new("ស្រី");
        editor.select_syllable(0);
        editor.select_part(1);
        editor.backspace();
        assert_eq!(editor.text(), "សី");
        assert_eq!(editor.snapshot().selected_part, None);
    }

    #[test]
    fn press_inserts_at_cursor() {
        let mut editor = SpellEditor::new("កា");
        editor.set_cursor(0);
        editor.press("ខ");
        assert_eq!(editor.text(), "ខកា");
        assert_eq!(editor.snapshot().cursor, 1);
    }

    #[test]
    fn armed_consonant_replaces_selected_part_with_subscript() {
        let mut editor = SpellEditor::new("សី");
        editor.select_syllable(0);
        editor.select_part(1);
        editor.toggle_coeng();
        editor.press("រ");
        assert_eq!(editor.text(), "ស្រ");
        let snap = editor.snapshot();
        assert_eq!(snap.cursor, 3);
        assert_eq!(snap.selected_syllable, None);
        assert!(!snap.coeng_armed);
    }

    #[test]
    fn ru_has_no_subscript() {
        assert!(!has_subscript_form('ឡ'));
        assert!(has_subscript_form('រ'));
    }

    #[test]
    fn empty_text_cannot_save() {
        assert!(!SpellEditor::new("").snapshot().can_save);
        assert!(!SpellEditor::new("  ").snapshot().can_save);
        assert!(SpellEditor::new("ក").snapshot().can_save);
    }
}
