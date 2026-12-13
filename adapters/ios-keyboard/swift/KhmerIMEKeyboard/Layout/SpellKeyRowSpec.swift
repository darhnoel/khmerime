import CoreGraphics

// SpellKeyRowSpec
// ===============
// What the spelling keyboard draws, kept apart from the views so it runs in unit tests.
// Mirrors the Android SpellKeyRowSpec.

enum SpellKeyRowSpec {

    static let consonantTab: UInt8 = 0
    static let tabCount: UInt8 = 3

    // Key widths for one row. A key spans `width` columns; a row has 10 columns (8 on the vowel
    // tab), which is the sum of its keys' widths. Widths are cut at the column edges, so they
    // always add up to the whole row.
    static func columnWidths(_ row: [IosSpellKey], totalWidth: CGFloat) -> [CGFloat] {
        let columns = CGFloat(max(row.reduce(0) { $0 + Int($1.width) }, 1))
        var used = 0
        var edge: CGFloat = 0
        return row.map { key in
            used += Int(key.width)
            let next = totalWidth * CGFloat(used) / columns
            defer { edge = next }
            return next - edge
        }
    }

    // The keycap text. While the subscript toggle is on, a consonant shows its subscript form;
    // ឡ has none and stays plain (dimmed). A subscript consonant sits on an explicit ◌, like the
    // candidate row. A lone vowel sign, mark or ្ needs none: Apple's Khmer shaper draws its own
    // dotted circle, and an explicit one would show twice.
    static func keyLabel(_ text: String, coengArmed: Bool) -> String {
        if coengArmed && isConsonant(text) && text != noSubscript {
            return "\(dottedCircle)\(coeng)\(text)"
        }
        if text.unicodeScalars.first == coeng && text.unicodeScalars.count > 1 {
            return "\(dottedCircle)\(text)"
        }
        return text
    }

    // ឡ has no subscript form: while the toggle is on it is dimmed and does nothing.
    static func isInert(_ text: String, coengArmed: Bool) -> Bool {
        coengArmed && text == noSubscript
    }

    // The tab whose keys replace a selected part: a consonant or subscript opens the consonants,
    // a vowel sign the vowels, and so on. nil when no tab has it.
    static func tabForPart(_ part: String) -> UInt8? {
        if part.unicodeScalars.first == coeng { return consonantTab }
        return layouts.firstIndex { rows in rows.contains { row in row.contains { $0.text == part } } }
            .map { UInt8($0) }
    }

    // Selects part `index` of the selected syllable and gets the keys ready to replace it: a
    // subscript part arms the subscript toggle (any other part disarms it), and the tab that has
    // the part opens. Shared by the keyboard's spell mode and the app's spelling panel.
    static func selectPart(_ editor: KhmerSpellEditor, index: Int) -> IosSpellSnapshot {
        var snapshot = editor.selectPart(index: UInt32(index))
        let part = snapshot.parts.indices.contains(index) ? snapshot.parts[index] : ""
        let isSubscript = part.unicodeScalars.first == coeng
        if isSubscript != snapshot.coengArmed { snapshot = editor.toggleCoeng() }
        if let tab = tabForPart(part), tab != snapshot.tab {
            snapshot = editor.setTab(tab: tab)
        }
        return snapshot
    }

    // The key rows of one tab (0 Consonants, 1 Vowels, 2 Others), from the Rust spelling editor.
    static func layout(tab: UInt8) -> [[IosSpellKey]] {
        layouts.indices.contains(Int(tab)) ? layouts[Int(tab)] : []
    }

    private static let layouts: [[[IosSpellKey]]] = (0..<tabCount).map { spellLayout(tab: $0) }

    private static func isConsonant(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard scalars.count == 1, let scalar = scalars.first else { return false }
        return (0x1780...0x17A2).contains(scalar.value)
    }

    private static let coeng: Unicode.Scalar = "\u{17D2}"
    private static let dottedCircle: Unicode.Scalar = "\u{25CC}"
    private static let noSubscript = "ឡ"
}
