import AppKit
import CoreText

private let emojiFont = CTFontCreateWithName("AppleColorEmoji" as CFString, 40, nil)

func rendersNatively(_ emoji: String) -> Bool {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.font: emojiFont]))

    guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else {
        return false
    }

    for run in runs {
        guard let attributes = CTRunGetAttributes(run) as? [CFString: Any],
              let font = attributes[kCTFontAttributeName],
              CTFontCopyPostScriptName(font as! CTFont) as String == "AppleColorEmoji"
        else {
            return false
        }
    }

    return CTLineGetTypographicBounds(line, nil, nil, nil) <= CTFontGetSize(emojiFont) * 1.25
}

private let sampleSize = 48

func glyphPixels(_ emoji: String) -> [PixelSample] {
    let bytesPerRow = sampleSize * 4
    var buffer = [UInt8](repeating: 0, count: bytesPerRow * sampleSize)

    let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
        guard let context = CGContext(
            data: raw.baseAddress, width: sampleSize, height: sampleSize, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }

        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, CGFloat(sampleSize) * 0.8, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.font: font]))
        context.textPosition = CGPoint(x: CGFloat(sampleSize) * 0.05, y: CGFloat(sampleSize) * 0.18)
        CTLineDraw(line, context)

        return true
    }

    guard drawn else {
        return []
    }

    var pixels: [PixelSample] = []

    for offset in stride(from: 0, to: buffer.count, by: 4) where buffer[offset + 3] > 200 {
        let alpha = Double(buffer[offset + 3])
        pixels.append(hsb(red: Double(buffer[offset]) / alpha, green: Double(buffer[offset + 1]) / alpha, blue: Double(buffer[offset + 2]) / alpha))
    }

    return pixels
}

private func hsb(red: Double, green: Double, blue: Double) -> PixelSample {
    let maximum = max(red, green, blue)
    let minimum = min(red, green, blue)
    let delta = maximum - minimum
    var hue = 0.0

    if delta > 0 {
        if maximum == red {
            hue = 60 * ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if maximum == green {
            hue = 60 * ((blue - red) / delta + 2)
        } else {
            hue = 60 * ((red - green) / delta + 4)
        }
    }

    return PixelSample(hue: hue < 0 ? hue + 360 : hue, saturation: maximum == 0 ? 0 : delta / maximum, brightness: maximum)
}

func writeTextToPasteboard(_ text: String) -> Bool {
    NSPasteboard.general.clearContents()

    return NSPasteboard.general.setString(text, forType: .string)
}
