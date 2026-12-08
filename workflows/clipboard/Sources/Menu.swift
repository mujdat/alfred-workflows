import Foundation

struct MenuItem {
    let title: String
    let shortcut: String
    let command: String
}

private let finishingActions = ["paste", "copy", "quicklook"]

func finishingAction(_ command: String) -> String? {
    finishingActions.contains(command) ? command : nil
}

func actionMenuItems(for entry: Entry, queueCount: Int) -> [MenuItem] {
    var items = [
        MenuItem(title: "Paste", shortcut: "↵", command: "paste"),
        MenuItem(title: "Copy to Clipboard", shortcut: "⌘C", command: "copy"),
    ]

    if QueueItem(from: entry) != nil {
        items.append(MenuItem(title: "Add to Queue", shortcut: "⌘↵", command: "queue-add"))
    }

    if entry.isTextual {
        items.append(MenuItem(title: "Edit…", shortcut: "⌘E", command: "edit"))

        if entry.isSecret {
            items.append(MenuItem(title: "Reveal / Hide", shortcut: "⌘⇧R", command: "reveal"))
        } else {
            items.append(MenuItem(title: entry.isPinned ? "Unpin" : "Pin", shortcut: "⌘⇧P", command: "pin"))
        }

        if entry.kind == .link {
            items.append(MenuItem(title: "Clean Link", shortcut: "⌘⇧L", command: "clean-link"))
        }

        if entry.text.contains("\n") {
            items.append(MenuItem(title: "Join Wrapped Lines", shortcut: "⌘⇧J", command: "join-lines"))
        }

        if entry.isEdited {
            items.append(MenuItem(title: "Revert Edit", shortcut: "⌘R", command: "revert"))
        }
    }

    if entry.kind == .image {
        items.append(MenuItem(title: "Extract Text", shortcut: "⌘⇧T", command: "ocr"))
    }

    let canQuickLook = entry.kind == .image || entry.filePaths.contains { FileManager.default.fileExists(atPath: $0) }

    if canQuickLook {
        items.append(MenuItem(title: "Quick Look", shortcut: "⌘Y", command: "quicklook"))
    }

    if queueCount > 0 {
        items.append(MenuItem(title: "Clear Queue", shortcut: "", command: "queue-clear"))
        items.append(MenuItem(title: "Show Queue (\(queueCount))", shortcut: "⌘U", command: "queue-toggle"))
    }

    return items
}

private let actionRowHeight = 30
private let returnGlyph = "↵"

private let spokenKeys: [Character: String] = ["⌘": "Command", "⇧": "Shift", "⌥": "Option", "↵": "Return"]

private func spoken(_ shortcut: String) -> String {
    shortcut.map { spokenKeys[$0] ?? String($0) }.joined(separator: " ")
}

func actionPanelRow(_ item: MenuItem) -> JSON {
    [
        "uid": item.command,
        "name.text": item.title,
        "keys.text": item.shortcut.replacingOccurrences(of: returnGlyph, with: ""),
        "ret.hidden": !item.shortcut.contains(returnGlyph),
        "cell.accessibility": ["label": item.shortcut.isEmpty ? item.title : "\(item.title), \(spoken(item.shortcut))"],
    ]
}

let actionPanelId = "actions"

func actionPanel(for entry: Entry, queueCount: Int) -> JSON {
    let items = actionMenuItems(for: entry, queueCount: queueCount)
    let runSelected: JSON = ["type": "script", "src": helper, "args": ["menu-run", "{value:actions_list.selected.uid}", entry.uid]]

    let cell: JSON = [
        "height": actionRowHeight,
        "root": [
            "type": "view",
            "id": "cell",
            "layout": "flex",
            "rows": 1,
            "cols": 2,
            "padding": 6,
            "spacing": 10,
            "cornerradius": 8,
            "components": [
                [
                    "type": "view",
                    "layout": "flex",
                    "rows": 1,
                    "cols": 3,
                    "spacing": 1,
                    "constraints": ["grid": ["col": 0], "size": ["width": 52]],
                    "components": [
                        ["type": "label", "id": "keys", "text": "", "colour": "secondaryLabelColor", "constraints": ["grid": ["col": 0], "position": "left"]],
                        [
                            "type": "imageview",
                            "id": "ret",
                            "image": ["type": "symbol", "src": "return"],
                            "contenttintcolour": "secondaryLabelColor",
                            "constraints": ["grid": ["col": 1], "size": ["width": 12, "height": 12], "position": "left"],
                        ],
                        ["type": "view", "constraints": ["grid": ["col": 2, "colweight": 1.0]]],
                    ],
                ],
                ["type": "label", "id": "name", "text": "", "constraints": ["grid": ["col": 1, "colweight": 1.0], "position": "left"]],
            ],
        ],
        "init": ["cell.background": NSNull(), "name.colour": "labelColor", "keys.colour": "secondaryLabelColor", "ret.contenttintcolour": "secondaryLabelColor"],
        "selected": [
            "cell.background": "alfredSelectedResultBackgroundColor",
            "name.colour": "alfredSelectedResultTextColor",
            "keys.colour": "alfredSelectedResultTextColor",
            "ret.contenttintcolour": "alfredSelectedResultTextColor",
        ],
    ]

    return sizedSheet(id: actionPanelId, width: 280, height: items.count * (actionRowHeight + 2) + 20, content: [
        "type": "view",
        "layout": "stack",
        "padding": 10,
        "shortcuts": [
            ["shortcut": "↓", "action": ["type": "function", "src": "actions_list", "args": "selectnext"]],
            ["shortcut": "↑", "action": ["type": "function", "src": "actions_list", "args": "selectprevious"]],
            ["shortcut": "↩", "action": runSelected],
        ],
        "components": [
            [
                "type": "dataview",
                "id": "actions_list",
                "focus": true,
                "spacing": 2,
                "accessibility": ["label": "Actions"],
                "cell": cell,
                "data": ["type": "basic", "src": items.map(actionPanelRow)],
                "select": items.first?.command ?? "",
                "events": [["triggers": "doubleclicked", "action": runSelected]],
            ],
        ],
    ])
}
