package com.khmerime.emoji

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

// EmojiCatalogTest
// ================
// Parsing, the glyph filter, the grid sections and the Khmer search. The search cases run on the
// real data/emoji/emoji-km.tsv; the Khmer words below are copied from that file.

class EmojiCatalogTest {

    private val realData: EmojiCatalog by lazy {
        val file = listOf(
            File("../../../data/emoji/emoji-km.tsv"),
            File("../../data/emoji/emoji-km.tsv"),
        ).first { it.isFile }
        EmojiCatalog.parse(file.readText())
    }

    private val sample = """
        # comment line
        E	😀	smileys	1.0	មុខសើច|មុខ|សើច
        E	🐻	animals	0.6	ខ្លាឃ្មុំ|មុខ
        E	🫠	smileys	14.0	សញ្ញាមុខរលាយ|មុខរលាយ
        P	សើច	😂 😀
    """.trimIndent()

    // ── Parse ─────────────────────────────────────────────────────────────────

    @Test
    fun parse_readsEntriesInPanelOrder_andSkipsComments() {
        val catalog = EmojiCatalog.parse(sample)

        assertEquals(listOf("😀", "🐻", "🫠"), catalog.entries.map { it.emoji })
        val first = catalog.entries.first()
        assertEquals(EmojiSectionKind.Smileys, first.section)
        assertEquals("1.0", first.version)
        assertEquals(listOf("មុខសើច", "មុខ", "សើច"), first.words)
    }

    @Test
    fun parse_readsPins() {
        val catalog = EmojiCatalog.parse(sample)

        assertEquals(mapOf("សើច" to listOf("😂", "😀")), catalog.pins)
    }

    @Test
    fun parse_realData_hasEveryCategory() {
        val kinds = realData.entries.map { it.section }.toSet()

        assertEquals(EmojiSectionKind.values().filter { it != EmojiSectionKind.Recent }.toSet(), kinds)
        assertTrue(realData.entries.size > 1000)
    }

    // ── Supported ─────────────────────────────────────────────────────────────

    @Test
    fun supported_dropsEmojiThePhoneCannotDraw() {
        val catalog = EmojiCatalog.parse(sample).supported { it != "🫠" }

        assertEquals(listOf("😀", "🐻"), catalog.entries.map { it.emoji })
    }

    @Test
    fun supported_dropsPinnedEmojiThatAreNotInTheCatalog() {
        // 😂 is pinned but has no E line here, so search must not offer it.
        val catalog = EmojiCatalog.parse(sample).supported { true }

        assertEquals(listOf("😀"), catalog.search("សើច"))
    }

    // ── Sections ──────────────────────────────────────────────────────────────

    @Test
    fun sections_withoutRecents_startAtSmileys_inSpecOrder() {
        val sections = realData.sections(emptyList())

        assertEquals(
            listOf(
                EmojiSectionKind.Smileys, EmojiSectionKind.Animals, EmojiSectionKind.Food,
                EmojiSectionKind.Activities, EmojiSectionKind.Travel, EmojiSectionKind.Objects,
                EmojiSectionKind.Symbols, EmojiSectionKind.Flags,
            ),
            sections.map { it.kind },
        )
    }

    @Test
    fun sections_withRecents_putRecentFirst() {
        val sections = EmojiCatalog.parse(sample).sections(listOf("🐻", "😀"))

        assertEquals(EmojiSectionKind.Recent, sections.first().kind)
        assertEquals(listOf("🐻", "😀"), sections.first().emoji)
        assertEquals(listOf("😀", "🫠"), sections[1].emoji)
    }

    @Test
    fun sections_skipEmptyCategories() {
        val sections = EmojiCatalog.parse(sample).sections(emptyList())

        assertEquals(listOf(EmojiSectionKind.Smileys, EmojiSectionKind.Animals), sections.map { it.kind })
    }

    // ── Search (real data) ────────────────────────────────────────────────────

    @Test
    fun search_love_startsWithThePinnedHearts() {
        assertEquals(listOf("❤️", "🥰", "😍"), realData.search("ស្រឡាញ់").take(3))
    }

    @Test
    fun search_laugh_startsWithThePinnedFaces() {
        assertEquals(listOf("😂", "🤣", "😆"), realData.search("សើច").take(3))
    }

    @Test
    fun search_fire_startsWithFire() {
        assertEquals("🔥", realData.search("ភ្លើង").first())
    }

    @Test
    fun search_cambodia_findsTheFlagByContains() {
        assertTrue(realData.search("កម្ពុជា").contains("🇰🇭"))
    }

    @Test
    fun search_blankQuery_findsNothing() {
        assertEquals(emptyList<String>(), realData.search("  "))
        assertEquals(emptyList<String>(), realData.search(""))
    }

    @Test
    fun search_ignoresZeroWidthSpaces() {
        val plain = realData.search("ស្រឡាញ់")

        assertEquals(plain, realData.search("ស្រ​ឡាញ់"))
        assertEquals(plain, realData.search("﻿ ស្រឡាញ់‌ "))
    }

    @Test
    fun search_hasNoDuplicates_andHonoursTheLimit() {
        val results = realData.search("មុខ")

        assertEquals(40, results.size)
        assertEquals(results.size, results.toSet().size)
        assertEquals(5, realData.search("មុខ", limit = 5).size)
    }

    @Test
    fun search_ranksExactWordsBeforePrefixesBeforeContains() {
        // The tiers do not depend on the script, so plain Latin words stand in here.
        val catalog = EmojiCatalog.parse(
            """
            E	🅰	symbols	1.0	xab
            E	🅱	symbols	1.0	abc
            E	🆎	symbols	1.0	ab
            """.trimIndent(),
        )

        assertEquals(listOf("🆎", "🅱", "🅰"), catalog.search("ab"))
    }

    // ── Search over several queries (the composition's spellings) ─────────────

    // The engine's first spelling of srolanh (data/roman_lookup.csv) is not in the emoji data.
    private val variant = "ស្រលាញ់"

    @Test
    fun searchQueries_concatenateEachQuerysResultsInOrder() {
        assertEquals(listOf("❤️", "🥰", "😍"), realData.search(listOf(variant, "ស្រឡាញ់")).take(3))
    }

    @Test
    fun searchQueries_aSpellingMissingFromTheData_findsNothing() {
        assertEquals(emptyList<String>(), realData.search(listOf(variant)))
    }

    @Test
    fun searchQueries_dropDuplicatesAcrossQueries_andHonourTheLimit() {
        val results = realData.search(listOf("ស្រឡាញ់", "ស្រឡាញ់", "សើច"))

        assertEquals(results.size, results.toSet().size)
        assertEquals(realData.search("ស្រឡាញ់"), results.take(realData.search("ស្រឡាញ់").size))
        assertEquals(3, realData.search(listOf("ស្រឡាញ់", "សើច"), limit = 3).size)
    }

    // ── English ───────────────────────────────────────────────────────────────

    @Test
    fun parse_readsTheEnglishColumn_andToleratesEmptyOrMissingLists() {
        val catalog = EmojiCatalog.parse(
            "E\t❤️\tsmileys\t0.6\tបេះដូង|ស្រឡាញ់\tred heart|emotion|heart|love|red\n" +
                "E\t🅰\tsymbols\t1.0\t\tab|abc\n" +
                "E\t🅱\tsymbols\t1.0\tសើច\n",
        )

        assertEquals(listOf("red heart", "emotion", "heart", "love", "red"), catalog.entries[0].english)
        assertEquals(emptyList<String>(), catalog.entries[1].words)
        assertEquals(listOf("ab", "abc"), catalog.entries[1].english)
        assertEquals(emptyList<String>(), catalog.entries[2].english)
    }

    @Test
    fun englishSearch_love_findsTheRedHeart_inAnyCase() {
        val results = realData.search(emptyList(), english = "love")

        assertTrue(results.contains("❤️"))
        assertEquals(results, realData.search(emptyList(), english = "LOVE"))
        assertEquals(results, realData.search(emptyList(), english = " Love "))
    }

    @Test
    fun englishSearch_ranksExactBeforePrefixBeforeContains() {
        val catalog = EmojiCatalog.parse(
            "E\t🅰\tsymbols\t1.0\t\txab\n" +
                "E\t🅱\tsymbols\t1.0\t\tabc\n" +
                "E\t🆎\tsymbols\t1.0\t\tab\n",
        )

        assertEquals(listOf("🆎", "🅱", "🅰"), catalog.search(emptyList(), english = "ab"))
    }

    @Test
    fun englishSearch_doesNotMatchKhmerWords_andKhmerSearchDoesNotMatchEnglish() {
        assertEquals(emptyList<String>(), realData.search(emptyList(), english = "ស្រឡាញ់"))
        assertEquals(emptyList<String>(), realData.search("love"))
    }

    @Test
    fun combined_khmerFirst_thenEnglish_noDuplicates_limitKept() {
        val khmer = realData.search("ស្រឡាញ់")
        val english = realData.search(emptyList(), english = "love")

        val both = realData.search(listOf("ស្រឡាញ់"), english = "love", limit = 1000)

        assertEquals(listOf("❤️", "🥰", "😍"), both.take(3))
        assertEquals(khmer, both.take(khmer.size))
        assertEquals((khmer + english).distinct(), both)
        assertEquals(40, realData.search(listOf("ស្រឡាញ់"), english = "e").size)
    }
}
