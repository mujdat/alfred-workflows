import Foundation

struct Listener: Codable, Equatable {
    let pid: Int32
    let port: Int
    let addresses: [String]
}

func parseListeners(_ output: String) -> [Listener] {
    var pid: Int32? = nil
    var order: [String] = []
    var addresses: [String: [String]] = [:]

    for line in output.split(separator: "\n") {
        if line.hasPrefix("p") {
            pid = Int32(line.dropFirst())
            continue
        }

        guard line.hasPrefix("n"), let pid, let colon = line.lastIndex(of: ":"), let port = Int(line[line.index(after: colon)...]) else {
            continue
        }

        let key = "\(pid):\(port)"
        let address = String(line[line.index(after: line.startIndex)..<colon])

        if addresses[key] == nil {
            order.append(key)
        }

        if !(addresses[key] ?? []).contains(address) {
            addresses[key, default: []].append(address)
        }
    }

    return order.compactMap { key in
        let parts = key.split(separator: ":")

        guard let pid = Int32(parts[0]), let port = Int(parts[1]) else {
            return nil
        }

        return Listener(pid: pid, port: port, addresses: addresses[key] ?? [])
    }
}

func parseWorkingFolders(_ output: String) -> [Int32: String] {
    var folders: [Int32: String] = [:]
    var pid: Int32? = nil

    for line in output.split(separator: "\n") {
        if line.hasPrefix("p") {
            pid = Int32(line.dropFirst())
        } else if line.hasPrefix("n"), let pid {
            folders[pid] = String(line.dropFirst())
        }
    }

    return folders
}

struct GitInfo: Codable, Equatable {
    let root: String
    let branch: String
}

func gitInfo(forFolder folder: String) -> GitInfo? {
    var directory = URL(fileURLWithPath: folder)

    while directory.path != "/" && !directory.path.isEmpty {
        let dotGit = directory.appending(path: ".git")
        var isDirectory: ObjCBool = false

        if FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
            var headFolder = dotGit

            if !isDirectory.boolValue {
                guard let pointer = readSmallFile(dotGit),
                      let gitDir = pointer.split(separator: "\n").first?.split(separator: " ", maxSplits: 1).last
                else {
                    return nil
                }

                let path = String(gitDir)
                headFolder = path.hasPrefix("/") ? URL(fileURLWithPath: path) : directory.appending(path: path)
            }

            guard let head = readSmallFile(headFolder.appending(path: "HEAD")) else {
                return nil
            }

            let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
            let branch = trimmed.hasPrefix("ref: refs/heads/") ? String(trimmed.dropFirst("ref: refs/heads/".count)) : String(trimmed.prefix(7))

            return GitInfo(root: directory.path, branch: branch)
        }

        directory = directory.deletingLastPathComponent()
    }

    return nil
}

func projectLabel(folder: String, git: GitInfo?) -> String {
    guard let git else {
        return URL(fileURLWithPath: folder).pathComponents.suffix(2).joined(separator: "/")
    }

    let rootName = (git.root as NSString).lastPathComponent
    let inside = folder.hasPrefix(git.root) ? String(folder.dropFirst(git.root.count)) : ""

    return rootName + inside
}

func isDevServer(folder: String?, executable: String, home: String) -> Bool {
    guard let folder, folder != "/", folder != home, appBundle(forExecutable: executable) == nil,
          !agentNames.contains((executable as NSString).lastPathComponent)
    else {
        return false
    }

    return folder.hasPrefix(home + "/") || folder.hasPrefix("/Volumes/") || folder.hasPrefix("/private/tmp/") || folder.hasPrefix("/tmp/")
}
