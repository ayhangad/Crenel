import SwiftUI

struct DesktopSidebar: View {
    let actions: DesktopActions
    @ObservedObject var navigation: DesktopNavigation
    let openSettings: (SettingsCategory) -> Void
    @EnvironmentObject private var appState: AppState
    @AppStorage("driveLight") private var light = false
    @State private var showSystems = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { openSettings(.general) } label: {
                HStack(spacing: 9) {
                    HudAppTile(size: 29)
                    Text("Crenel").font(.system(size: 17, weight: .semibold))
                }.padding(6)
            }.buttonStyle(DriveRowStyle(contained: true)).help("About Crenel")
            Button { navigation.searching = true } label: {
                HStack {
                    HudIcon(.search, size: 16)
                    Text("Search")
                    Spacer()
                    Text("⌘ K")
                }.hud(.meta).padding(.horizontal, 12).frame(height: 34)
                    .background(Hud.Ink.field, in: Capsule())
            }.buttonStyle(DriveRowStyle(contained: true))
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach([DesktopSection.today, .meetings, .tasks, .dictation]) { section in
                            item(section, onPlate: true).hudPlateItem(section)
                        }
                    }
                    .hudPlate(navigation.section, in: RoundedRectangle(cornerRadius: Hud.Layout.hitRadius, style: .continuous))
                    if !appState.storedMeetings.isEmpty {
                        Text("Recent meetings").hud(.meta).padding(.leading, 12).padding(.top, 21)
                        ForEach(appState.storedMeetings.prefix(3)) { meeting in
                            let selected = navigation.section == .meetings && navigation.selectedMeeting == meeting.id
                            Button {
                                navigation.selectedMeeting = meeting.id
                                navigation.section = .meetings
                            } label: {
                                HStack(spacing: 12) {
                                    HudIcon(.transcript, size: 16).foregroundStyle(selected ? Hud.Ink.signal : Hud.Ink.ink3)
                                    Text(meeting.title).lineLimit(1).hud(.label, selected ? Hud.Ink.ink1 : Hud.Ink.ink2)
                                    Spacer(minLength: 0)
                                }.padding(.horizontal, 12).frame(height: 33)
                            }.buttonStyle(DriveRowStyle(selected: selected, contained: true))
                        }
                    }
                }
            }.scrollIndicators(.hidden)
            if case .recording(let start) = appState.meetingFlow, navigation.section != .today {
                DesktopRecordingCard(actions: actions, startedAt: start)
            } else {
                systems
            }
            HStack {
                item(.settings)
                Button { light.toggle() } label: { HudIcon(light ? .moon : .sun, size: 16) }
                    .buttonStyle(HudButtonStyle(kind: .icon)).help("Toggle appearance")
            }
        }
        .padding(.top, 54).padding(.horizontal, 14).padding(.bottom, 14)
        .frame(width: Hud.Window.sidebarWidth)
        .background(LinearGradient(colors: [Hud.Layer.sidebar, Hud.Layer.window], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .trailing) { Rectangle().fill(Hud.Layer.ring).frame(width: 1) }
    }

    /// `onPlate`: the list draws the selection, one plate that moves between its items.
    private func item(_ section: DesktopSection, onPlate: Bool = false) -> some View {
        let selected = navigation.section == section
        return Button {
            if section == .meetings { navigation.selectedMeeting = nil }
            navigation.section = section
        } label: {
            HStack(spacing: 12) {
                HudIcon(section.glyph, size: 16, solid: selected)
                    .foregroundStyle(selected ? Hud.Ink.signal : Hud.Ink.ink2)
                Text(section.title).font(.system(size: 14, weight: selected ? .semibold : .medium))
                Spacer(minLength: 0)
                if section == .tasks { Text("\(appState.activeTaskCount)").hud(.meta) }
            }.padding(.horizontal, 12).frame(height: 38)
        }.buttonStyle(DriveRowStyle(selected: selected && !onPlate, contained: true))
            .animation(Hud.Motion.touch, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var systems: some View {
        let all = DesktopSystem.all(appState)
        let summary = DesktopSystem.summary(all)
        return Button { showSystems = true } label: {
            HStack(spacing: 8) {
                HudStatusWord(summary.status, summary.title)
                Spacer(minLength: 0)
                HudIcon(.chevronRight, size: Hud.Size.smallIcon).foregroundStyle(Hud.Ink.ink4)
            }
            .lineLimit(1).padding(.horizontal, 12).frame(height: 38)
        }
        .buttonStyle(DriveRowStyle(contained: true))
        .help("System status")
        .popover(isPresented: $showSystems) {
            VStack(alignment: .leading) {
                Text("System status").hud(.hero).padding(.bottom, 8)
                ForEach(all) { system in
                    Button {
                        showSystems = false
                        openSettings(system.category)
                    } label: {
                        HStack {
                            HudIcon(system.glyph, size: 16)
                            Text(system.help)
                            Spacer()
                            HudIcon(.chevronRight)
                        }.padding(.horizontal, 10).frame(height: 34)
                    }.buttonStyle(DriveRowStyle(contained: true)).padding(.horizontal, -10)
                }
                DesktopClock { now in
                    let week = DesktopStats.week(meetings: appState.storedMeetings, now: now)
                    LabeledContent("Recorded this week", value: DesktopFormat.tape(week.reduce(0) { $0 + $1.seconds }))
                    HStack(alignment: .bottom) {
                        ForEach(week, id: \.date) { day in
                            VStack(spacing: 4) {
                                let count = DesktopStats.stackCells(day.seconds, week: week)
                                Capsule().fill(day.isToday ? Hud.Ink.signal : Hud.Ink.ink3)
                                    .frame(width: 12, height: CGFloat(count * 4))
                                Text(day.label).hud(.micro)
                            }
                            .frame(maxWidth: .infinity)
                            .help(DesktopFormat.tape(day.seconds))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(day.label), \(DesktopFormat.tape(day.seconds))")
                        }
                    }.padding(.bottom, 6)
                    let daily = appState.dictationDailyWords
                    let words = max(daily.words(on: now), DesktopStats.dictationToday(appState.dictationHistory, now: now).words)
                    LabeledContent("Words dictated today", value: "\(words)")
                    if let median = DesktopStats.usualDictationWords(daily, now: now) {
                        LabeledContent("Typical day", value: "\(Int(median.rounded())) words")
                    }
                }
            }.padding(22).frame(width: 370)
        }
    }
}

struct DriveSearch: View {
    @ObservedObject var navigation: DesktopNavigation
    @ObservedObject var index: DesktopMeetingIndex
    @EnvironmentObject private var appState: AppState
    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Search Crenel").hud(.hero)
                Spacer()
                HudIconButton(.close, help: "Close") { navigation.searching = false }
            }
            DesktopSearchField(text: $query, prompt: "Meetings, tasks, pages…", focus: $focused)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(DesktopSection.allCases.filter { matches($0.title) }) { page in
                        result(page.title, page.glyph) {
                            if page == .meetings { navigation.selectedMeeting = nil }
                            navigation.section = page
                        }
                    }
                    ForEach(DesktopMeetingSearch.filter(appState.storedMeetings, query: query, transcripts: index.entries.mapValues(\.haystack))) { meeting in
                        result(meeting.title, .transcript) {
                            navigation.selectedMeeting = meeting.id
                            navigation.section = .meetings
                        }
                    }
                    ForEach(appState.tasks.filter { matches($0.title) }) { task in
                        result(task.title, .queue) {
                            navigation.section = .tasks
                            navigation.editingTask = task
                        }
                    }
                }
            }
        }.padding(22).frame(width: 450, height: 510).background(Hud.Layer.sheet)
        .onAppear { focused = true }
    }

    private func matches(_ value: String) -> Bool { query.isEmpty || value.localizedStandardContains(query) }

    private func result(_ title: String, _ icon: HudGlyph, action: @escaping () -> Void) -> some View {
        Button {
            navigation.searching = false
            action()
        } label: {
            HStack(spacing: 12) {
                HudIcon(icon, size: 16)
                Text(title).lineLimit(1)
                Spacer()
            }.padding(10)
        }.buttonStyle(DriveRowStyle(contained: true))
    }
}

/// The live card (`.well`) under the rail while recording: the notch's instruments, smaller.
private struct DesktopRecordingCard: View {
    let actions: DesktopActions
    @Environment(\.crenelActions) private var controls
    private var captureStatus: RecordingCaptureStatus { appState.liveTelemetry.recordingCaptureStatus }
    private var paused: Bool { captureStatus.isPaused }
    let startedAt: Date
    @EnvironmentObject private var appState: AppState
    @Environment(\.desktopFixedNow) private var fixedNow
    @State private var showsScreenshotSaved = false

    var body: some View {
        VStack(alignment: .leading, spacing: Hud.Layout.block) {
            HStack(spacing: 12) {
                HudLamp(paused ? .amber : .red, form: .dot, loop: fixedNow == nil && !paused ? .pulse : .steady).frame(width: 13)
                Text(paused ? "Paused" : "Recording").hudTrimmed(.label, Hud.Ink.ink1)
                Spacer(minLength: 4)
                HudLadder(level: level, quiet: !micOpen && level < 0.02).desktopInline()
            }
            HStack(alignment: .firstTextBaseline) {
                elapsed
                Spacer(minLength: 8)
                if let title {
                    Text(verbatim: title).hudTrimmed(.meta).truncationMode(.tail)
                }
            }
            if !paused, let issue = captureStatus.attentionMessage {
                Text(verbatim: issue).hud(.meta, Hud.Ink.signal).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                HudIconButton(.screenshot, framed: true, small: true,
                              tint: showsScreenshotSaved ? Hud.Ink.ok : nil,
                              help: "Screenshot every screen and link it to what’s being said",
                              action: controls.takeScreenshot)
                Spacer(minLength: 0)
                HudIconButton(paused ? .play : .pause, framed: true, small: true,
                              help: paused ? "Resume recording" : "Pause recording", action: controls.togglePause)
                HudIconButton(micOpen ? .mic : .micOff, framed: true, small: true,
                              help: appState.meetingMicrophoneGate?.nextManualState == .closed
                                  ? "Turn your mic off (⌥⌘M)" : "Turn your mic on (⌥⌘M)", action: actions.toggleMicrophone)
                    .disabled(paused)
                Button(action: actions.stopRecording) {
                    HStack(spacing: 5) {
                        HudIcon(.stop, size: 12).foregroundStyle(Hud.Ink.live)
                        Text("Stop")
                    }
                }
                .buttonStyle(HudButtonStyle(kind: .primary, size: .small))
                .fixedSize()
                .accessibilityLabel("Stop recording")
            }
        }
        .padding(12)
        .background(Hud.Ink.field, in: .rect(cornerRadius: 13))
        .task(id: appState.recordingScreenshotSavedAt) {
            guard let savedAt = appState.recordingScreenshotSavedAt else {
                showsScreenshotSaved = false
                return
            }
            let remaining = 2 - (fixedNow ?? Date()).timeIntervalSince(savedAt)
            guard remaining > 0 else {
                showsScreenshotSaved = false
                return
            }
            showsScreenshotSaved = true
            try? await Task.sleep(for: .seconds(remaining))
            showsScreenshotSaved = false
        }
    }

    @ViewBuilder private var elapsed: some View {
        if let fixedNow {
            Text(DesktopFormat.length(fixedNow.timeIntervalSince(startedAt))).monospacedDigit()
        } else {
            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                Text(DesktopFormat.length(context.date.timeIntervalSince(startedAt))).monospacedDigit()
            }
        }
    }

    private var micOpen: Bool { !paused && (appState.meetingMicrophoneGate?.permitsAudio ?? true) }

    private var level: Double {
        Double(max(captureStatus.microphone.level, captureStatus.systemAudio.level))
    }

    /// The calendar meeting this recording belongs to, when there is exactly one candidate.
    private var title: String? {
        RecordingMeetingContext.resolve(meetings: appState.upcomingMeetings, session: nil, now: fixedNow ?? Date())?.title
    }
}
