import CoreGraphics

enum KeyEvent: Equatable {
    case down
    case up(keyCode: Int64)
    case modifiers(flags: UInt64)
    case media
}

enum KeyDecision: Equatable {
    case block
    case pass
    case passWithFlags(UInt64)
}

struct KeyFilter {
    static let modifierMask: UInt64 = [
        CGEventFlags.maskShift,
        .maskControl,
        .maskAlternate,
        .maskCommand,
        .maskSecondaryFn,
    ].reduce(0) { $0 | $1.rawValue }

    static let sideSpecificModifierMask: UInt64 = 0x207F

    private(set) var heldKeys: Set<Int64>
    private(set) var heldModifiers: UInt64

    init(heldKeys: Set<Int64>, flags: UInt64) {
        self.heldKeys = heldKeys
        heldModifiers = flags & Self.modifierMask
    }

    mutating func decide(_ event: KeyEvent) -> KeyDecision {
        switch event {
        case .down, .media:
            return .block
        case .up(let keyCode):
            return heldKeys.remove(keyCode) == nil ? .block : .pass
        case .modifiers(let flags):
            return releaseModifiers(flags)
        }
    }

    private mutating func releaseModifiers(_ flags: UInt64) -> KeyDecision {
        let remaining = flags & heldModifiers

        guard remaining != heldModifiers else {
            return .block
        }

        heldModifiers = remaining

        if flags & Self.modifierMask == remaining {
            return .pass
        }

        return .passWithFlags(flags & ~(Self.modifierMask | Self.sideSpecificModifierMask) | remaining)
    }
}
