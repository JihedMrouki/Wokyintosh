import AppKit
import CoreAudio
import Foundation

/// Detects whether a browser is actually producing sound right now, using
/// CoreAudio process taps (macOS 14.2+). Each tapped app gets a small private
/// aggregate device whose IO callback measures the signal; with `tapautostart`
/// the cost is near zero when nothing plays. Taps are created with
/// `CATapUnmuted`, so nothing the user hears is muted or rerouted.
@available(macOS 14.2, *)
final class AudioTapMonitor {
    static let shared = AudioTapMonitor()

    /// Bundle ID whose audio we want -> the bundle ID(s) that actually render
    /// the sound. Safari plays audio in the WebKit GPU process.
    private static let audioBundleMapping: [String: String] = [
        "com.apple.Safari": "com.apple.WebKit.GPU",
        "com.google.Chrome": "com.google.Chrome",
        "company.thebrowser.Browser": "company.thebrowser.Browser",
        "company.thebrowser.dia": "company.thebrowser.dia",
        "com.microsoft.edgemac": "com.microsoft.edgemac",
        "com.brave.Browser": "com.brave.Browser",
        "com.operasoftware.Opera": "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi": "com.vivaldi.Vivaldi"
    ]

    private final class TapEntry {
        let audioBundleID: String
        var tapID: AudioObjectID = 0
        var aggregateID: AudioDeviceID = 0
        var ioProcID: AudioDeviceIOProcID?
        var processIDs: [AudioObjectID] = []
        let level = LevelBox()
        var failed = false

        init(audioBundleID: String) {
            self.audioBundleID = audioBundleID
        }
    }

    /// Thread-safe peak/sound-time tracker fed by the realtime IO callback.
    private final class LevelBox: @unchecked Sendable {
        private let lock = NSLock()
        private var lastSoundTime: TimeInterval = 0

        func record(peak: Float) {
            guard peak > Self.silenceThreshold else { return }
            lock.lock()
            lastSoundTime = Date().timeIntervalSince1970
            lock.unlock()
        }

        func isAudible(window: TimeInterval) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return lastSoundTime > 0 && Date().timeIntervalSince1970 - lastSoundTime <= window
        }

        static let silenceThreshold: Float = 0.003
        static let audibleWindow: TimeInterval = 2.5
    }

    private var entries: [String: TapEntry] = [:]
    private let stateLock = NSLock()
    private let workQueue = DispatchQueue(label: "wokyintosh.audiotap", qos: .utility)

    enum Audibility {
        case audible
        case silent
        case unknown // no tap (not yet created, or creation failed)
    }

    // MARK: - Public API

    /// Lazily creates (or refreshes) the tap for a running app.
    func ensureTap(bundleID: String) {
        workQueue.async { [weak self] in
            self?.ensureTapSync(bundleID: bundleID)
        }
    }

    func audibility(bundleID: String) -> Audibility {
        let audioBundleID = Self.audioBundleMapping[bundleID] ?? bundleID
        stateLock.lock()
        let entry = entries[audioBundleID]
        stateLock.unlock()

        guard let entry, !entry.failed, entry.tapID != 0, entry.aggregateID != 0 else {
            return .unknown
        }
        return entry.level.isAudible(window: LevelBox.audibleWindow) ? .audible : .silent
    }

    func stop() {
        workQueue.async { [weak self] in
            guard let self else { return }
            stateLock.lock()
            let all = Array(self.entries.values)
            self.entries.removeAll()
            stateLock.unlock()
            for entry in all {
                self.teardown(entry: entry)
            }
        }
    }

    // MARK: - Tap lifecycle (work queue only)

    private func ensureTapSync(bundleID: String) {
        let audioBundleID = Self.audioBundleMapping[bundleID] ?? bundleID

        stateLock.lock()
        let existing = entries[audioBundleID]
        stateLock.unlock()

        let processIDs = audioProcessIDs(bundleID: audioBundleID)

        // The web process set hasn't changed — nothing to do.
        if let existing, !existing.failed, existing.processIDs == processIDs, !processIDs.isEmpty {
            return
        }

        // Rebuild the tap against the current process objects.
        if let existing {
            teardown(entry: existing)
        }

        stateLock.lock()
        entries.removeValue(forKey: audioBundleID)
        stateLock.unlock()

        guard !processIDs.isEmpty else { return }

        guard let tap = createTap(processIDs: processIDs, audioBundleID: audioBundleID) else {
            let entry = TapEntry(audioBundleID: audioBundleID)
            entry.failed = true
            stateLock.lock()
            entries[audioBundleID] = entry
            stateLock.unlock()
            return
        }

        stateLock.lock()
        entries[audioBundleID] = tap
        stateLock.unlock()
    }

    private func teardown(entry: TapEntry) {
        if let ioProcID = entry.ioProcID, entry.aggregateID != 0 {
            AudioDeviceStop(entry.aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(entry.aggregateID, ioProcID)
        }
        if entry.aggregateID != 0 {
            AudioHardwareDestroyAggregateDevice(entry.aggregateID)
        }
        if entry.tapID != 0 {
            AudioHardwareDestroyProcessTap(entry.tapID)
        }
        entry.ioProcID = nil
        entry.aggregateID = 0
        entry.tapID = 0
    }

    // MARK: - Process enumeration

    private func audioProcessIDs(bundleID: String) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(0x70727323), // kAudioHardwarePropertyProcessObjectList
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard
            AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
        else { return [] }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        var size2 = size
        guard
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size2, &ids) == noErr
        else { return [] }

        var matched: [AudioObjectID] = []
        for id in ids {
            var bundleAddress = AudioObjectPropertyAddress(
                mSelector: AudioObjectPropertySelector(0x70626964), // kAudioProcessPropertyBundleID
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            // The HAL hands back a +1 CFString; take ownership so it is released.
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundle: Unmanaged<CFString>?
            let status = withUnsafeMutablePointer(to: &bundle) {
                AudioObjectGetPropertyData(id, &bundleAddress, 0, nil, &bundleSize, $0)
            }
            guard status == noErr, let owned = bundle?.takeRetainedValue() else { continue }
            if (owned as String) == bundleID {
                matched.append(id)
            }
        }
        return matched
    }

    // MARK: - Tap + aggregate creation

    private func createTap(processIDs: [AudioObjectID], audioBundleID: String) -> TapEntry? {
        let description = CATapDescription(stereoMixdownOfProcesses: processIDs)
        description.name = "Wokyintosh — \(audioBundleID)"
        description.muteBehavior = .unmuted
        let uuid = NSUUID()
        description.uuid = uuid as UUID

        var tapID = AudioObjectID(0)
        let tapStatus = AudioHardwareCreateProcessTap(description, &tapID)
        guard tapStatus == noErr, tapID != 0 else { return nil }

        let entry = TapEntry(audioBundleID: audioBundleID)
        entry.tapID = tapID
        entry.processIDs = processIDs

        let aggregateDescription: [String: Any] = [
            "name": "Wokyintosh — \(audioBundleID)",
            "uid": "woky.tap.\(uuid.uuidString)",
            "private": true,
            "tapautostart": true,
            "taps": [
                [
                    "uid": uuid.uuidString,
                    "drift": 1,
                    "drift quality": 0
                ]
            ]
        ]

        var aggregateID = AudioDeviceID(0)
        let aggregateStatus = AudioHardwareCreateAggregateDevice(
            aggregateDescription as CFDictionary,
            &aggregateID
        )
        guard aggregateStatus == noErr, aggregateID != 0 else {
            AudioHardwareDestroyProcessTap(tapID)
            return nil
        }
        entry.aggregateID = aggregateID

        var ioProcID: AudioDeviceIOProcID?
        let levelBox = entry.level
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, nil) {
            _, inputData, _, _, _ in
            var peak: Float = 0
            for audioBuffer in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData)) {
                guard let data = audioBuffer.mData else { continue }
                let frames = Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
                guard frames > 0 else { continue }
                let samples = data.assumingMemoryBound(to: Float.self)
                var localPeak: Float = 0
                for i in 0..<frames { localPeak = max(localPeak, abs(samples[i])) }
                if localPeak > peak { peak = localPeak }
            }
            levelBox.record(peak: peak)
        }
        guard ioStatus == noErr, let created = ioProcID else {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tapID)
            return nil
        }
        entry.ioProcID = created

        guard AudioDeviceStart(aggregateID, created) == noErr else {
            AudioDeviceDestroyIOProcID(aggregateID, created)
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tapID)
            return nil
        }

        return entry
    }
}
