import Foundation

func script(_ args: [String]) -> JSON {
    ["type": "script", "src": helper, "args": args]
}

private func title(_ text: String) -> JSON {
    ["type": "label", "text": escapePlaceholders(text), "font": ["size": "large", "weight": "semibold"], "linebreak": "truncatetail"]
}

private func caption(_ text: String) -> JSON {
    ["type": "label", "text": text, "colour": "secondaryLabelColor", "font": ["size": "small"]]
}

private func buttonRow(_ buttons: [JSON]) -> JSON {
    var components: [JSON] = [["type": "view", "layout": "stack", "constraints": ["grid": ["col": 0, "colweight": 1.0]]]]

    for (index, button) in buttons.enumerated() {
        var placed = button
        placed["constraints"] = ["grid": ["col": index + 1]]
        components.append(placed)
    }

    return ["type": "view", "layout": "flex", "rows": 1, "cols": buttons.count + 1, "spacing": 8, "constraints": ["region": "bottom"], "components": components]
}

private func headed(_ heading: String, _ subheading: String?, body: JSON, buttons: JSON) -> JSON {
    var header: [JSON] = [title(heading)]

    if let subheading {
        header.append(caption(subheading))
    }

    var centered = body
    centered["constraints"] = ((centered["constraints"] as? JSON) ?? [:]).merging(["region": "centre"]) { _, new in new }

    return [
        "type": "view",
        "layout": "border",
        "padding": 18,
        "spacing": 14,
        "components": [
            ["type": "view", "layout": "inline", "direction": "vertical", "spacing": 2, "constraints": ["region": "top"], "components": header],
            centered,
            buttons,
        ],
    ]
}

enum UseMode: String {
    case paste
    case copy
}

func finish(_ action: String, _ argument: String) -> JSON {
    ["finish": ["variables": ["tp_action": action], "args": escapePlaceholders(argument)]]
}

func closing(_ id: String, _ output: JSON) -> JSON {
    var result = output
    var sheet = output["sheet"] as? JSON ?? [:]
    sheet["close"] = id
    result["sheet"] = sheet

    return result
}

func pickerValue(_ raw: String) -> String {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? JSON,
          let value = object["value"] as? String
    else {
        return raw
    }

    return value
}

func fillValues(_ variables: [Variable], arguments: [String]) -> [String: String] {
    var values: [String: String] = [:]
    var index = 0

    while index + 1 < arguments.count {
        let name = arguments[index]
        let raw = arguments[index + 1]
        index += 2

        guard let variable = variables.first(where: { $0.name == name }) else {
            continue
        }

        let picked = variable.showsPicker ? pickerValue(raw) : raw
        let value = unescapePlaceholders(picked).trimmingCharacters(in: .whitespacesAndNewlines)

        if !value.isEmpty {
            values[name] = value
        }
    }

    return values
}

let fillSheetId = "fill"

func fillResult(_ prompt: Prompt, mode: UseMode, values: [String: String]) -> JSON {
    closing(fillSheetId, finish(mode.rawValue, fill(prompt.body, values: values)))
}
private let fieldWidth = 340

private func fieldId(_ index: Int) -> String { "var_\(index)" }

func valuePlaceholder(_ variable: Variable, index: Int) -> String {
    variable.showsPicker ? "{value:\(fieldId(index)).selected}" : "{value:\(fieldId(index)).text}"
}

private func control(_ variable: Variable, index: Int, runs action: JSON) -> (component: JSON, height: Int) {
    let label = escapePlaceholders(variable.displayLabel)
    let accessibility: JSON = ["label": label]

    switch variable.type {
    case .choice where variable.showsPicker:
        let selected = variable.options.contains(variable.defaultValue) ? variable.defaultValue : variable.options[0]

        return ([
            "type": "picker",
            "id": fieldId(index),
            "items": variable.options.map { ["text": escapePlaceholders($0), "value": escapePlaceholders($0)] },
            "selected": escapePlaceholders(selected),
            "accessibility": accessibility,
            "constraints": ["size": ["width": fieldWidth]],
        ], 26)
    case .multiline:
        return ([
            "type": "textarea",
            "id": fieldId(index),
            "text": escapePlaceholders(variable.defaultValue),
            "editable": true,
            "bordertype": "none",
            "background": "quaternarySystemFillColor",
            "textinsets": 6,
            "cornerradius": 6,
            "accessibility": accessibility,
            "constraints": ["size": ["width": fieldWidth, "height": 84]],
        ], 84)
    default:
        return ([
            "type": "textfield",
            "id": fieldId(index),
            "text": escapePlaceholders(variable.defaultValue),
            "placeholder": label,
            "accessibility": accessibility,
            "events": [["triggers": "actioned", "action": action]],
            "constraints": ["size": ["width": fieldWidth]],
        ], 24)
    }
}

func fillSheet(_ prompt: Prompt, variables: [Variable]) -> JSON {
    let values = variables.enumerated().flatMap { [$0.element.name, valuePlaceholder($0.element, index: $0.offset)] }
    let paste = script(["fill-run", prompt.id, UseMode.paste.rawValue] + values)
    let copy = script(["fill-run", prompt.id, UseMode.copy.rawValue] + values)

    var rows: [JSON] = []
    var height = 0

    for (index, variable) in variables.enumerated() {
        var (input, inputHeight) = control(variable, index: index, runs: copy)

        if index == 0 {
            input["focus"] = true
        }

        rows.append(["type": "label", "text": escapePlaceholders(variable.displayLabel), "textalign": "right", "colour": "secondaryLabelColor"])
        rows.append(input)
        height += inputHeight + 10
    }

    let buttons = buttonRow([
        sheetButton("Cancel", action: closeSheet(fillSheetId)),
        sheetButton("Paste", shortcut: "⌥⌘↩", action: paste),
        sheetButton("Copy", shortcut: "⌘↩", prominent: true, action: copy),
    ])

    let form: JSON = ["type": "view", "layout": "form", "spacing": 10, "components": rows]

    return sizedSheet(id: fillSheetId, width: 520, height: height + 120, content: headed(prompt.title, "Fill in the variables", body: form, buttons: buttons))
}

private let chipSlots = 8

func chipUpdates(_ names: [String]) -> JSON {
    var ids: JSON = [
        "chips_caption": ["text": names.isEmpty ? escapePlaceholders("No variables yet. Write {name} to add one.") : "Variables"],
        "chips_more": ["text": "+\(max(names.count - chipSlots, 0))", "hidden": names.count <= chipSlots],
    ]

    for slot in 0..<chipSlots {
        let name = slot < names.count ? names[slot] : nil
        let colors = shades(forName: name ?? "")
        ids["chip_\(slot)"] = ["hidden": name == nil, "background": colors.tile]
        ids["chip_\(slot)_text"] = ["text": name.map { escapePlaceholders("{\($0)}") } ?? "", "colour": colors.glyph]
    }

    return ids
}

private func chipRow(_ names: [String]) -> JSON {
    var components: [JSON] = [
        ["type": "label", "id": "chips_caption", "text": "", "colour": "secondaryLabelColor", "font": ["size": "small"], "constraints": ["position": "centre"]],
    ]

    for slot in 0..<chipSlots {
        components.append([
            "type": "view",
            "id": "chip_\(slot)",
            "layout": "stack",
            "padding": 3,
            "cornerradius": 5,
            "components": [["type": "label", "id": "chip_\(slot)_text", "text": "", "font": ["size": "small", "monospaced": true]]],
        ])
    }

    components.append(["type": "label", "id": "chips_more", "text": "", "colour": "secondaryLabelColor", "font": ["size": "small"], "constraints": ["position": "centre"]])

    let row: JSON = [
        "type": "view",
        "id": "editor_variables",
        "layout": "inline",
        "spacing": 6,
        "accessibility": ["label": "Variables in this prompt"],
        "constraints": ["region": "bottom", "position": "left"],
        "components": components,
    ]

    return applyChipUpdates(chipUpdates(names), to: row)
}

private func applyChipUpdates(_ ids: JSON, to node: JSON) -> JSON {
    var component = node

    if let id = component["id"] as? String, let props = ids[id] as? JSON {
        component.merge(props) { _, new in new }
    }

    if let children = component["components"] as? [JSON] {
        component["components"] = children.map { applyChipUpdates(ids, to: $0) }
    }

    return component
}

let editorSheetId = "editor"

func editorSheet(_ prompt: Prompt?) -> JSON {
    let isNew = prompt == nil
    let save = script(["editor-save", prompt?.id ?? "", "{value:editor_title.text}", "{value:editor_tags.text}", "{value:editor_body.text}"])

    let fields: JSON = [
        "type": "view",
        "layout": "border",
        "spacing": 10,
        "components": [
            [
                "type": "view",
                "layout": "form",
                "spacing": 8,
                "constraints": ["region": "top"],
                "components": [
                    ["type": "label", "text": "Title", "textalign": "right", "colour": "secondaryLabelColor"],
                    [
                        "type": "textfield",
                        "id": "editor_title",
                        "text": escapePlaceholders(prompt?.title ?? ""),
                        "placeholder": "Review PR",
                        "focus": true,
                        "accessibility": ["label": "Title"],
                        "constraints": ["size": ["width": 520]],
                    ],
                    ["type": "label", "text": "Tags", "textalign": "right", "colour": "secondaryLabelColor"],
                    [
                        "type": "textfield",
                        "id": "editor_tags",
                        "text": escapePlaceholders(prompt?.tags.joined(separator: ", ") ?? ""),
                        "placeholder": "review, github",
                        "accessibility": ["label": "Tags, separated by commas"],
                        "constraints": ["size": ["width": 520]],
                    ],
                ],
            ],
            [
                "type": "textarea",
                "id": "editor_body",
                "text": escapePlaceholders(prompt?.body ?? ""),
                "editable": true,
                "bordertype": "none",
                "background": "quaternarySystemFillColor",
                "textinsets": 10,
                "cornerradius": 8,
                "accessibility": ["label": "Prompt text"],
                "events": [["triggers": "changed", "action": script(["editor-variables", "{value:editor_body.text}"])]],
                "constraints": ["region": "centre"],
            ],
            chipRow(variableNames(in: prompt?.body ?? "")),
        ],
    ]

    let buttons = buttonRow(
        [sheetButton("Cancel", action: closeSheet(editorSheetId)), sheetButton("Save", shortcut: "⌘↩", prominent: true, action: save)]
    )

    return sizedSheet(id: editorSheetId, width: 640, height: 440, content: headed(isNew ? "New Prompt" : "Edit Prompt", nil, body: fields, buttons: buttons))
}

let variablesSheetId = "variables"

private let typeItems: [JSON] = VariableType.allCases.map { ["text": $0.label, "value": $0.rawValue] }

func variablesSheet(_ prompt: Prompt, variables: [Variable]) -> JSON {
    var components: [JSON] = []
    let headers = ["Variable", "Type", "Label", "Default", "Options (Choice)"]

    for (col, header) in headers.enumerated() {
        components.append(["type": "label", "text": header, "colour": "secondaryLabelColor", "font": ["size": "small", "weight": "medium"], "constraints": ["grid": ["col": col, "row": 0]]])
    }

    var arguments = ["variables-save", prompt.id]

    for (index, variable) in variables.enumerated() {
        let row = index + 1
        let name = escapePlaceholders(variable.name)
        let field = { (id: String, col: Int, text: String, placeholder: String, label: String) -> JSON in
            [
                "type": "textfield",
                "id": "\(id)_\(index)",
                "text": escapePlaceholders(text),
                "placeholder": placeholder,
                "accessibility": ["label": "\(label) of \(name)"],
                "constraints": ["grid": ["col": col, "row": row, "colweight": 1.0]],
            ]
        }

        components.append(["type": "label", "text": escapePlaceholders("{\(variable.name)}"), "font": ["monospaced": true], "constraints": ["grid": ["col": 0, "row": row]]])
        components.append([
            "type": "picker",
            "id": "type_\(index)",
            "items": typeItems,
            "selected": variable.type.rawValue,
            "accessibility": ["label": "Type of \(name)"],
            "constraints": ["grid": ["col": 1, "row": row]],
        ])
        components.append(field("label", 2, variable.label, humanized(variable.name), "Label"))
        components.append(field("default", 3, variable.defaultValue, "None", "Default"))
        components.append(field("options", 4, formatOptions(variable.options), "a, b, c", "Options"))

        arguments += [variable.name, "{value:type_\(index).selected}", "{value:label_\(index).text}", "{value:default_\(index).text}", "{value:options_\(index).text}"]
    }

    let grid: JSON = ["type": "view", "layout": "flex", "rows": variables.count + 1, "cols": headers.count, "spacing": 8, "components": components]
    let buttons = buttonRow([
        sheetButton("Cancel", action: closeSheet(variablesSheetId)),
        sheetButton("Save", shortcut: "⌘↩", prominent: true, action: script(arguments)),
    ])

    return sizedSheet(
        id: variablesSheetId,
        width: 720,
        height: 150 + variables.count * 34,
        content: headed("Variables", escapePlaceholders(prompt.title), body: grid, buttons: buttons)
    )
}

let deleteSheetId = "delete"

func deleteSheet(_ prompt: Prompt) -> JSON {
    let buttons = buttonRow([
        sheetButton("Cancel", action: closeSheet(deleteSheetId)),
        sheetButton("Move to Trash", shortcut: "↩", prominent: true, action: script(["delete-confirm", prompt.id])),
    ])

    return sizedSheet(
        id: deleteSheetId,
        width: 400,
        height: 130,
        content: headed("Delete “\(prompt.title)”?", "\(prompt.id).md goes to the Trash.", body: ["type": "view", "layout": "stack"], buttons: buttons)
    )
}
