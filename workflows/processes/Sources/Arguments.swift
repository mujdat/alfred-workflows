import Foundation

struct ForwardedCommand: Equatable {
    let command: String
    let arguments: [String]
}

func requiredArgument(_ arguments: [String], _ index: Int, of command: String) throws -> String {
    guard arguments.indices.contains(index) else {
        throw CommandError(description: "Missing argument \(index + 1) for \(command)")
    }

    return arguments[index]
}

func panelCommand(_ arguments: [String]) throws -> ForwardedCommand {
    ForwardedCommand(command: try requiredArgument(arguments, 0, of: "menu-run"), arguments: [try requiredArgument(arguments, 1, of: "menu-run")])
}

func enterCommand(for row: Row) -> ForwardedCommand {
    ForwardedCommand(command: row.listener == nil ? "quit" : "free", arguments: [row.id])
}
