import Foundation

func script(_ args: [String]) -> JSON {
    ["type": "script", "src": helper, "args": args]
}

func closing(_ id: String, _ output: JSON) -> JSON {
    var result = output
    var sheet = output["sheet"] as? JSON ?? [:]
    sheet["close"] = id
    result["sheet"] = sheet

    return result
}

func finish(_ action: String, _ text: String) -> JSON {
    ["finish": ["variables": ["pk_action": action], "args": escapePlaceholders(text)]]
}

let confirmSheetId = "confirm"

func confirmSheet(title: String, detail: String, actions: [(label: String, command: [String])]) -> JSON {
    var buttons: [JSON] = [sheetButton("Cancel", action: closeSheet(confirmSheetId))]

    for (index, action) in actions.enumerated().reversed() {
        buttons.append(sheetButton(action.label, shortcut: index == 0 ? "↩" : "⌘↩", prominent: index == 0, action: script(action.command)))
    }

    var row: [JSON] = [["type": "view", "layout": "stack", "constraints": ["grid": ["col": 0, "colweight": 1.0]]]]

    for (index, button) in buttons.enumerated() {
        var placed = button
        placed["constraints"] = ["grid": ["col": index + 1]]
        row.append(placed)
    }

    return sizedSheet(id: confirmSheetId, width: 440, height: 170, content: [
        "type": "view",
        "layout": "border",
        "padding": 18,
        "spacing": 12,
        "components": [
            ["type": "label", "text": escapePlaceholders(title), "font": ["size": "large", "weight": "semibold"], "linebreak": "truncatetail", "constraints": ["region": "top"]],
            ["type": "label", "text": escapePlaceholders(detail), "linebreak": "wordwrap", "colour": "secondaryLabelColor", "constraints": ["region": "centre"]],
            ["type": "view", "layout": "flex", "rows": 1, "cols": row.count, "spacing": 8, "constraints": ["region": "bottom"], "components": row],
        ],
    ])
}

struct MenuItem {
    let title: String
    let shortcut: String
    let command: String
}

func actionMenuItems(for row: Row) -> [MenuItem] {
    if row.listener != nil {
        var items = [
            MenuItem(title: "Free Port", shortcut: "↵", command: "free"),
            MenuItem(title: "Force Free Port", shortcut: "⌘↵", command: "force"),
            MenuItem(title: "Open in Browser", shortcut: "⌘O", command: "open-url"),
        ]

        if row.folder != nil {
            items.append(MenuItem(title: "Reveal Folder in Finder", shortcut: "", command: "open-folder"))
            items.append(MenuItem(title: "Open Folder in Rex", shortcut: "", command: "open-rex"))
        }

        items.append(MenuItem(title: "Copy URL", shortcut: "⌘C", command: "copy-url"))
        items.append(MenuItem(title: "Copy PID", shortcut: "", command: "copy-pid"))

        return items
    }

    var items = [MenuItem(title: "Quit", shortcut: "↵", command: "quit"), MenuItem(title: "Force Quit", shortcut: "⌘↵", command: "force")]

    if row.bundle != nil {
        items.append(MenuItem(title: "Restart App", shortcut: "⌘⇧R", command: "restart"))
    }

    items.append(MenuItem(title: "Copy PID", shortcut: "⌘C", command: "copy-pid"))
    items.append(MenuItem(title: "Copy Command", shortcut: "", command: "copy-command"))

    return items
}

private let actionRowHeight = 30
private let returnGlyph = "↵"
private let spokenKeys: [Character: String] = ["⌘": "Command", "⇧": "Shift", "⌥": "Option", "↵": "Return"]

private func spoken(_ shortcut: String) -> String {
    shortcut.map { spokenKeys[$0] ?? String($0) }.joined(separator: " ")
}

let actionPanelId = "actions"

func actionPanel(for row: Row) -> JSON {
    let items = actionMenuItems(for: row)
    let runSelected = script(["menu-run", "{value:actions_list.selected.uid}", row.id])
    let rows: [JSON] = items.map { item in
        [
            "uid": item.command,
            "name.text": item.title,
            "keys.text": item.shortcut.replacingOccurrences(of: returnGlyph, with: ""),
            "ret.hidden": !item.shortcut.contains(returnGlyph),
            "cell.accessibility": ["label": item.shortcut.isEmpty ? item.title : "\(item.title), \(spoken(item.shortcut))"],
        ]
    }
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
                "data": ["type": "basic", "src": rows],
                "select": items.first?.command ?? "",
                "events": [["triggers": "doubleclicked", "action": runSelected]],
            ],
        ],
    ])
}
