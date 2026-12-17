struct KeyboardLayerVisibility {
    let showsQwerty: Bool
    let showsNumeric: Bool
    let showsSymbols: Bool
    let showsCandidateRow: Bool
    // Spell mode: the spelling keys take the key layers' and the candidate row's place.
    let showsSpell: Bool
    // Row 1: the strip (tool pill / composition), unless spelling or searching emoji covers it.
    let showsStrip: Bool
    // The emoji panel covers the key layers; its search bar covers the candidate row.
    let showsEmojiPanel: Bool
    let showsEmojiSearchBar: Bool
    // Emoji search: the search field covers the strip; the letter keys edit the query.
    let showsEmojiSearchField: Bool

    init(state: KeyboardState, emoji: EmojiMode = .closed) {
        let keysShown = emoji != .panel
        showsQwerty = keysShown && (state == .qwerty || state == .charPick)
        showsNumeric = keysShown && state == .numeric
        showsSymbols = keysShown && state == .symbols
        showsCandidateRow = state != .spell && emoji != .panel
        showsSpell = state == .spell
        showsStrip = state != .spell && emoji != .search
        showsEmojiPanel = emoji == .panel
        showsEmojiSearchBar = emoji == .panel
        showsEmojiSearchField = emoji == .search
    }
}
