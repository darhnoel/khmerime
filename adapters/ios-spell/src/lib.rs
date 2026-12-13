//! The spelling editor for iOS, in its own UniFFI namespace.
//!
//! The keyboard extension gets these through `khmerime_ios_keyboard`, which re-exports them; the
//! app links only this namespace, so its binary stays small (the keyboard's bindings would pull
//! in the whole engine).

use std::sync::{Arc, Mutex};

use khmerime_spell::{SpellEditor, SpellKey, SpellSnapshot, SpellTab};

uniffi::setup_scaffolding!("khmerime_ios_spell");

/// One key of the spelling keyboard. `kind` is "text", "coeng" or "backspace"; `text` is set
/// only for "text" keys.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosSpellKey {
    pub text: Option<String>,
    pub kind: String,
    pub width: u8,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosSpellSyllable {
    pub start: u32,
    pub end: u32,
    pub text: String,
}

/// Everything the spelling screen draws, returned after every editor call.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct IosSpellSnapshot {
    pub text: String,
    pub cursor: u32,
    /// 0 Consonants, 1 Vowels, 2 Others.
    pub tab: u8,
    pub coeng_armed: bool,
    pub syllables: Vec<IosSpellSyllable>,
    pub selected_syllable: Option<u32>,
    pub parts: Vec<String>,
    pub selected_part: Option<u32>,
    pub can_save: bool,
}

fn tab_index(tab: SpellTab) -> u8 {
    match tab {
        SpellTab::Consonants => 0,
        SpellTab::Vowels => 1,
        SpellTab::Others => 2,
    }
}

fn tab_from_index(index: u8) -> SpellTab {
    match index {
        1 => SpellTab::Vowels,
        2 => SpellTab::Others,
        _ => SpellTab::Consonants,
    }
}

impl From<&SpellSnapshot> for IosSpellSnapshot {
    fn from(snapshot: &SpellSnapshot) -> Self {
        IosSpellSnapshot {
            text: snapshot.text.clone(),
            cursor: snapshot.cursor as u32,
            tab: tab_index(snapshot.tab),
            coeng_armed: snapshot.coeng_armed,
            syllables: snapshot
                .syllables
                .iter()
                .map(|syllable| IosSpellSyllable {
                    start: syllable.start as u32,
                    end: syllable.end as u32,
                    text: syllable.text.clone(),
                })
                .collect(),
            selected_syllable: snapshot.selected_syllable.map(|i| i as u32),
            parts: snapshot.parts.clone(),
            selected_part: snapshot.selected_part.map(|i| i as u32),
            can_save: snapshot.can_save,
        }
    }
}

/// The key rows of one spelling tab (0 Consonants, 1 Vowels, 2 Others).
#[uniffi::export]
pub fn spell_layout(tab: u8) -> Vec<Vec<IosSpellKey>> {
    khmerime_spell::spell_layout(tab_from_index(tab))
        .into_iter()
        .map(|row| {
            row.keys
                .into_iter()
                .map(|(key, width)| match key {
                    SpellKey::Text(text) => IosSpellKey {
                        text: Some(text),
                        kind: "text".into(),
                        width,
                    },
                    SpellKey::Coeng => IosSpellKey {
                        text: None,
                        kind: "coeng".into(),
                        width,
                    },
                    SpellKey::Backspace => IosSpellKey {
                        text: None,
                        kind: "backspace".into(),
                        width,
                    },
                })
                .collect()
        })
        .collect()
}

/// Swift-visible spelling editor, exported via UniFFI. Every call returns the new snapshot.
#[derive(uniffi::Object)]
pub struct KhmerSpellEditor {
    inner: Mutex<SpellEditor>,
}

#[uniffi::export]
impl KhmerSpellEditor {
    #[uniffi::constructor]
    pub fn new(initial: String) -> Arc<Self> {
        Arc::new(KhmerSpellEditor {
            inner: Mutex::new(SpellEditor::new(&initial)),
        })
    }

    pub fn snapshot(&self) -> IosSpellSnapshot {
        IosSpellSnapshot::from(&self.inner.lock().unwrap().snapshot())
    }

    pub fn press(&self, text: String) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.press(&text);
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn toggle_coeng(&self) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.toggle_coeng();
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn backspace(&self) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.backspace();
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn set_tab(&self, tab: u8) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.set_tab(tab_from_index(tab));
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn set_cursor(&self, index: u32) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.set_cursor(index as usize);
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn select_syllable(&self, index: u32) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.select_syllable(index as usize);
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn select_part(&self, index: u32) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.select_part(index as usize);
        IosSpellSnapshot::from(&editor.snapshot())
    }

    pub fn clear_selection(&self) -> IosSpellSnapshot {
        let mut editor = self.inner.lock().unwrap();
        editor.clear_selection();
        IosSpellSnapshot::from(&editor.snapshot())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn spell_editor_snapshot_uses_tab_indexes_and_layout_rows() {
        let editor = KhmerSpellEditor::new("ម៉ែលី".into());
        let snap = editor.select_syllable(0);
        assert_eq!(snap.parts, vec!["ម", "៉", "ែ"]);
        assert_eq!(snap.selected_syllable, Some(0));
        assert_eq!(editor.set_tab(2).tab, 2);
        assert_eq!(editor.snapshot().text, "ម៉ែលី");

        let rows = spell_layout(0);
        assert_eq!(rows[0].len(), 10);
        assert_eq!(rows[3].last().unwrap().kind, "backspace");
        assert_eq!(rows[3][3].kind, "coeng");
        assert_eq!(rows[3][3].text, None);
    }
}
