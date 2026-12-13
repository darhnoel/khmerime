// SpellCopy
// =========
// The Khmer words the spelling screen shows (the plan's Copy table; wording to be confirmed by
// the owner before merge). Khmer only: the keyboard puts no English on screen.

enum SpellCopy {
    // Copy key `save`: the strip's Save button.
    static let save = "រក្សាទុក"
    // Copy key `needs_full_access`: Save without Full Access.
    static let needsFullAccess = "សូមបើក «ចូលប្រើពេញលេញ» ដើម្បីរក្សាទុកពាក្យ"
    // Copy key `save_failed`: Save with Full Access on, when writing the words file fails.
    static let saveFailed = "មិនអាចរក្សាទុកបាន"
    // VoiceOver labels for the two icons: ✎ in the preedit strip, ✕ in the spelling strip.
    static let openSpelling = "កែអក្ខរាវិរុទ្ធ"
    static let cancel = "បោះបង់"
    // The three tabs, labelled by their first letters.
    static let tabs = ["ក ខ គ", "ា ិ ់", "ឥ ១ ។"]
}

// ForgetCopy
// ==========
// The Khmer words of the Forget card and its notice (the next-word plan's Copy table, the same
// as Android's forget_action, forgotten_notice and saved_words_undo).
enum ForgetCopy {
    // The card under a long-pressed learned word or ★ chip.
    static let forgetAction = "⊘ បំភ្លេច"
    // The notice after a forget: "បានបំភ្លេច X", X being the word.
    static func forgotten(_ word: String) -> String { "បានបំភ្លេច " + word }
    // The notice's Undo.
    static let undo = "មិនធ្វើវិញ"
}
