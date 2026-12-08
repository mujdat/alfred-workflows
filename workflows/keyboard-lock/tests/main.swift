import AppKit

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected {
        print("ok    \(name)")
        return
    }

    failures += 1
    print("FAIL  \(name)\n      expected: \(expected)\n      actual:   \(actual)")
}

let command = CGEventFlags.maskCommand.rawValue
let shift = CGEventFlags.maskShift.rawValue
let control = CGEventFlags.maskControl.rawValue
let leftCommandDevice: UInt64 = 0x8
let nonCoalesced = CGEventFlags.maskNonCoalesced.rawValue
let returnKey: Int64 = 36
let aKey: Int64 = 0

var idle = KeyFilter(heldKeys: [], flags: nonCoalesced)
expect(idle.decide(.down), .block, "blocks a key press")
expect(idle.decide(.up(keyCode: aKey)), .block, "blocks a key release that was pressed during the lock")
expect(idle.decide(.media), .block, "blocks media keys")
expect(idle.decide(.modifiers(flags: command | nonCoalesced)), .block, "blocks a modifier pressed during the lock")
expect(idle.decide(.modifiers(flags: nonCoalesced)), .block, "blocks releasing a modifier pressed during the lock")

var keyword = KeyFilter(heldKeys: [returnKey], flags: 0)
expect(keyword.decide(.down), .block, "blocks key repeats of a key held at lock time")
expect(keyword.decide(.up(keyCode: returnKey)), .pass, "passes the release of a key held at lock time")
expect(keyword.decide(.down), .block, "blocks that key when pressed again")
expect(keyword.decide(.up(keyCode: returnKey)), .block, "blocks its second release")

var hotkey = KeyFilter(heldKeys: [], flags: command | shift | leftCommandDevice | nonCoalesced)
expect(hotkey.heldModifiers, command | shift, "keeps only the modifiers held at lock time")
expect(
    hotkey.decide(.modifiers(flags: command | leftCommandDevice | nonCoalesced)),
    .pass,
    "passes releasing a modifier held at lock time unchanged"
)
expect(
    hotkey.decide(.modifiers(flags: command | control | nonCoalesced)),
    .block,
    "blocks pressing a new modifier while one from lock time is held"
)
expect(
    hotkey.decide(.modifiers(flags: control | leftCommandDevice | nonCoalesced)),
    .passWithFlags(nonCoalesced),
    "passes the last release with the modifiers pressed during the lock removed"
)
expect(hotkey.heldModifiers, 0, "forgets modifiers once released")
expect(hotkey.decide(.modifiers(flags: command | nonCoalesced)), .block, "blocks modifiers after every held one was released")

func systemDefined(subtype: Int16) -> CGEvent {
    NSEvent.otherEvent(
        with: .systemDefined,
        location: .zero,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        subtype: subtype,
        data1: 0,
        data2: -1
    )!.cgEvent!
}

let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(aKey), keyDown: true)!
let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(returnKey), keyDown: false)!
let modifierChange = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: true)!
modifierChange.type = .flagsChanged
modifierChange.flags = CGEventFlags(rawValue: command)
let mouseDown = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!

expect(KeyEvent(type: .keyDown, event: keyDown), .down, "reads a key press")
expect(KeyEvent(type: .keyUp, event: keyUp), .up(keyCode: returnKey), "reads a key release with its key code")
expect(KeyEvent(type: .flagsChanged, event: modifierChange), .modifiers(flags: command), "reads a modifier change with its flags")
expect(KeyEvent(type: systemDefined(subtype: 8).type, event: systemDefined(subtype: 8)), .media, "reads a media key")
expect(KeyEvent(type: systemDefined(subtype: 7).type, event: systemDefined(subtype: 7)), nil, "ignores other system-defined events")
expect(KeyEvent(type: .leftMouseDown, event: mouseDown), nil, "ignores mouse events")

exit(failures == 0 ? 0 : 1)
