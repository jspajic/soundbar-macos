import Foundation

/// Demo mode: launch with `-SoundBarDemo YES` to show made-up but realistic
/// values without touching Bluetooth. Used for README screenshots, so nothing
/// personal (serial number, battery history) ends up in them.
///
///     open SoundBar.app --args -SoundBarDemo YES -SoundBarTab eq
enum Demo {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "SoundBarDemo") }

    /// `-SoundBarTab sound|eq|controls|settings` picks the tab the popover
    /// opens on (handy for taking one screenshot per tab).
    static var initialTab: String? { UserDefaults.standard.string(forKey: "SoundBarTab") }

    static let deviceName = "soundcore Liberty 5 Pro"

    static var state: DeviceState {
        var s = DeviceState()
        s.leftBattery = Battery(level: 82)
        s.rightBattery = Battery(level: 78)
        s.caseBattery = Battery(level: 64, isCharging: true)
        s.leftFirmware = "05.54"
        s.rightFirmware = "05.54"
        s.caseFirmware = "01.54"
        s.serialNumber = "1203DEMO00000000"
        s.eqPreset = .custom
        s.customEQ = [3, 2, 0.5, -1, -0.5, 1, 2.5, 3.5]
        s.soundMode = SoundMode(ambient: .noiseCancelling, noiseCancelling: .manual,
                                manualLevel: 4, transport: .airplane)
        for side in EarSide.allCases {
            s.buttons[ButtonKey(side: side, gesture: .singleTap)] = .playPause
            s.buttons[ButtonKey(side: side, gesture: .doubleTap)] = side == .left ? .previousTrack : .nextTrack
            s.buttons[ButtonKey(side: side, gesture: .tripleTap)] = .voiceAssistant
            s.buttons[ButtonKey(side: side, gesture: .longPress)] = .noiseControl
        }
        s.autoPowerOff = .thirtyMinutes
        s.touchSensitivity = .medium
        s.switches = [
            .touchTone: true, .lowBatteryPrompt: true, .wearingTone: false,
            .touchLock: false, .ldac: true, .multipoint: true, .wearDetection: true,
            .windNoise: true, .easyChat: false, .soundField: true,
        ]
        return s
    }
}
