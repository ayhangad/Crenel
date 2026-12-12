import Foundation

// Replay Meet detection without opening a browser, calendar, microphone or tap.
private final class Reader: AudioProcessSnapshotReading, @unchecked Sendable {
    enum Sample { case active, idle, missing, error }
    private let lock = NSLock()
    private var sample: Sample = .active
    func set(_ value: Sample) { lock.withLock { sample = value } }

    func readSnapshots() throws -> [AudioProcessSnapshot] {
        let value = lock.withLock { sample }
        switch value {
        case .error: throw CoreAudioProcessMonitorError.propertyRead(selector: 0, status: -1)
        case .missing: return []
        case .active, .idle:
            return [
                AudioProcessSnapshot(
                    audioObjectID: 20, processID: 84,
                    bundleIdentifier: "com.google.Chrome", isRunningInput: value == .active,
                    isRunningOutput: value == .active)
            ]
        }
    }
}

private struct Adapter: MeetingClientAdapting {
    let visible: Bool
    func inspect(
        processID: Int32, bundleIdentifier: String?,
        promptForAccessibility: Bool
    ) -> MeetingClientSnapshot? {
        MeetingClientSnapshot(
            clientID: .googleMeetChrome, processID: processID,
            availability: visible ? .available : .clientUnavailable,
            meetingWindowPresent: visible, callControlsPresent: visible,
            microphoneState: visible ? .open : .unknown)
    }
}

private actor Observer {
    private var policy = MeetingSessionLifecyclePolicy()
    private var recording = false
    private var last: MeetingSession?
    func startRecording() { recording = true }

    func receive(_ snapshot: MeetingSessionDetectionSnapshot) {
        last = snapshot.session
        _ = policy.evaluate(snapshot.session, isRecording: recording, canOfferRecording: !recording)
    }

    func summary() -> String {
        let prompt: String
        switch policy.activePrompt {
        case .autoStop: prompt = "autoStop"
        case .endConfirmation: prompt = "ask"
        case .recordingOffer: prompt = "offer"
        case nil: prompt = "none"
        }
        return "\(last?.state.rawValue ?? "-")/\(prompt)"
    }
}

@main
private enum Replay {
    static func main() async {
        let url = URL(string: "https://meet.google.com/abc-defg-hij")!
        let now = Date()
        // Exercise the same release-optimized Join path that used to trap
        // on a reversed range, without opening external URLs.
        let joins = MeetingSessionCoordinator(
            audioProcessMonitor: CoreAudioProcessMonitor(reader: Reader(), pollingInterval: nil),
            clientAdapter: Adapter(visible: false))
        await joins.start { _ in }
        for _ in 0..<500 {
            for duration in [-60.0, 0, 1800] {
                let event = Meeting(title: "Test", startDate: now,
                                    endDate: now.addingTimeInterval(duration), meetingURL: url)
                await joins.updateCalendarMeeting(event, at: now)
                await joins.recordJoinAction(meeting: event, url: url, at: now)
                precondition(event.contains(now) == (duration >= 0))
            }
        }
        await joins.stop()

        print("calendar controls sample before during recovered")
        for context in ["none", "current", "future"] {
            for visible in [false, true] {
                for sample in [Reader.Sample.active, .idle, .missing, .error] {
                    let reader = Reader()
                    let monitor = CoreAudioProcessMonitor(reader: reader, pollingInterval: nil)
                    let coordinator = MeetingSessionCoordinator(
                        audioProcessMonitor: monitor,
                        clientAdapter: Adapter(visible: visible))
                    let observer = Observer()
                    await coordinator.start { await observer.receive($0) }
                    if context != "none" {
                        let event = Meeting(
                            title: "Test",
                            startDate: now.addingTimeInterval(context == "current" ? -60 : 3600),
                            endDate: now.addingTimeInterval(5400), meetingURL: url)
                        await coordinator.updateCalendarMeeting(event, at: now)
                        if context == "current" {
                            await coordinator.recordJoinAction(meeting: event, url: url, at: now)
                        }
                    }
                    await observer.startRecording()
                    await coordinator.recordingStarted()
                    let start = await observer.summary()
                    reader.set(sample)
                    await coordinator.refresh()
                    let during = await observer.summary()
                    reader.set(.active)
                    await coordinator.refresh()
                    let recovered = await observer.summary()
                    print(context, visible ? "UI" : "noUI", sample, start, during, recovered)
                    precondition(start == "recording/none" && !during.contains("autoStop")
                                 && recovered == "recording/none")
                    await coordinator.stop()
                }
            }
        }
    }
}
