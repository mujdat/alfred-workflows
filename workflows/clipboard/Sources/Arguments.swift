import Foundation

struct UsageError: Error, CustomStringConvertible {
    let description: String
}

struct CommandArguments {
    let values: [String]

    func required(_ index: Int) throws -> String {
        guard values.count > index else {
            throw UsageError(description: "Missing argument \(index) for \(values.dropFirst().first ?? "command")")
        }

        return values[index]
    }

    func optional(_ index: Int) -> String {
        values.count > index ? values[index] : ""
    }

    func panelCommand() throws -> CommandArguments {
        CommandArguments(values: [values.first ?? "", try required(2), try required(3)])
    }

    func selectedUid(_ session: Session) throws -> String {
        let gridUid = optional(3)

        return session.filter == Filter.images.rawValue && !gridUid.isEmpty ? gridUid : try required(2)
    }
}

let queuePasteAction = "paste-queue"
let finishFailed: JSON = ["alfredworkflow": ["arg": "", "variables": ["ck_action": "failed"]]]

enum QueueNextOutcome {
    case pasted, needsPasteShortcut, failed
}

func queueNextResult(_ outcome: QueueNextOutcome) -> JSON {
    switch outcome {
    case .pasted: ["alfredworkflow": ["arg": "", "variables": ["ck_action": "done"]]]
    case .needsPasteShortcut: ["alfredworkflow": ["arg": "", "variables": ["ck_action": queuePasteAction]]]
    case .failed: finishFailed
    }
}

func commandChangesSession(_ command: String, action: String) -> Bool {
    switch command {
    case "warm":
        false
    case "finish":
        action == queuePasteAction
    default:
        true
    }
}
