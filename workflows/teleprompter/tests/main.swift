import Foundation

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected {
        print("ok    \(name)")
        return
    }

    failures += 1
    print("FAIL  \(name)\n      expected: \(expected)\n      actual:   \(actual)")
}

let home = URL(fileURLWithPath: "/Users/someone")
let data = URL(fileURLWithPath: "/Users/someone/Library/Application Support/Alfred/Workflow Data/dev.mujdat.teleprompter")
expect(promptsFolder(setting: nil, home: home, data: data).path, data.path + "/prompts", "keeps prompts in Workflow Data without a setting")
expect(promptsFolder(setting: "  ", home: home, data: data).path, data.path + "/prompts", "treats a blank setting as no setting")
expect(promptsFolder(setting: "~/Notes/Prompts", home: home, data: data).path, "/Users/someone/Notes/Prompts", "expands ~ in the setting")
expect(promptsFolder(setting: "/Volumes/Shared/Prompts/", home: home, data: data).path, "/Volumes/Shared/Prompts", "takes an absolute folder as it is")
expect(promptsFolder(setting: "Prompts", home: home, data: data).path, "/Users/someone/Prompts", "reads a relative folder from the home folder")

let seedRoot = FileManager.default.temporaryDirectory.appending(path: "teleprompter-seed-\(UUID().uuidString)")
let samples = seedRoot.appending(path: "samples")
try? FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
try? "sample".write(to: samples.appending(path: "a.md"), atomically: true, encoding: .utf8)
try? "not a prompt".write(to: samples.appending(path: "notes.txt"), atomically: true, encoding: .utf8)
let fresh = seedRoot.appending(path: "fresh")
seedPrompts(folder: fresh, samples: samples)
expect((try? FileManager.default.contentsOfDirectory(atPath: fresh.path))?.sorted() ?? [], ["a.md"], "copies the sample prompts into a new folder")
let existing = seedRoot.appending(path: "existing")
try? FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
seedPrompts(folder: existing, samples: samples)
expect((try? FileManager.default.contentsOfDirectory(atPath: existing.path)) ?? ["?"], [], "leaves an existing folder alone, even an empty one")
try? FileManager.default.removeItem(at: seedRoot)

expect(variableNames(in: "Review PR {pr_id} according to my review and testing standards."), ["pr_id"], "finds a variable")
expect(variableNames(in: "{a} then {b} then {a}"), ["a", "b"], "lists each variable once, in order of first use")
expect(variableNames(in: "Keep {{literal}} and {real}"), ["real"], "skips {{escaped}} names")
expect(variableNames(in: "function f() { return x }"), [], "ignores braces that aren't a single name")
expect(variableNames(in: "{1abc} {with space}"), [], "ignores names that start with a digit or contain spaces")

expect(
    fill("Review PR {pr_id} according to my review and testing standards.", values: ["pr_id": "4711"]),
    "Review PR 4711 according to my review and testing standards.",
    "fills a variable"
)
expect(fill("{a}-{a}", values: ["a": "x"]), "x-x", "fills every occurrence")
expect(fill("Use {{name}} for {name}", values: ["name": "Ada"]), "Use {name} for Ada", "turns {{name}} into a literal {name}")
expect(fill("Hi {missing}", values: [:]), "Hi {missing}", "leaves a variable without a value visible")
expect(fill("Value: {v}", values: ["v": "{other}"]), "Value: {other}", "doesn't substitute inside filled values")

expect(humanized("pr_id"), "Pr id", "humanizes a snake_case name")

let reviewFile = """
---
title: Review PR
tags: [review, github]
variables:
  - name: pr_id
    label: PR number
  - name: depth
    type: choice
    options: [quick, "thorough, with tests"]
    default: quick
---

Review PR {pr_id} ({depth}).
"""

let review = parsePrompt(id: "review-pr", text: reviewFile)
expect(review.title, "Review PR", "reads the title")
expect(review.tags, ["review", "github"], "reads tags as a flow list")
expect(review.body, "Review PR {pr_id} ({depth}).", "reads the body without the blank line after the frontmatter")
expect(review.variables.map(\.name), ["pr_id", "depth"], "reads every variable")
expect(review.variables.first?.label, "PR number", "reads a variable label")
expect(review.variables.last?.type, .choice, "reads a variable type")
expect(review.variables.last?.options, ["quick", "thorough, with tests"], "keeps commas inside quoted options")
expect(review.variables.last?.defaultValue, "quick", "reads a default value")

expect(serialize(review), reviewFile + "\n", "writes the same file it read")

let plain = parsePrompt(id: "standup-notes", text: "Summarize {notes}\n")
expect(plain.title, "Standup notes", "takes the title from the file name when there's no frontmatter")
expect(plain.body, "Summarize {notes}", "uses the whole file as the body when there's no frontmatter")

expect(
    serialize(Prompt(id: "x", title: "2026", body: "Hi")),
    "---\ntitle: \"2026\"\n---\n\nHi\n",
    "quotes a title YAML would read as a number"
)
expect(
    serialize(Prompt(id: "x", title: "Fix: login #12", body: "Hi")),
    "---\ntitle: \"Fix: login #12\"\n---\n\nHi\n",
    "quotes a title containing ': ' or '#'"
)
expect(parsePrompt(id: "x", text: serialize(Prompt(id: "x", title: "Say \"hi\"", body: "b"))).title, "Say \"hi\"", "round-trips quotes in a title")

let stale = Prompt(id: "x", title: "T", variables: [Variable(name: "gone", type: .multiline)], body: "No variables left")
expect(serialize(stale), "---\ntitle: T\n---\n\nNo variables left\n", "drops settings of variables the body no longer uses")

let unconfigured = Prompt(id: "x", title: "T", variables: [Variable(name: "a")], body: "{a}")
expect(serialize(unconfigured), "---\ntitle: T\n---\n\n{a}\n", "omits variables without settings")

expect(effectiveVariables(Prompt(id: "x", title: "T", variables: [Variable(name: "b", type: .multiline)], body: "{a} {b}")),
       [Variable(name: "a"), Variable(name: "b", type: .multiline)],
       "pairs body variables with their saved settings")

expect(parseTags("review, #github,, review "), ["review", "github"], "parses comma-separated tags, drops '#', empties and duplicates")
expect(parseOptions(" quick , thorough ,"), ["quick", "thorough"], "parses comma-separated options")

expect(slug("Review PR (strict)", taken: []), "review-pr-strict", "slugs a title")
expect(slug("Überprüfe Straße", taken: []), "uberprufe-strasse", "folds diacritics and ß in slugs")
expect(slug("Review PR", taken: ["review-pr", "review-pr-2"]), "review-pr-3", "appends a counter to a taken slug")
expect(slug("!!!", taken: []), "prompt", "falls back to 'prompt' when nothing is left")

let searchable = Prompt(id: "x", title: "Review PR", tags: ["github"], body: "Prüfe den Code")
expect(matches(searchable, query: "pr review"), true, "matches all words in any order")
expect(matches(searchable, query: "GITHUB"), true, "matches tags, ignoring case")
expect(matches(searchable, query: "prufe"), true, "matches the body, ignoring diacritics")
expect(matches(searchable, query: "review deploy"), false, "requires every word")

func component(_ id: String, in node: Any) -> JSON? {
    if let object = node as? JSON {
        if object["id"] as? String == id {
            return object
        }

        for value in object.values {
            if let found = component(id, in: value) {
                return found
            }
        }
    }

    if let list = node as? [Any] {
        for value in list {
            if let found = component(id, in: value) {
                return found
            }
        }
    }

    return nil
}

func returnAction(_ field: JSON?) -> [String] {
    let events = field?["events"] as? [JSON] ?? []
    let action = events.first { $0["triggers"] as? String == "actioned" }?["action"] as? JSON

    return action?["args"] as? [String] ?? []
}

let prSheet = fillSheet(review, variables: [Variable(name: "pr_id")])
expect(returnAction(component("var_0", in: prSheet)), ["fill-run", "review-pr", "copy", "pr_id", "{value:var_0.text}"], "↩ in a fill-in field copies, sending each value with its variable name")

let filled = fillResult(review, mode: .copy, values: ["pr_id": "123", "depth": "quick"])
expect((filled["sheet"] as? JSON)?["close"] as? String, "fill", "closes the fill-in form along with the finish, so the window closes")
expect((filled["finish"] as? JSON)?["args"] as? String, "Review PR 123 (quick).", "finishes with the filled-in prompt")

expect(previewMarkdown("Review PR {pr_id} now."), "Review PR `{pr_id}` now.", "shows a variable as inline code")
expect(previewMarkdown("Line one\nLine two"), "Line one  \nLine two", "keeps single line breaks")
expect(previewMarkdown("A\n\nB"), "A  \n  \nB", "keeps blank lines between paragraphs")
expect(previewMarkdown("Keep {{name}} literal"), "Keep {{name}} literal", "leaves {{escaped}} names alone")
expect(previewMarkdown("Run `make {target}` then {next}"), "Run `make {target}` then `{next}`", "leaves variables inside inline code as they are")
expect(previewMarkdown("```\nf({x})\n```\n{y}"), "```\nf({x})\n```  \n`{y}`", "leaves variables inside a code block as they are")
func chip(_ ids: JSON, _ id: String) -> JSON { ids[id] as? JSON ?? [:] }

let oneChip = chipUpdates(["pr_id"])
expect(chip(oneChip, "chip_0_text")["text"] as? String, "{pr_id}", "shows the first variable in the first chip")
expect(chip(oneChip, "chip_0")["hidden"] as? Bool, false, "shows a used chip")
expect(chip(oneChip, "chip_1")["hidden"] as? Bool, true, "hides unused chips")
expect(chip(oneChip, "chips_caption")["text"] as? String, "Variables", "labels the chip row")
expect(chip(oneChip, "chips_more")["hidden"] as? Bool, true, "hides the overflow count when every variable fits")
let shifted = chipUpdates(["a", "pr_id"])
expect(chip(shifted, "chip_1")["background"] as? String, chip(oneChip, "chip_0")["background"] as? String, "keeps a variable's chip colour wherever it sits")
expect(chip(oneChip, "chip_0")["background"] as? String == nil, false, "gives a chip a colour")

let noChips = chipUpdates([])
expect(chip(noChips, "chips_caption")["text"] as? String, "No variables yet. Write {\u{2060}name} to add one.", "explains how to add a variable when there are none")
expect(chip(noChips, "chip_0")["hidden"] as? Bool, true, "shows no chips without variables")

let manyChips = chipUpdates(["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"])
expect(chip(manyChips, "chip_7")["hidden"] as? Bool, false, "fills all eight chips")
expect(chip(manyChips, "chips_more")["text"] as? String, "+2", "counts variables beyond the eighth chip")
expect(chip(manyChips, "chips_more")["hidden"] as? Bool, false, "shows the overflow count")

expect(isValidPromptId("review-pr"), true, "accepts a slug as prompt id")
expect(isValidPromptId("My Notes"), true, "accepts a hand-named file's id")
expect(isValidPromptId("../README"), false, "rejects an id that leaves the prompts folder")
expect(isValidPromptId("sub/prompt"), false, "rejects an id with a path separator")
expect(isValidPromptId(".hidden"), false, "rejects a hidden-file id")
expect(isValidPromptId(""), false, "rejects an empty id")

expect(slug("Notes", taken: ["Notes"]), "notes-2", "treats a name taken in another case as taken, since APFS ignores case")

let handNamed = Prompt(id: "Notes", title: "Notes", body: "b")
expect(fileId(forTitle: "notes", existing: handNamed, ids: ["Notes"]), "Notes", "keeps the file when a new title only changes case")
expect(fileId(forTitle: "Notes", existing: nil, ids: ["Notes"]), "notes-2", "doesn't overwrite a file whose name differs only in case")
expect(fileId(forTitle: "Deploy", existing: review, ids: ["review-pr", "deploy"]), "deploy-2", "renames to a free name instead of overwriting another prompt")
expect(fileId(forTitle: "Review PR", existing: review, ids: ["review-pr"]), "review-pr", "keeps the file name when the title is unchanged")

let commaOptions = ["quick", "thorough, with tests", "say \"hi\""]
expect(parseOptions(formatOptions(commaOptions)), commaOptions, "round-trips options containing commas and quotes through the Variables sheet")
expect(formatOptions(["quick", "thorough"]), "quick, thorough", "shows plain options without quotes")

let pair = [Variable(name: "a"), Variable(name: "b")]
expect(fillValues(pair, arguments: ["b", "2", "a", "1"]), ["a": "1", "b": "2"], "maps fill-in values by variable name, not position")
expect(fillValues(pair, arguments: ["gone", "x", "a", "1"]), ["a": "1"], "ignores values for variables the prompt no longer uses")
let depthChoice = [Variable(name: "depth", type: .choice, options: ["quick", "thorough, with tests"])]
expect(fillValues(depthChoice, arguments: ["depth", #"{"value":"thorough, with tests","text":"thorough, with tests"}"#]), ["depth": "thorough, with tests"], "reads a choice's value from the picker")
expect(fillValues([Variable(name: "a")], arguments: ["a", #"{"value":"x"}"#]), ["a": #"{"value":"x"}"#], "keeps JSON typed into a text field as it is")
expect(fillValues([Variable(name: "a", type: .multiline)], arguments: ["a", " \n{\u{2060}query}\nline 2 \n"]), ["a": "{query}\nline 2"], "unescapes and trims a value but keeps its inner line breaks")
expect(fillValues([Variable(name: "a")], arguments: ["a", "  "]), [:], "leaves a field left empty unfilled, so its {name} stays visible")
expect(fill("Hi {name}", values: fillValues([Variable(name: "name")], arguments: ["name", ""])), "Hi {name}", "keeps {name} in the result when its field is empty")
expect((try? JSONDecoder().decode(Session.self, from: Data(#"{"query":"review"}"#.utf8)))?.query, "review", "keeps the stored query when the session file lacks a field")
expect((try? JSONDecoder().decode(Session.self, from: Data(#"{"selected":"summarize"}"#.utf8)))?.selected, "summarize", "keeps the stored selection when the session file lacks the query")

let querySheet = String(decoding: try! JSONSerialization.data(withJSONObject: variablesSheet(Prompt(id: "q", title: "Q", body: "{query}"), variables: [Variable(name: "query")])), as: UTF8.self)
expect(querySheet.contains("{query}"), false, "escapes a variable named like an Alfred placeholder in the Variables sheet")
let emptyPreview = String(decoding: try! JSONSerialization.data(withJSONObject: previewUpdate(nil, session: Session(), libraryIsEmpty: true, usage: [:])), as: UTF8.self)
expect(emptyPreview.contains("{name}"), false, "escapes the {name} example in the empty-library text")

let listTemplate = Data(#"{"id": "list", "text": ""}"#.utf8)
let baked = bakeComponents(["list": ["text": "filled"]], templates: ["list": listTemplate])
let bakedList = baked?["list"].flatMap { try? JSONSerialization.jsonObject(with: $0) as? JSON }
expect(bakedList?["text"] as? String, "filled", "fills a component template with the launch state")
expect(bakeComponents([:], templates: ["list": listTemplate, "preview": Data("{".utf8)]) == nil, true, "bakes nothing when a template is broken")
expect(bakeComponents([:], templates: ["list": listTemplate, "preview": nil]) == nil, true, "bakes nothing when a template is missing")

expect(
    actionMenuItems(for: review).map(\.title),
    ["Paste", "Copy to Clipboard", "Edit…", "Edit Variables…", "Duplicate", "Open in Editor", "New Prompt…", "Delete…"],
    "action menu lists every action of a prompt with variables"
)
expect(
    actionMenuItems(for: Prompt(id: "x", title: "T", body: "No variables")).map(\.command),
    ["use-paste", "use-copy", "edit", "duplicate", "open-file", "new", "delete"],
    "action menu leaves out Edit Variables for a prompt without variables"
)

let configurationRoot = FileManager.default.temporaryDirectory.appending(path: "configuration-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: configurationRoot, withIntermediateDirectories: true)

func writePlist(_ name: String, _ contents: [String: Any]) -> URL {
    let file = configurationRoot.appending(path: name)
    try! PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0).write(to: file)

    return file
}

let defaultsOn = writePlist("info-on.plist", ["userconfigurationconfig": [
    ["variable": "keyword", "type": "textfield", "config": ["default": "tp"]],
    ["variable": "clipboard_variable", "type": "checkbox", "config": ["default": true]],
]])
let savedOff = writePlist("prefs-off.plist", ["clipboard_variable": false])
let savedOn = writePlist("prefs-on.plist", ["clipboard_variable": true])
let savedOtherKey = writePlist("prefs-other.plist", ["keyword": "prompt"])
let neverSaved = configurationRoot.appending(path: "missing.plist")
let shippedInfo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "info.plist")
let shippedFields = NSDictionary(contentsOf: shippedInfo)?["userconfigurationconfig"] as? [[String: Any]] ?? []
let savedTextOn = writePlist("prefs-text-on.plist", ["clipboard_variable": "1"])
let savedTextOff = writePlist("prefs-text-off.plist", ["clipboard_variable": "0"])
let savedTextTrue = writePlist("prefs-text-true.plist", ["clipboard_variable": "true"])
let savedTextYes = writePlist("prefs-text-yes.plist", ["clipboard_variable": "yes"])

expect(shippedFields.contains { $0["variable"] as? String == "clipboard_variable" }, true, "the shipped info.plist declares Fill {clipboard} automatically")

expect(userConfigurationFlag("clipboard_variable", saved: savedOff, workflowInfo: defaultsOn), false, "a saved setting wins over the declared default")
expect(userConfigurationFlag("clipboard_variable", saved: savedOn, workflowInfo: shippedInfo), true, "reads a setting switched on in Workflow Configuration")
expect(userConfigurationFlag("clipboard_variable", saved: neverSaved, workflowInfo: defaultsOn), true, "uses the declared default when nothing was saved")
expect(userConfigurationFlag("clipboard_variable", saved: savedOtherKey, workflowInfo: defaultsOn), true, "uses the declared default when only other settings were saved")
expect(userConfigurationFlag("clipboard_variable", saved: neverSaved, workflowInfo: shippedInfo), false, "ships Fill {clipboard} automatically switched off")
expect(userConfigurationFlag("clipboard_variable", saved: savedTextOn, workflowInfo: defaultsOn), true, "reads a setting saved as the text 1 as on")
expect(userConfigurationFlag("clipboard_variable", saved: savedTextOff, workflowInfo: defaultsOn), false, "reads a setting saved as the text 0 as off")
expect(userConfigurationFlag("clipboard_variable", saved: savedTextTrue, workflowInfo: defaultsOn), true, "reads a setting saved as the text true as on")
expect(userConfigurationFlag("clipboard_variable", saved: savedTextYes, workflowInfo: defaultsOn), true, "reads a setting saved as the text yes as on")
try? FileManager.default.removeItem(at: configurationRoot)

func thrownMessage(_ body: () throws -> String) -> String {
    do {
        return try body()
    } catch {
        return "\(error)"
    }
}

let forwarded = try? CommandArguments(values: ["teleprompter", "menu-run", "edit", "review-pr"]).panelCommand()
expect(forwarded?.values, ["teleprompter", "edit", "review-pr"], "runs the action chosen in the panel as the command, with the panel's prompt id as argument 2")
expect(forwarded?.optional(2), "review-pr", "hands edit the prompt id where edit reads it")
expect(thrownMessage { try CommandArguments(values: ["teleprompter", "menu-run", "edit"]).panelCommand().required(1) }, "Missing argument 3 for menu-run", "names menu-run when the panel sends no prompt id")
expect(CommandArguments(values: ["teleprompter", "render"]).optional(2), "", "reads a missing optional argument as empty")

if failures > 0 {
    print("\n\(failures) failed")
    exit(1)
}

print("\nall passed")
