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

enum UseMode: String {
    case copy
    case paste
}

func finish(_ mode: UseMode, _ emoji: String) -> JSON {
    ["finish": ["variables": ["em_action": mode.rawValue], "args": escapePlaceholders(emoji)]]
}

private let toneCellSize = 56
private let toneColumns = 6
let toneSheetId = "tones"

private func emojiCell(size: Int) -> JSON {
    [
        "height": size,
        "root": [
            "type": "view",
            "id": "cell",
            "layout": "stack",
            "cornerradius": 8,
            "border": ["width": 0, "colour": "clearColor"],
            "components": [["type": "label", "id": "emoji", "text": "", "textalign": "centre", "font": ["size": 30], "constraints": ["position": "centre"]]],
        ],
        "init": ["cell.border": ["width": 0, "colour": "clearColor"]],
        "selected": ["cell.border": ["width": 3, "colour": selectionColor]],
    ]
}

func toneSheet(_ emoji: IndexedEmoji, preferences: Preferences) -> JSON {
    let options = [emoji.emoji] + emoji.variants
    let rows = (options.count + toneColumns - 1) / toneColumns
    let pick = script(["tone-pick", emoji.emoji, "{value:tone_grid.selected.uid}", "copy"])
    let pickAndPaste = script(["tone-pick", emoji.emoji, "{value:tone_grid.selected.uid}", "paste"])
    let cells: [JSON] = options.map { ["uid": $0, "emoji.text": $0, "cell.accessibility": ["label": $0 == emoji.emoji ? "No skin tone" : $0]] }
    let grid: JSON = [
        "type": "dataview",
        "id": "tone_grid",
        "cols": min(options.count, toneColumns),
        "spacing": 4,
        "focus": true,
        "accessibility": ["label": "Skin tones for \(escapePlaceholders(emoji.english))"],
        "cell": emojiCell(size: toneCellSize),
        "data": ["type": "basic", "src": cells],
        "select": displayed(emoji, preferences: preferences),
        "events": [["triggers": "doubleclicked", "action": pick]],
    ]

    return sizedSheet(id: toneSheetId, width: min(options.count, toneColumns) * (toneCellSize + 6) + 40, height: rows * (toneCellSize + 4) + 90, content: [
        "type": "view",
        "layout": "border",
        "padding": 16,
        "spacing": 10,
        "shortcuts": [
            ["shortcut": "←", "action": ["type": "function", "src": "tone_grid", "args": "selectleft"]],
            ["shortcut": "→", "action": ["type": "function", "src": "tone_grid", "args": "selectright"]],
            ["shortcut": "↑", "action": ["type": "function", "src": "tone_grid", "args": "selectup"]],
            ["shortcut": "↓", "action": ["type": "function", "src": "tone_grid", "args": "selectdown"]],
            ["shortcut": "↩", "action": pick],
            ["shortcut": "⌥↩", "action": pickAndPaste],
        ],
        "components": [
            [
                "type": "label",
                "text": escapePlaceholders(emoji.english),
                "font": ["size": "large", "weight": "semibold"],
                "linebreak": "truncatetail",
                "constraints": ["region": "top"],
            ],
            grid.merging(["constraints": ["region": "centre"]]) { _, new in new },
            [
                "type": "label",
                "text": "↩ Copy and remember   ⌥↩ Paste and remember   ⎋ Cancel",
                "colour": "secondaryLabelColor",
                "font": ["size": "small"],
                "constraints": ["region": "bottom"],
            ],
        ],
    ])
}

struct MenuItem {
    let title: String
    let shortcut: String
    let command: String
}

func actionMenuItems(for emoji: IndexedEmoji, preferences: Preferences) -> [MenuItem] {
    var items = [MenuItem(title: "Copy", shortcut: "↵", command: "use-copy"), MenuItem(title: "Paste", shortcut: "⌥↵", command: "use-paste")]

    if emoji.hasTones {
        items.append(MenuItem(title: "Skin Tones…", shortcut: "⌘T", command: "tones"))
    }

    if preferences.toneChoices[emoji.emoji] != nil {
        items.append(MenuItem(title: "Use Default Tone", shortcut: "", command: "tone-reset"))
    }

    return items
}

private let actionRowHeight = 30
private let returnGlyph = "↵"
private let spokenKeys: [Character: String] = ["⌘": "Command", "⇧": "Shift", "⌥": "Option", "↵": "Return"]

private func spoken(_ shortcut: String) -> String {
    shortcut.map { spokenKeys[$0] ?? String($0) }.joined(separator: " ")
}

let actionPanelId = "actions"

func actionPanel(for emoji: IndexedEmoji, uid: String, preferences: Preferences) -> JSON {
    let items = actionMenuItems(for: emoji, preferences: preferences)
    let runSelected = script(["menu-run", "{value:actions_list.selected.uid}", uid])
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

    return sizedSheet(id: actionPanelId, width: 260, height: items.count * (actionRowHeight + 2) + 20, content: [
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
