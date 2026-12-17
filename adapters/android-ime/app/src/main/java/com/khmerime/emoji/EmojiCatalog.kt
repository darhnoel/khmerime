package com.khmerime.emoji

import java.text.Normalizer
import java.util.Locale

// EmojiCatalog
// ============
// The emoji panel's data: every emoji in panel order with its Khmer words, and the pinned search
// order for a few words. Parsed from data/emoji/emoji-km.tsv (shipped as the asset emoji-km.tsv):
//   E <emoji> <category> <version> <Khmer word>|… <English word>|…
//                                                    panel order; either list may be empty
//                                                    (English is lower case)
//   P <Khmer word> <emoji> <emoji> …                 pinned search order for that exact word
// Lines starting with # are comments. Mirrors the iOS EmojiCatalog.

data class EmojiEntry(
    val emoji: String,
    val section: EmojiSectionKind,
    val version: String,
    // Khmer words; the first is the emoji's name.
    val words: List<String>,
    // Lower-case English words (CLDR en).
    val english: List<String> = emptyList(),
)

data class EmojiSection(val kind: EmojiSectionKind, val emoji: List<String>)

class EmojiCatalog(
    val entries: List<EmojiEntry>,
    val pins: Map<String, List<String>>,
) {

    // The catalog without the emoji the phone cannot draw (Android: Paint.hasGlyph). Pins keep
    // only emoji still in the catalog.
    fun supported(canDraw: (String) -> Boolean): EmojiCatalog {
        val kept = entries.filter { canDraw(it.emoji) }
        val known = kept.mapTo(HashSet()) { it.emoji }
        return EmojiCatalog(kept, pins.mapValues { (_, emoji) -> emoji.filter { it in known } })
    }

    // The grid's sections: Recent first when there are recents, then each category in panel order
    // (a category with no emoji is left out).
    fun sections(recents: List<String>): List<EmojiSection> {
        val byKind = entries.groupBy({ it.section }, { it.emoji })
        val categories = EmojiSectionKind.categories.mapNotNull { kind ->
            byKind[kind]?.let { EmojiSection(kind, it) }
        }
        return if (recents.isEmpty()) categories else listOf(EmojiSection(EmojiSectionKind.Recent, recents)) + categories
    }

    // Emoji for a typed query, best first: the pins for the exact query, then emoji with a word
    // equal to it, then a word starting with it, then a word containing it; each tier in panel
    // order, no emoji twice, at most `limit`.
    fun search(query: String, limit: Int = DEFAULT_LIMIT): List<String> = search(listOf(query), limit = limit)

    // Several queries (each spelling of a word being typed): each query's results in order,
    // concatenated; then the results for `english` (the roman typed, against the English words,
    // case ignored). No emoji twice, at most `limit`.
    fun search(queries: List<String>, english: String? = null, limit: Int = DEFAULT_LIMIT): List<String> {
        val found = LinkedHashSet<String>()
        val ranked = queries.asSequence().flatMap { ranked(normalize(it), pins) { entry -> entry.words } } +
            ranked(normalizeEnglish(english ?: ""), emptyMap()) { entry -> entry.english }
        for (emoji in ranked) {
            found.add(emoji)
            if (found.size >= limit) break
        }
        return found.toList()
    }

    // The pins for `q`, then the emoji with a word equal to it, starting with it, containing it.
    private fun ranked(
        q: String,
        pins: Map<String, List<String>>,
        words: (EmojiEntry) -> List<String>,
    ): Sequence<String> = sequence {
        if (q.isEmpty()) return@sequence
        pins[q]?.let { yieldAll(it) }
        val tiers = listOf<(String) -> Boolean>({ it == q }, { it.startsWith(q) }, { it.contains(q) })
        for (matches in tiers) {
            for (entry in entries) if (words(entry).any(matches)) yield(entry.emoji)
        }
    }

    companion object {
        const val DEFAULT_LIMIT = 40

        // Zero-width characters a Khmer keyboard may leave between letters.
        private val ZERO_WIDTH = Regex("[​‌‍﻿]")

        fun normalize(query: String): String =
            Normalizer.normalize(query.replace(ZERO_WIDTH, "").trim(), Normalizer.Form.NFC)

        fun normalizeEnglish(query: String): String = normalize(query).lowercase(Locale.ROOT)

        private fun list(field: String?): List<String> =
            field?.split('|')?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty()

        fun parse(text: String): EmojiCatalog {
            val entries = ArrayList<EmojiEntry>()
            val pins = LinkedHashMap<String, List<String>>()
            text.lineSequence().map { it.trimEnd('\r') }.forEach { line ->
                if (line.isBlank() || line.startsWith("#")) return@forEach
                val fields = line.split('\t')
                when (fields[0]) {
                    "E" -> if (fields.size >= 4) {
                        val kind = EmojiSectionKind.forCategory(fields[2]) ?: return@forEach
                        val english = list(fields.getOrNull(5)).map { it.lowercase(Locale.ROOT) }
                        entries.add(EmojiEntry(fields[1], kind, fields[3], list(fields.getOrNull(4)), english))
                    }
                    "P" -> if (fields.size >= 3) {
                        pins[fields[1]] = fields[2].split(' ').filter { it.isNotEmpty() }
                    }
                }
            }
            return EmojiCatalog(entries, pins)
        }
    }
}
