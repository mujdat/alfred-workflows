import Foundation

struct MenuItem {
    let title: String
    let shortcut: String
    let command: String
}

func actionMenuItems(for prompt: Prompt) -> [MenuItem] {
    var items = [
        MenuItem(title: "Paste", shortcut: "↵", command: "use-paste"),
        MenuItem(title: "Copy to Clipboard", shortcut: "⌘C", command: "use-copy"),
        MenuItem(title: "Edit…", shortcut: "⌘E", command: "edit"),
    ]

    if !variableNames(in: prompt.body).isEmpty {
        items.append(MenuItem(title: "Edit Variables…", shortcut: "⌘⇧E", command: "variables"))
    }

    items += [
        MenuItem(title: "Duplicate", shortcut: "⌘D", command: "duplicate"),
        MenuItem(title: "Open in Editor", shortcut: "⌘O", command: "open-file"),
        MenuItem(title: "New Prompt…", shortcut: "⌘N", command: "new"),
        MenuItem(title: "Delete…", shortcut: "⌥⌘⌫", command: "delete"),
    ]

    return items
}

private let actionRowHeight = 30
private let returnGlyph = "↵"

private let spokenKeys: [Character: String] = ["⌘": "Command", "⇧": "Shift", "⌥": "Option", "↵": "Return", "⌫": "Delete"]

private func spoken(_ shortcut: String) -> String {
    shortcut.map { spokenKeys[$0] ?? String($0) }.joined(separator: " ")
}

func actionPanelRow(_ item: MenuItem) -> JSON {
    [
        "uid": item.command,
        "name.text": item.title,
        "keys.text": item.shortcut.replacingOccurrences(of: returnGlyph, with: ""),
        "ret.hidden": !item.shortcut.contains(returnGlyph),
        "cell.accessibility": ["label": "\(item.title), \(spoken(item.shortcut))"],
    ]
}

let actionPanelId = "actions"

func actionPanel(for prompt: Prompt) -> JSON {
    let items = actionMenuItems(for: prompt)
    let runSelected = script(["menu-run", "{value:actions_list.selected.uid}", prompt.id])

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
                        ["type": "view", "layout": "stack", "constraints": ["grid": ["col": 2, "colweight": 1.0]]],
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
