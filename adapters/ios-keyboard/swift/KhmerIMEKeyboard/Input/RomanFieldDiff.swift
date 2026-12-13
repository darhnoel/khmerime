import Foundation

// RomanFieldDiff
// ==============
// The roman sits at the end of the field, and an edit mid-roman changes only its tail. Keep the
// common prefix, delete the rest of `old` and insert the rest of `new`. Counted in Characters,
// the unit `deleteBackward()` removes.
enum RomanFieldDiff {
    static func edit(from old: String, to new: String) -> (deleteCount: Int, insert: String) {
        var common = 0
        var oldIndex = old.startIndex
        var newIndex = new.startIndex
        while oldIndex < old.endIndex, newIndex < new.endIndex, old[oldIndex] == new[newIndex] {
            common += 1
            oldIndex = old.index(after: oldIndex)
            newIndex = new.index(after: newIndex)
        }
        return (old.count - common, String(new[newIndex...]))
    }
}
