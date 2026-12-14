import CoreText
import UIKit

// HintFit
// =======
// Sizing and placement for the small hint glyph in a key's top-right corner (the digits on
// Q-P and the Khmer marks on A-M). The glyph keeps the standard hint size when it fits its
// box and shrinks proportionally until it does, and it is placed by its measured ink, not by
// the line box: a tall mark such as ៌ rises above the font's ascent line, so a line-box frame
// would let it cross the key's top edge.
//
// Android equivalent: `HintFit.kt`.

enum HintFit {
    // The gap between the hint's ink and the key's top and right edges.
    static let margin: CGFloat = 4

    // Scale factor (at most 1) that fits a glyph of the given size inside the box.
    static func scale(glyph: CGSize, box: CGSize) -> CGFloat {
        guard glyph.width > 0, glyph.height > 0 else { return 1 }
        return min(1, box.width / glyph.width, box.height / glyph.height)
    }

    // The hint's box: half the key's width and a third of its height. `forKey` is the area
    // the hint may use, the key's size less its margins.
    static func box(forKey key: CGSize) -> CGSize {
        CGSize(width: key.width * 0.5, height: key.height / 3)
    }

    // The hint's box inside a key of the given size.
    static func box(inKeyOfSize key: CGSize) -> CGSize {
        box(forKey: CGSize(width: key.width - margin * 2, height: key.height - margin * 2))
    }

    // The bounds of the glyph's drawn outline, measured from the text's baseline origin
    // (y up). Its minX is the left side bearing and its maxY the height above the baseline.
    static func inkBounds(of text: String, font: UIFont) -> CGRect {
        CTLineGetBoundsWithOptions(line(of: text, font: font), .useGlyphPathBounds)
    }

    // The text as a CoreText line that paints in the graphics context's fill color. Without
    // the attribute CTLineDraw paints black whatever the fill color is.
    static func line(of text: String, font: UIFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
    }

    struct Result: Equatable {
        let fontSize: CGFloat
        // The ink bounds at `fontSize`, measured from the baseline origin (y up).
        let ink: CGRect
    }

    // The largest font size at most `baseSize` whose ink fits the hint box of a key.
    // Measures at the base size, scales, then measures again at the shrunk size.
    static func fit(text: String, baseSize: CGFloat, keySize: CGSize) -> Result {
        let box = box(inKeyOfSize: keySize)
        var size = baseSize
        var ink = inkBounds(of: text, font: .systemFont(ofSize: size))
        // Glyph outlines scale linearly, so one pass settles it; a second pass absorbs
        // rounding from the shaper.
        for _ in 0..<3 {
            let scale = scale(glyph: ink.size, box: box)
            if scale >= 1 { break }
            size *= scale
            ink = inkBounds(of: text, font: .systemFont(ofSize: size))
        }
        return Result(fontSize: size, ink: ink)
    }
}

// A label whose frame is its glyph's ink. UILabel draws the line box, so ink taller than the
// line (a tall Khmer mark) falls outside the frame; this draws the line so the ink's corner
// sits at the frame's corner and the frame holds exactly the ink.
final class HintLabel: UILabel {
    // The ink bounds from the text's baseline origin (y up), as HintFit measures them.
    private(set) var ink: CGRect = .zero

    func show(_ text: String, fit: HintFit.Result) {
        guard self.text != text || font.pointSize != fit.fontSize || ink != fit.ink else { return }
        self.text = text
        font = .systemFont(ofSize: fit.fontSize)
        ink = fit.ink
        setNeedsDisplay()
    }

    override func drawText(in rect: CGRect) {
        guard let text, !text.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        let line = HintFit.line(of: text, font: font)
        context.saveGState()
        // UIKit's y-down space to CoreText's y-up space, then put the ink's lower-left at
        // the frame's lower-left.
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.setFillColor(textColor.resolvedColor(with: traitCollection).cgColor)
        context.textPosition = CGPoint(x: -ink.minX, y: -ink.minY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
