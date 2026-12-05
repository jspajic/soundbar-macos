import SwiftUI

// Display names and SF Symbols for the protocol enums. Kept out of Protocol/
// because they're UI concerns (and Protocol/ is shared with the test package).

extension AmbientMode {
    var title: String {
        switch self {
        case .noiseCancelling: "Noise Cancelling"
        case .transparency: "Transparency"
        case .normal: "Off"
        case .adaptive: "Adaptive"
        }
    }

    var shortTitle: String {
        switch self {
        case .noiseCancelling: "Cancel"
        case .transparency: "Aware"
        case .normal: "Off"
        case .adaptive: "Adaptive"
        }
    }

    var symbol: String {
        switch self {
        case .noiseCancelling: "waveform.badge.minus"
        case .transparency: "ear.badge.waveform"
        case .normal: "speaker.wave.2"
        case .adaptive: "wand.and.sparkles"
        }
    }

    /// Order shown in the UI.
    static let displayOrder: [AmbientMode] = [.noiseCancelling, .adaptive, .transparency, .normal]
}

extension NoiseCancellingMode {
    var title: String {
        switch self {
        case .manual: "Manual"
        case .transportation: "Transport"
        }
    }
}

extension TransportType {
    var title: String { self == .airplane ? "Airplane" : "Car" }
    var symbol: String { self == .airplane ? "airplane" : "car" }
}

extension Gesture {
    var title: String {
        switch self {
        case .singleTap: "Single tap"
        case .doubleTap: "Double tap"
        case .tripleTap: "Triple tap"
        case .longPress: "Press & hold"
        }
    }
}

extension ButtonAction {
    var title: String {
        switch self {
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .previousTrack: "Previous track"
        case .nextTrack: "Next track"
        case .noiseControl: "Noise control"
        case .voiceAssistant: "Voice assistant"
        case .playPause: "Play / pause"
        case .aiTranslation: "AI translation"
        case .ankerVoiceAssistant: "Anker assistant"
        case .none: "None"
        }
    }
}

extension EQPreset {
    var title: String {
        switch self {
        case .balanced: "Balanced"
        case .clearVocals: "Clear Vocals"
        case .powerfulBass: "Powerful Bass"
        case .calmAndSoothing: "Calm and Soothing"
        case .signature: "Soundcore Signature"
        case .custom: "Custom"
        case .unknown(let id): "Preset #\(id)"
        }
    }
}

extension AutoPowerOff {
    var title: String {
        switch self {
        case .tenMinutes: "10 minutes"
        case .twentyMinutes: "20 minutes"
        case .thirtyMinutes: "30 minutes"
        case .sixtyMinutes: "1 hour"
        case .never: "Never"
        }
    }
}

extension TouchSensitivity {
    var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

extension Switch {
    var title: String {
        switch self {
        case .touchTone: "Touch tone"
        case .lowBatteryPrompt: "Low battery prompt"
        case .wearingTone: "Wearing tone"
        case .touchLock: "Lock touch controls"
        case .ldac: "LDAC (high-res audio)"
        case .multipoint: "Multipoint connection"
        case .wearDetection: "Wear detection"
        case .windNoise: "Wind noise reduction"
        case .easyChat: "Easy Chat"
        case .soundField: "Spatial audio"
        }
    }

    var subtitle: String? {
        switch self {
        case .ldac: "Better quality, more battery use. Macs play AAC, so this matters for other devices."
        case .multipoint: "Stay connected to two devices at once."
        case .wearDetection: "Pause when you take an earbud out."
        case .easyChat: "Lower volume when you start talking."
        case .windNoise: "The earbuds don't report this one, so it can't be shown accurately."
        default: nil
        }
    }
}

extension Battery {
    var color: Color {
        switch level {
        case ...10: .red
        case ...20: .orange
        default: .green
        }
    }
}
