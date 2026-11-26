import Foundation

/// The built-in trackpad's actuator, as Force Click drives it (MultitouchSupport, a private
/// framework that ships with macOS). macOS's own haptics (NSHapticFeedbackManager) are one faint
/// strength; this plays stronger waveforms (HapticStrength). Loaded at run time: where the framework
/// or a function is missing, or the Mac has no Force Touch trackpad, `actuate` returns false and
/// Haptics falls back to macOS's.
@MainActor
enum TrackpadActuator {
    private typealias CreateDefault = @convention(c) () -> Unmanaged<AnyObject>?
    private typealias GetDeviceID = @convention(c) (AnyObject, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias CreateActuator = @convention(c) (UInt64) -> Unmanaged<AnyObject>?
    private typealias Open = @convention(c) (AnyObject) -> Int32
    private typealias Actuate = @convention(c) (AnyObject, Int32, UInt32, Float, Float) -> Int32

    private static let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    /// The open actuator, made on first use; nil once it couldn't be (never tried again).
    private static var actuator: AnyObject?
    private static var actuateFn: Actuate?
    private static var tried = false

    /// Plays waveform `id` (3 a soft tap, 4 a click, 6 a strong click); false where it can't.
    static func actuate(_ id: Int32) -> Bool {
        if !tried { open() }
        guard let actuator, let actuateFn else { return false }
        return actuateFn(actuator, id, 0, 0, 2) == 0
    }

    private static func open() {
        tried = true
        guard let h = dlopen(path, RTLD_NOW),
              let c = dlsym(h, "MTDeviceCreateDefault"), let g = dlsym(h, "MTDeviceGetDeviceID"),
              let a = dlsym(h, "MTActuatorCreateFromDeviceID"), let o = dlsym(h, "MTActuatorOpen"),
              let act = dlsym(h, "MTActuatorActuate") else {
            DriftLog.note("haptics: the trackpad's actuator isn't available; macOS's haptics instead")
            return
        }
        guard let device = unsafeBitCast(c, to: CreateDefault.self)()?.takeRetainedValue() else { return }
        var id: UInt64 = 0
        guard unsafeBitCast(g, to: GetDeviceID.self)(device, &id) == 0,
              let made = unsafeBitCast(a, to: CreateActuator.self)(id)?.takeRetainedValue(),
              unsafeBitCast(o, to: Open.self)(made) == 0 else {
            DriftLog.note("haptics: no Force Touch trackpad to drive; macOS's haptics instead")
            return
        }
        actuator = made
        actuateFn = unsafeBitCast(act, to: Actuate.self)
    }
}
