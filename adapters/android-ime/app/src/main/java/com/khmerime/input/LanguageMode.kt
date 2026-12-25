package com.khmerime.input

// LanguageMode
// ============
// Whether the letter keys type English, kept across fields. The service builds a handler for every
// field, so the choice lives here: one instance per process, handed to each handler, which starts
// from it and updates it when EN turns English on or off. Main thread only.
class LanguageMode {
    var isEnglish: Boolean = false
}
