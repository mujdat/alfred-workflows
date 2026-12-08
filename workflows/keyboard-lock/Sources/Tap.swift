import AppKit

extension KeyEvent {
    static let systemDefinedType: UInt32 = 14
    static let mediaKeySubtype: Int16 = 8

    init?(type: CGEventType, event: CGEvent) {
        switch type {
        case .keyDown:
            self = .down
        case .keyUp:
            self = .up(keyCode: event.getIntegerValueField(.keyboardEventKeycode))
        case .flagsChanged:
            self = .modifiers(flags: event.flags.rawValue)
        case _ where type.rawValue == Self.systemDefinedType:
            guard NSEvent(cgEvent: event)?.subtype.rawValue == Self.mediaKeySubtype else {
                return nil
            }
            self = .media
        default:
            return nil
        }
    }
}

extension KeyFilter {
    static func currentlyHeld() -> KeyFilter {
        let keys = (0..<128).filter { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
        return KeyFilter(
            heldKeys: Set(keys.map(Int64.init)),
            flags: CGEventSource.flagsState(.combinedSessionState).rawValue
        )
    }
}

final class KeyboardTap {
    private static let eventMask: CGEventMask = [CGEventType.keyDown, .keyUp, .flagsChanged]
        .reduce(CGEventMask(1) << KeyEvent.systemDefinedType) { $0 | CGEventMask(1) << $1.rawValue }

    private var filter: KeyFilter
    private var port: CFMachPort?

    init(filter: KeyFilter) {
        self.filter = filter
    }

    static func canCreate() -> Bool {
        let callback: CGEventTapCallBack = { _, _, event, _ in Unmanaged.passUnretained(event) }

        guard let port = makePort(callback: callback, info: nil) else {
            return false
        }

        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        return true
    }

    func start() -> Bool {
        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else {
                return Unmanaged.passUnretained(event)
            }

            return Unmanaged<KeyboardTap>.fromOpaque(info).takeUnretainedValue().handle(type, event)
        }

        guard let port = Self.makePort(callback: callback, info: Unmanaged.passUnretained(self).toOpaque()) else {
            return false
        }

        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    private static func makePort(callback: CGEventTapCallBack, info: UnsafeMutableRawPointer?) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: info
        )
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard let keyEvent = KeyEvent(type: type, event: event) else {
            return Unmanaged.passUnretained(event)
        }

        switch filter.decide(keyEvent) {
        case .block:
            return nil
        case .pass:
            return Unmanaged.passUnretained(event)
        case .passWithFlags(let flags):
            event.flags = CGEventFlags(rawValue: flags)
            return Unmanaged.passUnretained(event)
        }
    }
}
