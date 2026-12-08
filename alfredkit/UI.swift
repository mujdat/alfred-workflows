import Foundation

typealias JSON = [String: Any]

func emit(_ output: JSON) {
    guard let data = try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]) else {
        return
    }

    FileHandle.standardOutput.write(data)
}

func lockSession(_ url: URL) {
    let descriptor = open(url.path, O_CREAT | O_RDWR, 0o644)

    if descriptor >= 0 {
        flock(descriptor, LOCK_EX)
    }
}

func applyUpdate(_ ids: JSON, to node: Any) -> Any {
    if let list = node as? [Any] {
        return list.map { applyUpdate(ids, to: $0) }
    }

    guard var component = node as? JSON else {
        return node
    }

    for (key, value) in component {
        component[key] = applyUpdate(ids, to: value)
    }

    guard let id = component["id"] as? String, let props = ids[id] as? JSON else {
        return component
    }

    for (key, value) in props {
        if let existing = component[key] as? JSON, let update = value as? JSON {
            component[key] = existing.merging(update) { _, new in new }
        } else {
            component[key] = value
        }
    }

    return component
}

func bakeComponents(_ ids: JSON, templates: [String: Data?]) -> [String: Data]? {
    var baked: [String: Data] = [:]

    for (name, template) in templates {
        guard let template,
              let parsed = try? JSONSerialization.jsonObject(with: template),
              let data = try? JSONSerialization.data(withJSONObject: applyUpdate(ids, to: parsed))
        else {
            return nil
        }

        baked[name] = data
    }

    return baked
}

func writeBakedScreen(_ ids: JSON, components: [String], templates: URL, cache: URL, meta: Data?, metaFile: URL) {
    var templateData: [String: Data?] = [:]

    for name in components {
        templateData[name] = try? Data(contentsOf: templates.appending(path: "\(name).json"))
    }

    do {
        guard let baked = bakeComponents(ids, templates: templateData), let meta else {
            throw CocoaError(.fileReadCorruptFile)
        }

        for (name, data) in baked {
            try data.write(to: cache.appending(path: "\(name).json"), options: .atomic)
        }

        try meta.write(to: metaFile, options: .atomic)
    } catch {
        try? FileManager.default.removeItem(at: metaFile)
        FileHandle.standardError.write(Data("Couldn't bake the first screen: \(error)\n".utf8))
    }
}

func sizedSheet(id: String, width: Int, height: Int, content: JSON) -> JSON {
    var sized = content
    var constraints = sized["constraints"] as? JSON ?? [:]
    constraints["size"] = ["width": width, "height": height]
    sized["constraints"] = constraints

    return ["sheet": ["id": id, "closeonescape": true, "root": ["type": "view", "layout": "stack", "components": [sized]]]]
}

func sheetButton(_ text: String, shortcut: String? = nil, prominent: Bool = false, action: JSON) -> JSON {
    var button: JSON = ["type": "button", "text": text, "bordershape": "capsule", "effect": "glass", "events": [["triggers": "actioned", "action": action]]]

    if let shortcut {
        button["shortcut"] = shortcut
    }

    if prominent {
        button["contenttintcolour"] = "controlAccentColor"
    }

    return button
}

func closeSheet(_ id: String) -> JSON {
    ["type": "json", "src": ["sheet": ["close": id]]]
}

func notice(_ text: String) -> JSON {
    sizedSheet(id: "notice", width: 380, height: 120, content: [
        "type": "view",
        "layout": "border",
        "padding": 16,
        "spacing": 12,
        "components": [
            [
                "type": "imageview",
                "image": ["type": "symbol", "src": "exclamationmark.circle"],
                "contenttintcolour": "secondaryLabelColor",
                "accessibility": ["label": "Notice"],
                "constraints": ["region": "left", "size": ["width": 28, "height": 28], "position": "top"],
            ],
            ["type": "label", "text": escapePlaceholders(text), "linebreak": "wordwrap", "constraints": ["region": "centre"]],
            [
                "type": "view",
                "layout": "inline",
                "constraints": ["region": "bottom", "position": "right"],
                "components": [sheetButton("OK", shortcut: "↩", action: closeSheet("notice"))],
            ],
        ],
    ])
}
