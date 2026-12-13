package com.khmerime.input

// What to do to the end of the field so its roman text becomes another one: delete the last
// `deleteCount` chars, then insert `insert`.
data class FieldEdit(val deleteCount: Int, val insert: String)

// The roman sits right before the app's caret and a whole-roman rewrite (Segment Edit Mode) often
// changes only its tail, so keep the common prefix, delete the rest of `old` and insert the rest
// of `new`.
fun romanFieldDiff(old: String, new: String): FieldEdit {
    val common = old.commonPrefixWith(new).length
    return FieldEdit(old.length - common, new.substring(common))
}
