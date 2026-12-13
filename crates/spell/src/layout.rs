//! Keycap layout of the spelling keyboard.

use crate::{SpellKey, SpellKeyRow, SpellTab};

const CONSONANT_ROWS: [&str; 3] = ["ក ខ គ ឃ ង ច ឆ ជ ឈ ញ", "ដ ឋ ឌ ឍ ណ ត ថ ទ ធ ន", "ប ផ ព ភ ម យ រ ល វ ស"];
const CONSONANT_LAST: &str = "ហ ឡ អ";

const VOWEL_ROWS: [&str; 3] = ["ា ិ ី ឹ ឺ ុ ូ ួ", "ើ ឿ ៀ េ ែ ៃ ោ ៅ", "ុំ ំ ាំ ះ ុះ េះ ោះ ៈ"];
const VOWEL_SIGNS: &str = "់ ៉ ៊ ៍ ័ ៌";

const OTHERS_ROWS: [&str; 4] = [
    "០ ១ ២ ៣ ៤ ៥ ៦ ៧ ៨ ៩",
    "ឥ ឦ ឧ ឩ ឪ ឫ ឬ ឭ ឮ ឯ",
    "ឰ ឱ ឲ ឳ ៏ ៎ ៗ ៛ « »",
    "។ ៕ ៖ ? ! . - '",
];

fn text_row(keys: &str) -> Vec<(SpellKey, u8)> {
    keys.split_whitespace()
        .map(|k| (SpellKey::Text(k.to_string()), 1))
        .collect()
}

pub fn spell_layout(tab: SpellTab) -> Vec<SpellKeyRow> {
    match tab {
        SpellTab::Consonants => {
            let mut rows: Vec<SpellKeyRow> = CONSONANT_ROWS
                .iter()
                .map(|r| SpellKeyRow { keys: text_row(r) })
                .collect();
            let mut last = text_row(CONSONANT_LAST);
            last.push((SpellKey::Coeng, 4));
            last.push((SpellKey::Backspace, 3));
            rows.push(SpellKeyRow { keys: last });
            rows
        }
        SpellTab::Vowels => {
            let mut rows: Vec<SpellKeyRow> = VOWEL_ROWS.iter().map(|r| SpellKeyRow { keys: text_row(r) }).collect();
            let mut last = vec![(SpellKey::Coeng, 1)];
            last.extend(text_row(VOWEL_SIGNS));
            last.push((SpellKey::Backspace, 1));
            rows.push(SpellKeyRow { keys: last });
            rows
        }
        SpellTab::Others => {
            let mut rows: Vec<SpellKeyRow> = OTHERS_ROWS.iter().map(|r| SpellKeyRow { keys: text_row(r) }).collect();
            if let Some(last) = rows.last_mut() {
                last.keys.push((SpellKey::Backspace, 2));
            }
            rows
        }
    }
}

pub fn tab_label(tab: SpellTab) -> &'static str {
    match tab {
        SpellTab::Consonants => "ក ខ គ",
        SpellTab::Vowels => "ា ិ ់",
        SpellTab::Others => "ឥ ១ ។",
    }
}

/// Every consonant has a subscript (coeng) form except ឡ.
pub fn has_subscript_form(consonant: char) -> bool {
    consonant != 'ឡ'
}
