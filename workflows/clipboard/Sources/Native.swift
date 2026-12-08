import AppKit
import Foundation
import Vision

struct PasteboardError: Error, CustomStringConvertible {
    let description: String
}

func writeToPasteboard(_ entry: Entry) throws {
    let pasteboard = NSPasteboard.general
    let written: Bool

    switch entry.kind {
    case .image:
        guard let path = entry.imagePath, let data = try? Data(contentsOf: path) else {
            throw DatabaseError(description: "Image data for \(entry.uid) is missing")
        }

        let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
        pasteboard.clearContents()
        written = pasteboard.setData(data, forType: .tiff)

        if let png {
            pasteboard.setData(png, forType: .png)
        }
    case .file:
        let urls = entry.filePaths.map { NSURL(fileURLWithPath: $0) }
        pasteboard.clearContents()
        written = pasteboard.writeObjects(urls)
    default:
        pasteboard.clearContents()
        written = pasteboard.setString(entry.text, forType: .string)
    }

    if !written {
        throw PasteboardError(description: "Couldn't put entry \(entry.uid) on the pasteboard")
    }
}

func writeTextToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

func recognizeText(_ entry: Entry) throws -> String {
    if let cached = cachedOCR(entry) {
        return cached
    }

    guard let path = entry.imagePath, let hash = entry.dataHash,
          let image = NSImage(contentsOf: path),
          let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else {
        throw DatabaseError(description: "Image data for \(entry.uid) is missing")
    }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["de-DE", "en-US"]
    request.usesLanguageCorrection = true

    try VNImageRequestHandler(cgImage: cgImage).perform([request])

    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    let text = lines.joined(separator: "\n")
    try? text.write(to: Paths.ocr.appending(path: "\(hash).txt"), atomically: true, encoding: .utf8)

    return text
}

private let thumbnailEdge: CGFloat = 256
private let previewEdge: CGFloat = 1200

func thumbnail(for entry: Entry) -> URL? {
    scaledImage(for: entry, edge: thumbnailEdge, in: Paths.thumbnails)
}

func previewImage(for entry: Entry) -> URL? {
    scaledImage(for: entry, edge: previewEdge, in: Paths.previews)
}

private func scaledImage(for entry: Entry, edge: CGFloat, in directory: URL) -> URL? {
    guard let hash = entry.dataHash, let source = entry.imagePath else {
        return nil
    }

    let target = directory.appending(path: "\(hash).png")

    if FileManager.default.fileExists(atPath: target.path) {
        return target
    }

    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: edge,
    ]

    guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary),
          let destination = CGImageDestinationCreateWithURL(target as CFURL, "public.png" as CFString, 1, nil)
    else {
        return nil
    }

    CGImageDestinationAddImage(destination, image, nil)

    return CGImageDestinationFinalize(destination) ? target : nil
}

private let backgroundImageByteLimit = 25 * 1024 * 1024
private let backgroundImagePixelLimit = 50_000_000

func isWithinBackgroundImageLimits(_ entry: Entry) -> Bool {
    guard let path = entry.imagePath,
          let bytes = try? path.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          let size = imagePixelSize(entry)
    else {
        return false
    }

    return bytes <= backgroundImageByteLimit && size.width * size.height <= backgroundImagePixelLimit
}

func imagePixelSize(_ entry: Entry) -> (width: Int, height: Int)? {
    guard let path = entry.imagePath,
          let source = CGImageSourceCreateWithURL(path as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? Int,
          let height = properties[kCGImagePropertyPixelHeight] as? Int
    else {
        return nil
    }

    return (width, height)
}

func quickLook(_ entry: Entry) {
    let paths = entry.kind == .image
        ? [entry.imagePath?.path].compactMap { $0 }
        : entry.filePaths.filter { FileManager.default.fileExists(atPath: $0) }

    guard !paths.isEmpty else {
        return
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
    process.arguments = ["-p"] + paths
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
    process.waitUntilExit()
}

let queuePasteFailedNotice = "Couldn't paste"

func isAvailable(_ item: QueueItem) -> Bool {
    let entry = item.entry

    switch item.kind {
    case .image:
        return entry.imagePath.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    case .file:
        return entry.filePaths.contains { FileManager.default.fileExists(atPath: $0) }
    default:
        return true
    }
}

private let vKeyCode: CGKeyCode = 9

func postPasteShortcut() -> Bool {
    guard AXIsProcessTrusted(),
          let source = CGEventSource(stateID: .privateState),
          let down = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
          let up = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
    else {
        return false
    }

    down.flags = .maskCommand
    up.flags = .maskCommand
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)

    return true
}

func pasteNextQueued() -> QueueNextOutcome {
    lockSession(Paths.sessionLock)
    var session = Session.load()
    let outcome = pasteQueued(&session, postsShortcut: true)
    session.save()

    return outcome
}

func pasteQueued(_ session: inout Session, postsShortcut: Bool) -> QueueNextOutcome {
    do {
        let result = try session.pasteQueue.pasteNext(isAvailable: isAvailable) { try writeToPasteboard($0.entry) }
        let outcome: QueueNextOutcome = !result.didPaste ? .failed : postsShortcut && postPasteShortcut() ? .pasted : .needsPasteShortcut
        showHUD(result.notice)

        return outcome
    } catch {
        recordFinishFailure(error)
        showHUD(queuePasteFailedNotice)

        return .failed
    }
}
