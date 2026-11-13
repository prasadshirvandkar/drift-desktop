import Foundation
import IOKit.ps

/// Whether the Mac runs on its battery, and whether Low Power Mode is on.
enum PowerSource {
    static var current: TabFreezePolicy.Power {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let type = info.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeUnretainedValue() as String? }
        return .init(onBattery: type == kIOPMBatteryPowerKey, lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}
