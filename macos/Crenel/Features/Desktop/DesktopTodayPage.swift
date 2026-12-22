import SwiftUI

/// Where a stored recording stands, as the lists print it.
enum DesktopMeetingState: Equatable {
    case ready, processing, failed, transcriptOnly, notTranscribed

    @MainActor
    static func resolve(_ meeting: StoredMeeting, jobs: [ProcessingJob]) -> DesktopMeetingState {
        if jobs.contains(where: { $0.meetingID == meeting.id && $0.state != .failed }) { return .processing }
        switch meeting.processingStatus {
        case .failed: return .failed
        case .processing: return .processing
        case .recorded: return .notTranscribed
        case .completed: return meeting.summaryNeedsAttention == true ? .transcriptOnly : .ready
        }
    }
}

// MARK: - Today

struct DesktopTodayPage: View {
    let actions: DesktopActions
    @ObservedObject var navigation: DesktopNavigation
    @EnvironmentObject private var appState: AppState

    var body: some View {
        DesktopClock { now in
            DrivePage {
                DesktopToolbar(title: "Today", meta: DesktopFormat.format(now, "EEEE, MMMM d")) {
                    if !appState.meetingFlow.isRecording {
                        HudButton("Record", lamp: .red, action: actions.startRecording)
                            .disabled(appState.requiresTerminationConfirmation)
                    }
                }
                if case .recording(let start) = appState.meetingFlow {
                    LiveRecordingSurface(memory: appState.todayFlowMemory, startedAt: start, ignite: false,
                                         onToggleMicrophone: actions.toggleMicrophone, onStop: actions.stopRecording,
                                         onDelete: nil, showsLiveLines: false).driveHero(compact: false)
                    DesktopLiveTranscript(feed: appState.liveTranscript)
                }
                DriveAgenda(agenda: TodayAgenda(events: appState.upcomingMeetings, now: now), now: now, compact: false,
                            state: TodayCalendarState(enabled: appState.isCalendarEnabled, access: appState.calendarAccessState,
                                                      snapshot: appState.calendarIntegrationSnapshot),
                            fixes: .live, connect: { navigation.settingsCategory = .calendar; navigation.section = .settings },
                            join: actions.openMeetingURL, record: actions.startRecording,
                            recording: appState.meetingFlow.isRecording)
                DriveTaskList(mode: .today, now: now) { navigation.section = .tasks }
            }
        }
    }
}
