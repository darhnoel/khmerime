import importlib.util
import sys
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/data/emoji/build_emoji_data.py"
spec = importlib.util.spec_from_file_location("build_emoji_data", SCRIPT)
build = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = build
spec.loader.exec_module(build)

EMOJI_TEST = """\
# group: Smileys & Emotion
# subgroup: face-smiling
1F600                                                  ; fully-qualified     # 😀 E1.0 grinning face
263A FE0F                                              ; fully-qualified     # ☺️ E0.6 smiling face
263A                                                   ; unqualified         # ☺ E0.6 smiling face
# group: People & Body
1F44B                                                  ; fully-qualified     # 👋 E0.6 waving hand
1F44B 1F3FB                                            ; fully-qualified     # 👋🏻 E1.0 waving hand: light skin tone
# group: Component
1F3FB                                                  ; component           # 🏻 E1.0 light skin tone
# group: Symbols
2764 FE0F                                              ; fully-qualified     # ❤️ E0.6 red heart
# group: Flags
1F1F0 1F1ED                                            ; fully-qualified     # 🇰🇭 E2.0 flag: Cambodia
"""

ANNOTATIONS = """\
<ldml><annotations>
<annotation cp="😀">មុខ | ​ ញញឹម</annotation>
<annotation cp="😀" type="tts">មុខញញឹម</annotation>
<annotation cp="❤">បេះដូង | ស្រឡាញ់</annotation>
<annotation cp="❤" type="tts">បេះដូង</annotation>
</annotations></ldml>
"""

DERIVED = """\
<ldml><annotations>
<annotation cp="🇰🇭">ទង់ជាតិ</annotation>
<annotation cp="🇰🇭" type="tts">ទង់ជាតិ: កម្ពុជា</annotation>
</annotations></ldml>
"""


ENGLISH = """\
<ldml><annotations>
<annotation cp="😀">face | Grin</annotation>
<annotation cp="😀" type="tts">grinning face</annotation>
<annotation cp="❤">heart | love</annotation>
<annotation cp="❤" type="tts">red heart</annotation>
</annotations></ldml>
"""


def test_english_words_are_lower_case():
    words = build.parse_annotations(ENGLISH, lower=True)
    assert words["😀"] == ["grinning face", "face", "grin"]


def test_keeps_only_fully_qualified_emoji_without_skin_tones():
    rows = build.parse_emoji_test(EMOJI_TEST)
    assert [r.emoji for r in rows] == ["😀", "☺️", "👋", "❤️", "🇰🇭"]


def test_groups_map_to_panel_categories():
    rows = build.parse_emoji_test(EMOJI_TEST)
    assert [r.category for r in rows] == ["smileys", "smileys", "smileys", "symbols", "flags"]


def test_reads_the_emoji_version():
    rows = build.parse_emoji_test(EMOJI_TEST)
    assert rows[0].version == "1.0" and rows[-1].version == "2.0"


def test_annotations_put_the_name_first_and_drop_hidden_spaces():
    words = build.parse_annotations(ANNOTATIONS)
    assert words["😀"] == ["មុខញញឹម", "មុខ", "ញញឹម"]


def test_annotations_match_emoji_written_with_or_without_fe0f():
    rows = build.parse_emoji_test(EMOJI_TEST)
    words = build.merge_annotations(build.parse_annotations(ANNOTATIONS), build.parse_annotations(DERIVED))
    table = build.attach_words(rows, words)
    assert table["❤️"] == ["បេះដូង", "ស្រឡាញ់"]
    assert table["🇰🇭"] == ["ទង់ជាតិ: កម្ពុជា", "ទង់ជាតិ"]
    assert table["👋"] == []


def test_renders_one_line_per_emoji_and_pin():
    rows = build.parse_emoji_test(EMOJI_TEST)
    words = build.parse_annotations(ANNOTATIONS)
    english = build.attach_words(rows, build.parse_annotations(ENGLISH, lower=True))
    text = build.render(rows, build.attach_words(rows, words), {"ស្រឡាញ់": ["❤️", "😀"]}, english)
    lines = [line for line in text.splitlines() if not line.startswith("#")]
    assert lines[0] == "E\t😀\tsmileys\t1.0\tមុខញញឹម|មុខ|ញញឹម\tgrinning face|face|grin"
    assert "E\t❤️\tsymbols\t0.6\tបេះដូង|ស្រឡាញ់\tred heart|heart|love" in lines
    assert "E\t👋\tsmileys\t0.6\t\t" in lines
    assert lines[-1] == "P\tស្រឡាញ់\t❤️ 😀"


def test_pins_must_name_known_emoji():
    rows = build.parse_emoji_test(EMOJI_TEST)
    try:
        build.render(rows, {}, {"x": ["🦄"]}, {})
    except build.DataError:
        return
    raise AssertionError("unknown pinned emoji was accepted")
