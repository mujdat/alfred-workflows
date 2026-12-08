import Foundation

switch CommandLine.arguments.dropFirst().first {
case "start":
    startLock()
case "lock":
    runLock()
default:
    FileHandle.standardError.write(Data("usage: keyboard-lock start|lock\n".utf8))
    exit(64)
}
