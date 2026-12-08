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
}
