import CoreText
import UIKit
import XCTest
@testable import KhmerIMEKeyboard

final class HintFitTests: XCTestCase {
    func test_hintFit_shrinksOnlyWhatOverflows() {
        XCTAssertEqual(HintFit.scale(glyph: CGSize(width: 10, height: 10), box: CGSize(width: 20, height: 15)), 1)
        XCTAssertEqual(HintFit.scale(glyph: CGSize(width: 40, height: 10), box: CGSize(width: 20, height: 15)), 0.5)
        XCTAssertEqual(HintFit.scale(glyph: CGSize(width: 10, height: 30), box: CGSize(width: 20, height: 15)), 0.5)
        XCTAssertEqual(HintFit.scale(glyph: CGSize(width: 0, height: -3), box: CGSize(width: 20, height: 15)), 1)
    }

    func test_box_isHalfTheWidthAndAThirdOfTheHeight() {
        XCTAssertEqual(HintFit.box(forKey: CGSize(width: 40, height: 45)), CGSize(width: 20, height: 15))
    }

    // The measured ink matches the pixels CoreText really draws, for every mark and digit.
    func test_inkBounds_matchTheDrawnPixels() {
        let font = UIFont.systemFont(ofSize: GlassColorSpec.keyHintFontSize)
        let glyphs = QuickAccessSpec.keyMarks.map(\.commitText) + QuickAccessSpec.digits.map(\.commitText)
        for glyph in glyphs {
            let measured = HintFit.inkBounds(of: glyph, font: font)
            let drawn = rasterInk(of: glyph, font: font)
            XCTAssertGreaterThan(measured.width, 0, "\(glyph) has ink")
            XCTAssertEqual(measured.minX, drawn.minX, accuracy: 0.5, "\(glyph) left")
            XCTAssertEqual(measured.maxX, drawn.maxX, accuracy: 0.5, "\(glyph) right")
            XCTAssertEqual(measured.minY, drawn.minY, accuracy: 0.5, "\(glyph) bottom")
            XCTAssertEqual(measured.maxY, drawn.maxY, accuracy: 0.5, "\(glyph) top")
        }
    }

    // On the narrowest phone's key, every mark's fitted ink lies inside the hint box, and a mark
    // that already fits keeps the standard 10 pt size.
    func test_fit_putsEveryMarkInsideTheBox_andShrinksOnlyWhatOverflows() {
        let key = CGSize(width: 31.5, height: 45)
        let box = HintFit.box(inKeyOfSize: key)
        for mark in QuickAccessSpec.keyMarks.map(\.commitText) {
            let base = HintFit.inkBounds(of: mark, font: .systemFont(ofSize: GlassColorSpec.keyHintFontSize))
            let fit = HintFit.fit(text: mark, baseSize: GlassColorSpec.keyHintFontSize, keySize: key)
            XCTAssertLessThanOrEqual(fit.ink.width, box.width + 0.01, "\(mark) width")
            XCTAssertLessThanOrEqual(fit.ink.height, box.height + 0.01, "\(mark) height")
            XCTAssertLessThanOrEqual(fit.fontSize, GlassColorSpec.keyHintFontSize)
            if base.width <= box.width && base.height <= box.height {
                XCTAssertEqual(fit.fontSize, GlassColorSpec.keyHintFontSize, "\(mark) fits, so it keeps the standard size")
            } else {
                XCTAssertLessThan(fit.fontSize, GlassColorSpec.keyHintFontSize, "\(mark) overflows, so it shrinks")
            }
        }
    }

    func test_fit_shrinksAGlyphTooBigForATinyKey() {
        let fit = HintFit.fit(text: "៌", baseSize: 10, keySize: CGSize(width: 14, height: 14))
        XCTAssertLessThan(fit.fontSize, 10)
        let box = HintFit.box(inKeyOfSize: CGSize(width: 14, height: 14))
        XCTAssertLessThanOrEqual(fit.ink.width, box.width + 0.01)
        XCTAssertLessThanOrEqual(fit.ink.height, box.height + 0.01)
    }

    // The ink of `text` drawn at a baseline origin, read from a bitmap (y up, in points).
    private func rasterInk(of text: String, font: UIFont) -> CGRect {
        let side: CGFloat = 80
        let format = UIGraphicsImageRendererFormat()
        format.scale = 8
        format.opaque = true
        let origin = CGPoint(x: 30, y: 30)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            // UIKit's y-down space to CoreText's y-up space.
            context.translateBy(x: 0, y: side)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.setFillColor(UIColor.white.cgColor)
            context.textPosition = origin
            CTLineDraw(HintFit.line(of: text, font: font), context)
        }
        guard let cgImage = image.cgImage else { return .null }
        let pixels = cgImage.width
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = { context in
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
            return context.data?.assumingMemoryBound(to: UInt8.self)
        }(context) else { return .null }
        var minX = pixels, maxX = -1, minY = pixels, maxY = -1
        for row in 0..<pixels {
            for col in 0..<pixels where data[(row * pixels + col) * 4] > 127 {
                minX = min(minX, col); maxX = max(maxX, col)
                minY = min(minY, row); maxY = max(maxY, row)
            }
        }
        guard maxX >= 0 else { return .null }
        // Bitmap row 0 is the top of the image; the origin sits `side - origin.y` points below it.
        let scale = CGFloat(pixels) / side
        let left = CGFloat(minX) / scale - origin.x
        let right = CGFloat(maxX + 1) / scale - origin.x
        let top = (side - origin.y) - CGFloat(minY) / scale
        let bottom = (side - origin.y) - CGFloat(maxY + 1) / scale
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }
}
