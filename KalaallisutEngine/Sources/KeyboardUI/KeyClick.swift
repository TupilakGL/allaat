#if canImport(UIKit)
import UIKit
import AudioToolbox
import AVFoundation

/// The sound a key makes:
///   - `system` ("iOS"): the classic iOS keyboard sounds (key_press_click /
///     _delete / _modifier) — matched by ear against the system keyboard on
///     an iPhone Air (iOS 27) at a −10 dBFS peak;
///   - `new`: iOS 27's newer keyboard sounds (keyboard_press_normal /
///     _delete / _clear), fuller and longer, at the same level;
///   - `soft`: Allaat's own deep, dull, quiet thock in the spirit of the
///     Windows Phone keyboard, synthesised from scratch
///     (tools/sounds/make_clicks.py), not a recording;
///   - `off`.
///
/// All are played as system sounds, so they follow the ring/silent switch.
/// `UIDevice.playInputClick()` stays silent for a keyboard whose input view
/// is not itself the audio-feedback view, and the iOS files as stored are
/// quieter than the system keyboard plays them (the classic click as sound
/// 1104 sounded faint; the newer files peak at −23 dBFS). So they are read
/// from the phone's own system folder, brought to −10 dBFS in a copy in the
/// keyboard's temporary storage — nothing of Apple's ships in the app — and
/// played from there; if that fails, sounds 1104 / 1155 / 1156 as they are.
/// iOS lets a keyboard play sounds only with Full Access; without it the
/// keyboard tries `playInputClick()`.
public enum KeyClick: String, CaseIterable, Sendable {
    case system, new, soft, off

    public enum Kind: String, Sendable { case key, space, delete }

    /// The stored setting, with the dropped "deep" read as Soft.
    public static func from(_ setting: String) -> KeyClick {
        setting == "deep" ? .soft : KeyClick(rawValue: setting) ?? .system
    }

    /// Set by the keyboard from `hasFullAccess`; the app may always play.
    @MainActor public static var canPlaySounds = true

    /// Peak level of the iOS sounds, in dBFS (matched by ear; see above).
    private static let systemLevel: Float = -10

    /// The iOS files for each kind of key.
    private var systemFiles: [(Kind, String)]? {
        switch self {
        case .system: return [(.key, "key_press_click"), (.delete, "key_press_delete"), (.space, "key_press_modifier")]
        case .new: return [(.key, "keyboard_press_normal"), (.delete, "keyboard_press_delete"), (.space, "keyboard_press_clear")]
        default: return nil
        }
    }

    @MainActor public func play(_ kind: Kind) {
        switch self {
        case .off: return
        case .system, .new:
            guard Self.canPlaySounds else { return UIDevice.current.playInputClick() }
            if let id = Self.loudIDs[self]?[kind] { return AudioServicesPlaySystemSound(id) }
            // until the copies are ready, or if they could not be made
            AudioServicesPlaySystemSound(kind == .delete ? 1155 : kind == .space ? 1156 : 1104)
        case .soft:
            AudioServicesPlaySystemSound(Self.soundID("\(rawValue)-\(kind.rawValue)"))
        }
    }

    /// Loads this style's sounds now, so the first key press is not late.
    @MainActor public func preload() {
        if let files = systemFiles { return Self.prepare(self, files) }
        guard self == .soft else { return }
        for k in [Kind.key, .space, .delete] { _ = Self.soundID("\(rawValue)-\(k.rawValue)") }
    }

    // MARK: - the iOS sounds, brought up to level

    @MainActor private static var loudIDs: [KeyClick: [Kind: SystemSoundID]] = [:]
    @MainActor private static var preparing: Set<KeyClick> = []

    @MainActor private static func prepare(_ style: KeyClick, _ files: [(Kind, String)]) {
        guard loudIDs[style] == nil, !preparing.contains(style) else { return }
        preparing.insert(style)
        let level = systemLevel
        DispatchQueue.global(qos: .userInitiated).async {
            var made: [(Kind, URL)] = []
            for (kind, name) in files {
                if let url = louder(systemRoot + "/System/Library/Audio/UISounds/\(name).caf", name: name, level: level) {
                    made.append((kind, url))
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    var ids: [Kind: SystemSoundID] = [:]
                    for (kind, url) in made {
                        var id: SystemSoundID = 0
                        if AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr { ids[kind] = id }
                    }
                    loudIDs[style] = ids
                    preparing.remove(style)
                }
            }
        }
    }

    /// Where iOS's system files are: "/" on a device, the runtime root in
    /// the simulator.
    private nonisolated static var systemRoot: String {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        #else
        return ""
        #endif
    }

    /// A copy of the system sound at `path`, its peak brought to `level` dBFS.
    private nonisolated static func louder(_ path: String, name: String, level: Float) -> URL? {
        guard let input = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let buf = AVAudioPCMBuffer(pcmFormat: input.processingFormat,
                                         frameCapacity: AVAudioFrameCount(input.length)),
              (try? input.read(into: buf)) != nil, let ch = buf.floatChannelData else { return nil }
        let frames = Int(buf.frameLength), channels = Int(buf.format.channelCount)
        var peak: Float = 0
        for c in 0..<channels { for i in 0..<frames { peak = max(peak, abs(ch[c][i])) } }
        guard peak > 0 else { return nil }
        let gain = min(powf(10, level / 20) / peak, 16)     // at most +24 dB
        for c in 0..<channels { for i in 0..<frames { ch[c][i] *= gain } }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("allaat-\(name)\(Int(level)).caf")
        try? FileManager.default.removeItem(at: out)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM,
                                       AVSampleRateKey: buf.format.sampleRate,
                                       AVNumberOfChannelsKey: channels,
                                       AVLinearPCMBitDepthKey: 16,
                                       AVLinearPCMIsFloatKey: false,
                                       AVLinearPCMIsBigEndianKey: false]
        do {
            let file = try AVAudioFile(forWriting: out, settings: settings,
                                       commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buf)
        } catch { return nil }
        return out
    }

    // MARK: - Allaat's own sounds

    @MainActor private static var ids: [String: SystemSoundID] = [:]

    @MainActor private static func soundID(_ name: String) -> SystemSoundID {
        if let id = ids[name] { return id }
        var id: SystemSoundID = 0
        if let url = Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Sounds") {
            AudioServicesCreateSystemSoundID(url as CFURL, &id)
        }
        ids[name] = id
        return id
    }
}
#endif
