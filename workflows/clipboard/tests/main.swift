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

expect(classifyText("https://example.com/a?b=c"), .link, "classifies a single https URL as link")
expect(classifyText("slack://channel?team=T1&id=C2"), .link, "classifies an app deep link as link")
expect(classifyText("mailto:someone@example.com"), .link, "classifies a mailto address as link")
expect(classifyText("see https://example.com for details"), .text, "keeps prose containing a URL as text")

expect(classifyText("#FF6363"), .color, "classifies 6-digit hex as color")
expect(classifyText("#f63"), .color, "classifies 3-digit hex as color")
expect(classifyText("rgb(255, 99, 99)"), .color, "classifies rgb() as color")
expect(classifyText("oklch(70% 0.15 25)"), .color, "classifies oklch() as color")
expect(classifyText("FF6363"), .text, "rejects bare hex without #")
expect(classifyText("#FF63"), .color, "classifies 4-digit hex with alpha as color")
expect(classifyText("#FF636"), .text, "rejects 5-digit hex")

expect(classifyText("const total = items.length;\nreturn total;"), .code, "classifies JS statements as code")
expect(classifyText("SHOW log_line_prefix;"), .code, "classifies a one-line SQL statement as code")
expect(classifyText("git checkout -b feature/clipboard"), .code, "classifies a shell command as code")
expect(classifyText("Copied content never leaves your Mac."), .text, "keeps a plain sentence as text")
expect(classifyText("Please select a file and set it up (see below)."), .text, "keeps prose with lowercase SQL words as text")

expect(parseColor("#FF6363")?.hex, "#FF6363", "normalizes hex")
expect(parseColor("#f63")?.hex, "#FF6633", "expands 3-digit hex")
expect(parseColor("rgba(255, 0, 0, 0.5)")?.hex, "#FF000080", "keeps alpha from rgba()")
expect(parseColor("hsl(120, 100%, 50%)")?.hex, "#00FF00", "converts hsl() green")
expect(parseColor("oklch(1 0 0)")?.hex, "#FFFFFF", "converts oklch() white")

expect(
    cleanLink("https://example.com/page?id=7&utm_source=news&utm_medium=mail&fbclid=abc"),
    "https://example.com/page?id=7",
    "removes utm_* and fbclid but keeps other params"
)
expect(cleanLink("https://example.com/?utm_source=x"), "https://example.com/", "drops the ? when no params remain")
expect(cleanLink("https://example.com/?ref=home"), "https://example.com/?ref=home", "keeps ref")
expect(cleanLink("https://x.com/s?q=a%2Bb&utm_source=y"), "https://x.com/s?q=a%2Bb", "keeps the encoding of the parameters it doesn't remove")

expect(joinWrappedLines("one\ntwo\n\nthree\nfour"), "one two\n\nthree four", "joins single breaks, keeps paragraphs")
expect(joinWrappedLines("Items:\n- a\n- b"), "Items:\n- a\n- b", "keeps list items on their own lines")

expect(contentKey("abc"), "a9993e364706816aba3e25717850c26c9cd0d89d", "hashes content as lowercase SHA-1 hex (FIPS 180 test vector)")

func textEntry(_ uid: String, _ text: String, app: String = "") -> Entry {
    Entry(uid: uid, original: text, text: text, date: Date(), app: app, appPath: "", kind: .text, dataHash: nil, isPinned: false)
}

let searchEntries = [
    textEntry("a", "Über den Wolken"),
    textEntry("b", "Pull request merged", app: "Brave Browser"),
    textEntry("c", "Straße und Platz"),
]

expect(search(searchEntries, filter: .all, query: "uber").map(\.uid), ["a"], "search ignores case and diacritics")
expect(search(searchEntries, filter: .all, query: "merged brave").map(\.uid), ["b"], "search matches every word in any order, including the app name")
expect(search(searchEntries, filter: .all, query: "wolken merged").map(\.uid), [], "search requires every word to match")
expect(search(searchEntries, filter: .all, query: "STRASSE").map(\.uid), ["c"], "search folds ß to ss")
expect(search(searchEntries, filter: .all, query: "").map(\.uid), ["a", "b", "c"], "empty search returns every entry")

func entry(_ kind: Kind, _ text: String, original: String? = nil, isPinned: Bool = false, app: String = "") -> Entry {
    Entry(uid: "a:1", original: original ?? text, text: text, date: Date(), app: app, appPath: "", kind: kind, dataHash: nil, isPinned: isPinned)
}

func menuTitles(_ entry: Entry, queueCount: Int = 0) -> [String] {
    actionMenuItems(for: entry, queueCount: queueCount).map(\.title)
}

expect(
    menuTitles(entry(.link, "https://example.com/?utm_source=x")),
    ["Paste", "Copy to Clipboard", "Add to Queue", "Edit…", "Pin", "Clean Link"],
    "link menu offers Clean Link but no image actions"
)
expect(
    menuTitles(entry(.text, "line one\nline two", original: "line one\nline two!", isPinned: true)),
    ["Paste", "Copy to Clipboard", "Add to Queue", "Edit…", "Unpin", "Join Wrapped Lines", "Revert Edit"],
    "edited multi-line pinned text offers Unpin, Join Wrapped Lines and Revert Edit"
)
expect(
    menuTitles(entry(.image, "Image: 10x10")),
    ["Paste", "Copy to Clipboard", "Extract Text", "Quick Look"],
    "image menu offers Extract Text and Quick Look but no text actions"
)
let pasteRow = actionPanelRow(MenuItem(title: "Paste", shortcut: "↵", command: "paste"))
expect([pasteRow["keys.text"] as? String, (pasteRow["ret.hidden"] as? Bool).map(String.init)], ["", "false"], "draws Return as the icon, not as text")
let queueRow = actionPanelRow(MenuItem(title: "Add to Queue", shortcut: "⌘↵", command: "queue-add"))
expect([queueRow["keys.text"] as? String, (queueRow["ret.hidden"] as? Bool).map(String.init)], ["⌘", "false"], "keeps modifiers as text before the Return icon")
let copyRow = actionPanelRow(MenuItem(title: "Copy to Clipboard", shortcut: "⌘C", command: "copy"))
expect([copyRow["keys.text"] as? String, (copyRow["ret.hidden"] as? Bool).map(String.init)], ["⌘C", "true"], "hides the Return icon for other shortcuts")
expect((queueRow["cell.accessibility"] as? JSON)?["label"] as? String, "Add to Queue, Command Return", "speaks the shortcut by key name")
expect([finishingAction("paste"), finishingAction("pin")], ["paste", nil], "only paste, copy and Quick Look close the UI")

expect(
    accessibilityLabel(for: entry(.link, "https://example.com", isPinned: true, app: "Safari")).hasPrefix("Link, https://example.com, Safari, "),
    true,
    "row label starts with type, title and app"
)
expect(accessibilityLabel(for: entry(.link, "https://example.com", isPinned: true)).hasSuffix(", pinned"), true, "row label announces pinned")

var unfiltered = Session()
expect(footerStatus(shown: 20, total: 274, session: unfiltered), "20 of 274 entries", "footer shows the loaded page of the full history")
unfiltered.query = "brave"
expect(footerStatus(shown: 95, total: 95, session: unfiltered), "95 matches", "footer counts search matches")
expect(footerStatus(shown: 1, total: 1, session: unfiltered), "1 match", "footer uses the singular for one match")

let pills = pillUpdates(active: .links)
expect(pills.keys.sorted(), Filter.allCases.map { "pill_\($0.rawValue)" }.sorted(), "updates every pill, so none can go missing")
expect((pills["pill_links"] as? JSON)?["bordered"] as? Bool, true, "marks the active pill")
expect((pills["pill_text"] as? JSON)?["bordered"] as? Bool, false, "leaves other pills unmarked")
expect(pills.values.contains { ($0 as? JSON)?["hidden"] != nil }, false, "never hides a pill")
expect(pills.values.contains { ($0 as? JSON)?["text"] != nil || ($0 as? JSON)?["font"] != nil }, false, "never changes a pill's text or font, so its width stays fixed")
expect(((pills["pill_links"] as? JSON)?["accessibility"] as? JSON)?["label"] as? String, "Links, selected", "announces the active pill")

expect(escapePlaceholders("{var:ck_action}").contains("{var:"), false, "breaks a variable placeholder so the Toolkit leaves it alone")
expect(escapePlaceholders("x {query} y").contains("{query}"), false, "breaks a bare {query} placeholder")
expect(unescapePlaceholders(escapePlaceholders("a {value:list.selected.uid} b {file:/etc/hosts}")), "a {value:list.selected.uid} b {file:/etc/hosts}", "unescaping restores the original text")
expect(escapePlaceholders("const x = { a: 1 }; func() {}"), "const x = { a: 1 }; func() {}", "leaves ordinary braces in code untouched")

let fakeGitHubToken = "ghp_" + String(repeating: "a1B2", count: 9)
expect(detectSecret("-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXk=\n"), "Private key", "detects a private key block")
expect(detectSecret("export GH=\(fakeGitHubToken)"), "GitHub token", "detects a GitHub token")
expect(detectSecret("xoxb-1234567890-abcdefghij"), "Slack token", "detects a Slack token")
expect(detectSecret("AKIAABCDEFGHIJKLMNOP"), "AWS access key", "detects an AWS access key id")
expect(detectSecret("sk-ant-" + String(repeating: "x", count: 24)), "API key", "detects an sk- API key")
expect(detectSecret("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTYifQ.SflKxwRJSMeKKF2QT4fwpM"), "JWT", "detects a JWT")
expect(detectSecret("DB_PASSWORD=hunter2hunter2"), "Password", "detects a password assignment in an env file")
expect(detectSecret("password: string;\nconst token = getToken();"), nil, "ignores TypeScript types and calls named like secrets")
expect(detectSecret("export INFISICAL_TOKEN=$INFISICAL_SERVICE_TOKEN"), nil, "ignores a token taken from another variable")
expect(detectSecret("const config = { secret: process.env.API_SECRET }"), nil, "ignores a long code value without digits")
expect(detectSecret("Please reset your password tomorrow."), nil, "ignores prose about passwords")

var secretEntry = entry(.text, "export GH=\(fakeGitHubToken)")
secretEntry.secretLabel = "GitHub token"
expect(accessibilityLabel(for: secretEntry).contains(fakeGitHubToken), false, "never reads a secret aloud")
expect(accessibilityLabel(for: secretEntry).hasPrefix("Text, Secret (GitHub token)"), true, "labels a secret by its kind")
expect(menuTitles(secretEntry).contains("Pin"), false, "doesn't offer pinning a secret")
expect(menuTitles(secretEntry).contains("Reveal / Hide"), true, "offers revealing a secret")

let renderedSecret = render([secretEntry], session: launchSession(Session()))
let renderedJSON = String(decoding: try! JSONSerialization.data(withJSONObject: renderedSecret), as: UTF8.self)
expect(renderedJSON.contains(fakeGitHubToken), false, "never sends a secret's text to the UI, so it can't reach the baked first screen")

let olderSession = Data(#"{"alfredPid": 42, "queue": [{"id": "q1", "text": "queued"}], "overlays": {"key": "edited"}}"#.utf8)
let decodedSession = try? JSONDecoder().decode(Session.self, from: olderSession)
expect(decodedSession?.pasteQueue.items.map(\.text), ["queued"], "keeps the queue from a session file written before newer fields existed")
expect(decodedSession?.overlays, ["key": "edited"], "keeps edits from a session file written before newer fields existed")

var revealing = Session()
revealing.selected = "secret"
revealing.revealed = "secret"
revealing.selected = "other"
expect(revealing.revealed, "", "masks the revealed secret again once another entry is selected")

var staying = Session()
staying.selected = "secret"
staying.revealed = "secret"
staying.selected = "secret"
expect(staying.revealed, "secret", "keeps a secret revealed while it stays selected")

func thrownMessage(_ body: () throws -> String) -> String {
    do {
        return try body()
    } catch {
        return "\(error)"
    }
}

var imageSession = Session()
imageSession.filter = Filter.images.rawValue
let gridPreview = CommandArguments(values: ["clipboard", "preview", "c:1", "c:2"])
expect(try? gridPreview.selectedUid(imageSession), "c:2", "acts on the grid's selection in the image filter")
expect(try? gridPreview.selectedUid(Session()), "c:1", "acts on the list's selection outside the image filter")

let forwardedPin = try? CommandArguments(values: ["clipboard", "menu-run", "pin", "c:7"]).panelCommand()
expect(forwardedPin?.values, ["clipboard", "pin", "c:7"], "runs the action chosen in the panel as the command, with the panel's uid as argument 2")
expect(try? forwardedPin?.selectedUid(imageSession), "c:7", "runs a panel action on the panel's entry in the image filter")
expect(try? forwardedPin?.selectedUid(Session()), "c:7", "runs a panel action on the panel's entry in the list")
expect(thrownMessage { try CommandArguments(values: ["clipboard", "menu-run", "pin"]).panelCommand().required(1) }, "Missing argument 3 for menu-run", "names menu-run when the panel sends no uid")
expect(thrownMessage { try CommandArguments(values: ["clipboard", "edit-save"]).required(2) }, "Missing argument 2 for edit-save", "names the command whose argument is missing")
expect(CommandArguments(values: ["clipboard", "render", "all"]).optional(3), "", "reads a missing optional argument as empty")

print(failures == 0 ? "\nAll passed" : "\n\(failures) failed")
expect(Filter.allCases.map(\.rawValue), ["all", "pinned", "text", "links", "code", "images", "files", "colors"], "orders the filters All, Pinned, then by kind")
let pillTemplate = (try? Data(contentsOf: URL(fileURLWithPath: "clipboard.alfredui/components/filter_pills.json")))
    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? JSON }
let pillComponents = pillTemplate?["components"] as? [JSON] ?? []
expect(pillComponents.compactMap { $0["id"] as? String }, Filter.allCases.map { "pill_\($0.rawValue)" }, "draws the pills in filter order")
expect(pillComponents.enumerated().allSatisfy { ($0.element["tooltip"] as? String)?.hasSuffix("(⌘\($0.offset + 1))") == true }, true, "numbers the pill tooltips ⌘1 to ⌘8 in order")
let uiTemplate = (try? Data(contentsOf: URL(fileURLWithPath: "clipboard.alfredui/ui.json")))
    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? JSON }
let rootShortcuts = ((uiTemplate?["window"] as? JSON)?["root"] as? JSON)?["shortcuts"] as? [JSON] ?? []
let filterShortcuts = rootShortcuts.compactMap { shortcut -> String? in
    guard let args = (shortcut["action"] as? JSON)?["args"] as? [String], args.first == "filter" else {
        return nil
    }

    return "\(shortcut["shortcut"] as? String ?? "") \(args[1])"
}
expect(filterShortcuts, Filter.allCases.enumerated().map { "⌘\($0.offset + 1) \($0.element.rawValue)" }, "maps ⌘1 to ⌘8 to the pills in order")

func imageEntry(_ hash: String?) -> Entry {
    Entry(uid: "a:2", original: "Image: 10x10", text: "Image: 10x10", date: Date(), app: "", appPath: "", kind: .image, dataHash: hash, isPinned: false)
}

expect(QueueItem(from: entry(.link, "https://example.com", original: "https://example.com?utm=1"), id: "q")?.text, "https://example.com", "queues the text as shown, with edits applied")
expect(QueueItem(from: imageEntry("abc"), id: "q")?.entry.imagePath?.lastPathComponent, "abc", "queues an image by Alfred's data file")
expect(QueueItem(from: imageEntry(nil), id: "q") == nil, true, "refuses an image without data")
expect(QueueItem(from: entry(.file, "a.txt", original: "/tmp/a.txt\n/tmp/b.txt"), id: "q")?.entry.filePaths, ["/tmp/a.txt", "/tmp/b.txt"], "queues files by their paths")
expect(menuTitles(imageEntry("abc")).contains("Add to Queue"), true, "offers queueing an image")
expect(menuTitles(entry(.text, "one line"), queueCount: 2).suffix(2), ["Clear Queue", "Show Queue (2)"], "offers clearing a queue that has items")
let clearRow = actionPanelRow(MenuItem(title: "Clear Queue", shortcut: "", command: "queue-clear"))
expect((clearRow["cell.accessibility"] as? JSON)?["label"] as? String, "Clear Queue", "speaks an action without a shortcut by its title alone")

let legacyItem = try? JSONDecoder().decode(QueueItem.self, from: Data(#"{"id": "q1", "text": "queued"}"#.utf8))
expect(legacyItem, QueueItem(id: "q1", text: "queued"), "reads a queued text saved before items had a kind")
let imageItem = QueueItem(id: "q2", text: "", kind: .image, dataHash: "abc")
expect(try? JSONDecoder().decode(QueueItem.self, from: JSONEncoder().encode(imageItem)), imageItem, "keeps a queued image across saves")
let unknownKind = try? JSONDecoder().decode(QueueItem.self, from: Data(#"{"id": "q3", "text": "t", "kind": "sticker"}"#.utf8))
expect(unknownKind?.kind, .text, "reads an unknown kind as text")
var savedSession = Session()
savedSession.pasteQueue = PasteQueue(items: [imageItem], selected: "q2")
let reloadedSession = try? JSONDecoder().decode(Session.self, from: JSONEncoder().encode(savedSession))
expect(reloadedSession?.pasteQueue, savedSession.pasteQueue, "keeps the queue and its selection across saves")

func textItem(_ id: String) -> QueueItem { QueueItem(id: id, text: id) }
func alwaysAvailable(_ item: QueueItem) -> Bool { true }

var pasted: [String] = []
var queue = PasteQueue(items: [textItem("a"), textItem("b"), textItem("c")], selected: "a")
let firstPaste = try? queue.pasteNext(isAvailable: alwaysAvailable) { pasted.append($0.id) }
expect(firstPaste, .pasted(remaining: 2, skipped: 0), "pastes the first item and counts the rest")
expect(pasted, ["a"], "pastes the first item")
expect(queue.items.map(\.id), ["b", "c"], "removes the pasted item")
expect(queue.selected, "b", "moves the selection off the pasted item")
queue.move(id: "c", by: -1)
_ = try? queue.pasteNext(isAvailable: alwaysAvailable) { pasted.append($0.id) }
expect(pasted, ["a", "c"], "pastes in the order shown after moving an item")

var removing = PasteQueue(items: [textItem("a"), textItem("b"), textItem("c")], selected: "c")
removing.remove(id: "a")
expect(removing.selected, "c", "keeps the selection when another item is removed")
removing.remove(id: "c")
expect(removing.selected, "b", "selects the neighbor when the selected item is removed")

struct WriteFailed: Error {}
var failing = PasteQueue(items: [textItem("a"), textItem("b")])
var failingThrew = false
do {
    _ = try failing.pasteNext(isAvailable: alwaysAvailable) { _ in throw WriteFailed() }
} catch {
    failingThrew = true
}
expect(failingThrew, true, "reports a failed pasteboard write")
expect(failing.items.map(\.id), ["a", "b"], "keeps the item when the pasteboard write fails")

var gappy = PasteQueue(items: [textItem("gone"), textItem("b")])
expect(try? gappy.pasteNext(isAvailable: { $0.id != "gone" }) { _ in }, .pasted(remaining: 0, skipped: 1), "skips an item that is no longer available")
var allGone = PasteQueue(items: [textItem("gone")])
expect(try? allGone.pasteNext(isAvailable: { _ in false }) { _ in }, .nothing(skipped: 1), "reports a queue whose items are all gone")
var empty = PasteQueue()
expect(try? empty.pasteNext(isAvailable: alwaysAvailable) { _ in }, .nothing(skipped: 0), "reports an empty queue")

expect(
    [QueuePaste.pasted(remaining: 2, skipped: 0), .pasted(remaining: 0, skipped: 0), .pasted(remaining: 1, skipped: 2), .nothing(skipped: 0), .nothing(skipped: 1)].map(\.notice),
    ["2 left", "Last item pasted", "1 left · 2 items no longer available", "The queue is empty", "The queue is empty · 1 item no longer available"],
    "says how many items are left"
)
expect(QueuePaste.nothing(skipped: 1).didPaste, false, "sends no ⌘V when nothing was pasted")

func ckAction(_ result: JSON) -> String? {
    ((result["alfredworkflow"] as? JSON)?["variables"] as? JSON)?["ck_action"] as? String
}
expect(ckAction(queueNextResult(.needsPasteShortcut)), queuePasteAction, "has Alfred send ⌘V when the helper couldn't")
expect(ckAction(queueNextResult(.needsPasteShortcut))?.hasPrefix("paste"), true, "matches the paste Conditional when Alfred must send ⌘V")
expect(ckAction(queueNextResult(.pasted))?.hasPrefix("paste"), false, "keeps Alfred from sending a second ⌘V after the helper sent one")
expect(ckAction(queueNextResult(.failed)), ckAction(finishFailed), "reports a failed queue paste like any failed finish")

expect(PasteQueue(items: [textItem("a"), textItem("b")]).mergedText, "a\n\nb", "merges text items with blank lines")
expect(PasteQueue(items: [textItem("a"), imageItem]).mergedText, nil, "doesn't merge a queue holding an image")
var mixedSession = Session()
mixedSession.pasteQueue = PasteQueue(items: [textItem("a"), imageItem])
let mixedUpdate = queueUpdate(mixedSession)
expect((mixedUpdate["merge_button"] as? JSON)?["enabled"] as? Bool, false, "disables Merge and Paste for a queue holding an image")
expect((mixedUpdate["queue_paste_button"] as? JSON)?["enabled"] as? Bool, true, "keeps Paste enabled for a queue holding an image")

expect(commandChangesSession("warm", action: ""), false, "warm doesn't take the session lock")
expect(commandChangesSession("finish", action: "paste"), false, "a plain paste doesn't take the session lock")
expect(commandChangesSession("finish", action: queuePasteAction), true, "a queue paste from the window takes the session lock")
expect(commandChangesSession("queue-next", action: ""), true, "a queue paste from the hotkey takes the session lock")

let hudStart = Date(timeIntervalSince1970: 100)
var fresh = HUDTimeline(duration: 1)
expect(fresh.isNew(HUDMessage(seq: 1, text: "2 left")), true, "shows a new message")
fresh.receive(HUDMessage(seq: 1, text: "2 left"), now: hudStart)
expect(fresh.isNew(HUDMessage(seq: 1, text: "2 left")), false, "ignores a message it already shows")
expect(fresh.isExpired(now: hudStart.addingTimeInterval(0.5)), false, "keeps the HUD up for its duration")
expect(fresh.isExpired(now: hudStart.addingTimeInterval(1)), true, "hides the HUD after its duration")
var extended = HUDTimeline(duration: 1)
extended.receive(HUDMessage(seq: 1, text: "2 left"), now: hudStart)
extended.receive(HUDMessage(seq: 2, text: "1 left"), now: hudStart.addingTimeInterval(0.9))
expect(extended.isExpired(now: hudStart.addingTimeInterval(1.5)), false, "extends the HUD when another paste follows")

exit(failures == 0 ? 0 : 1)
