import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "agent":
    runAgent()
case "filter":
    emit(["items": filterItems(query: arguments.dropFirst().joined(separator: " "), snapshot: runningSnapshot(), now: Date())])
case "send":
    sendCommand(arguments.dropFirst().joined(separator: " "))
default:
    FileHandle.standardError.write(Data("usage: Espresso agent | filter <query> | send <command>\n".utf8))
    exit(64)
}
