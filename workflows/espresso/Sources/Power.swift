import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

final class AwakeAssertion {
    private var id: IOPMAssertionID?

    func hold(_ on: Bool) {
        if on, id == nil {
            var newID = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Espresso keeps the Mac awake" as CFString,
                &newID
            )
            if result == kIOReturnSuccess {
                id = newID
            }
        } else if !on, let current = id {
            IOPMAssertionRelease(current)
            id = nil
        }
    }
}

enum SleepSetting {
    private static let pmset = ["/usr/bin/pmset", "-a", "disablesleep"]

    static func isAllowed() -> Bool {
        run(["-n", "-l"] + pmset + ["1"]) && run(["-n", "-l"] + pmset + ["0"])
    }

    static func disableSleep(_ disabled: Bool) -> Bool {
        run(["-n"] + pmset + [disabled ? "1" : "0"])
    }

    private static func run(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return false
        }

        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}

struct SleepGuard {
    private(set) var mayBeDisabled: Bool
    let setDisabled: (Bool) -> Bool

    mutating func disable() -> Bool {
        guard setDisabled(true) else {
            return false
        }
        mayBeDisabled = true
        return true
    }

    mutating func restore(unlessWanted wanted: Bool) {
        if mayBeDisabled && !wanted && setDisabled(false) {
            mayBeDisabled = false
        }
    }

    func restoreBeforeExit() {
        if mayBeDisabled {
            _ = setDisabled(false)
        }
    }
}

func hasLid() -> Bool {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))

    guard service != 0 else {
        return false
    }

    defer { IOObjectRelease(service) }
    return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0) != nil
}

func currentLidSupport() -> LidSupport {
    guard hasLid() else {
        return .noLid
    }
    return SleepSetting.isAllowed() ? .ready : .needsSetup
}

struct Battery: Equatable {
    var onBattery: Bool
    var percent: Int?
}

func currentBattery() -> Battery {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let providing = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
    let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]

    let percent = sources.lazy
        .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        .compactMap { description -> Int? in
            guard let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int,
                  maximum > 0
            else {
                return nil
            }
            return current * 100 / maximum
        }
        .first

    return Battery(onBattery: providing == kIOPMBatteryPowerKey, percent: percent)
}

func isBelowCutoff(_ battery: Battery, cutoff: Int) -> Bool {
    guard battery.onBattery, cutoff > 0, let percent = battery.percent else {
        return false
    }
    return percent < cutoff
}
