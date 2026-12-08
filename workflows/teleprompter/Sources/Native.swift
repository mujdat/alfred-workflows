import AppKit
import Foundation

func writeTextToPasteboard(_ text: String) -> Bool {
    NSPasteboard.general.clearContents()

    return NSPasteboard.general.setString(text, forType: .string)
}

func openInDefaultEditor(_ path: String) {
    NSWorkspace.shared.open(URL(fileURLWithPath: path))
}
