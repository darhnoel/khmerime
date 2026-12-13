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
