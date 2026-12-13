struct KeyboardLayerVisibility {
    let showsQwerty: Bool
    let showsNumeric: Bool
    let showsSymbols: Bool
    let showsCandidateRow: Bool
    // Spell mode: the spelling keys take the key layers' and the candidate row's place.
    let showsSpell: Bool

    init(state: KeyboardState) {
        showsQwerty = state == .qwerty || state == .charPick
        showsNumeric = state == .numeric
        showsSymbols = state == .symbols
        showsCandidateRow = state != .spell
        showsSpell = state == .spell
    }
}
