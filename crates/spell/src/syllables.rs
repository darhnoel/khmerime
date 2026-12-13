//! Syllable and part segmentation for the spelling editor. Offsets are char indices.

const COENG: char = '\u{17D2}';

/// Khmer consonant letters U+1780..=U+17A2.
pub(crate) fn is_consonant(c: char) -> bool {
    ('\u{1780}'..='\u{17A2}').contains(&c)
}

/// Chars that attach to the syllable before them: U+17B6..=U+17D3 and U+17DD.
fn attaches(c: char) -> bool {
    ('\u{17B6}'..='\u{17D3}').contains(&c) || c == '\u{17DD}'
}

/// Char ranges `[start, end)` of each syllable.
pub(crate) fn syllable_ranges(chars: &[char]) -> Vec<(usize, usize)> {
    let mut starts: Vec<usize> = Vec::new();
    for (i, &c) in chars.iter().enumerate() {
        let after_coeng = i > 0 && chars[i - 1] == COENG && is_consonant(c);
        if !attaches(c) && !after_coeng {
            starts.push(i);
        }
    }
    // Leading attaching chars (no base yet) form their own first syllable.
    if chars.first().is_some_and(|_| starts.first() != Some(&0)) {
        starts.insert(0, 0);
    }
    starts
        .iter()
        .enumerate()
        .map(|(n, &start)| (start, starts.get(n + 1).copied().unwrap_or(chars.len())))
        .collect()
}

/// Char ranges `[start, end)` of the parts inside one syllable: the base char, each
/// coeng+consonant pair, and every other char on its own.
pub(crate) fn part_ranges(chars: &[char]) -> Vec<(usize, usize)> {
    let mut parts = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        let pair = i > 0 && chars[i] == COENG && chars.get(i + 1).is_some_and(|&c| is_consonant(c));
        let end = if pair { i + 2 } else { i + 1 };
        parts.push((i, end));
        i = end;
    }
    parts
}

pub(crate) fn split_parts(syllable: &str) -> Vec<String> {
    let chars: Vec<char> = syllable.chars().collect();
    part_ranges(&chars)
        .into_iter()
        .map(|(s, e)| chars[s..e].iter().collect())
        .collect()
}
