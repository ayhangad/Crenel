import Foundation

/// Whose calendar someone uses. Crenel reads all of them through the Mac's own calendars.
enum SetupBrand: String, CaseIterable, Identifiable, Sendable {
    case google, notion, outlook, apple

    var id: Self { self }

    var title: String {
        switch self {
        case .google: "Google"
        case .notion: "Notion"
        case .outlook: "Outlook"
        case .apple: "Apple"
        }
    }

    /// The account that carries this calendar to the Mac. Notion Calendar keeps its events
    /// in Google.
    var account: SetupBrand { self == .notion ? .google : self }

    func isServed(by snapshot: CalendarIntegrationSnapshot) -> Bool {
        switch self {
        case .apple: true
        case .google, .notion: snapshot.sources.contains { $0.kind == .google || $0.kind == .calDAV }
        case .outlook: snapshot.sources.contains { $0.kind == .exchange || $0.kind == .calDAV }
        }
    }
}

/// A part of the setup that was left for later. Today offers it until it is done or put away.
enum SetupPart: String, CaseIterable, Sendable {
    case calendar, sound, dictation
}

/// The first run, inside the notch: what Crenel does, then the calendar, the sound of
/// calls and dictation. Each permission is asked by the thing that needs it. Engines, the
/// summary's writer and the notes folder have working defaults and live in Settings.
@MainActor
final class SetupModel: ObservableObject {
    enum Step: String, CaseIterable, Sendable {
        case welcome, calendar, account, sound, dictation, done
    }

    /// Something macOS refused, in place of the step's controls.
    struct Fault: Equatable {
        enum Kind { case refused, failed }
        var kind: Kind
        var title: String
        var message: String
        /// What to ask for again.
        var capability: SetupCapability?
    }

    /// One picture of the welcome story.
    struct Chapter {
        var scene: SetupPicture.Scene?
        var title: String
        var duration: Double
    }

    static let story: [Chapter] = [
        Chapter(scene: nil, title: String(localized: "Welcome to Crenel"), duration: 3),
        Chapter(scene: .day, title: String(localized: "Your day"), duration: 3.9),
        Chapter(scene: .countdown, title: String(localized: "Your next call"), duration: 3.2),
        Chapter(scene: .voices, title: String(localized: "Both sides of the call"), duration: 4.6),
        Chapter(scene: .note, title: String(localized: "Notes when it ends"), duration: 4.6),
        Chapter(scene: .tasks, title: String(localized: "Your tasks"), duration: 4.9)
    ]

    /// Everything the pages reach outside themselves for.
    struct Actions {
        var isGranted: (SetupCapability) -> Bool = { _ in false }
        var obtain: (SetupCapability, NotchAccessRequest.Reason, Bool) async -> Bool = { _, _, _ in false }
        /// What the last calendar reading found; nil before the first one.
        var calendar: () -> CalendarIntegrationSnapshot? = { nil }
        var refreshCalendar: () async -> Void = {}
        var events: () -> [Meeting] = { [] }
        /// Folds the notch and opens Internet Accounts in System Settings.
        var openAccounts: () -> Void = {}
        /// The account came, or nobody waits for it any more; `true` opens the notch again.
        var endAccounts: (Bool) -> Void = { _ in }
        /// The dictation key as it is written on the keyboard.
        var keyLabel: () -> String = { "fn" }
        /// The dictation key practises from now on, without typing anywhere.
        var armTrial: () -> Void = {}
        /// Starts or stops listening; the words come back through `trialEnded`.
        var startTrial: () -> Void = {}
        var stopTrial: () -> Void = {}
        var endTrial: () -> Void = {}
        /// Setup is over; these parts are still open.
        var finish: ([SetupPart]) -> Void = { _ in }
    }

    let stage = SetupStage()
    @Published private(set) var step: Step
    @Published private(set) var fault: Fault?
    /// Where the welcome story is.
    @Published private(set) var chapter = 0
    @Published private(set) var brand: SetupBrand?
    @Published private(set) var isCalendarConnected = false
    @Published private(set) var hasMicrophone = false
    @Published private(set) var hasCallSound = false
    /// Dictation has heard something here.
    @Published private(set) var hasSpoken = false
    @Published private(set) var isListening = false
    /// Every permission dictation needs is there.
    @Published private(set) var canDictate = false

    private let actions: Actions
    /// The steps of this run, in order. `account` belongs to `calendar`.
    private let plan: [Step]
    private var isAsking = false
    /// The dictation key practises.
    private var isArmed = false
    private var accountWatch: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private let accountPoll: Duration
    private let doneDelay: Duration

    /// - Parameter parts: only what was left the last time; nil for the whole setup.
    init(step: Step? = nil, parts: [SetupPart]? = nil, actions: Actions = Actions(),
         accountPoll: Duration = .seconds(2), doneDelay: Duration = .milliseconds(2_300)) {
        plan = parts.map { parts in SetupPart.allCases.filter(parts.contains).map(Self.step) + [.done] }
            ?? [.welcome, .calendar, .sound, .dictation, .done]
        self.step = step ?? plan[0]
        self.actions = actions
        self.accountPoll = accountPoll
        self.doneDelay = doneDelay
        refreshGrants()
        if hasReadyCalendar { isCalendarConnected = true }
        enter()
    }

    deinit {
        accountWatch?.cancel()
        ending?.cancel()
    }

    private static func step(_ part: SetupPart) -> Step {
        switch part {
        case .calendar: .calendar
        case .sound: .sound
        case .dictation: .dictation
        }
    }

    /// Lit cells of the mark in the band: two for the calendar, one for each side of a
    /// call, two for dictation.
    var progress: Int {
        step == .done ? 6 : (isCalendarConnected ? 2 : 0) + (hasMicrophone ? 1 : 0) + (hasCallSound ? 1 : 0) + (hasSpoken ? 2 : 0)
    }

    var canGoBack: Bool { step == .account || (plan.firstIndex(of: step) ?? 0) > 0 }

    /// The step has nothing left to ask.
    var isStepDone: Bool {
        switch step {
        case .welcome, .done: true
        case .calendar: isCalendarConnected
        case .account: false
        case .sound: hasMicrophone || hasCallSound
        case .dictation: hasSpoken
        }
    }

    func refreshGrants() {
        hasMicrophone = actions.isGranted(.microphone)
        hasCallSound = actions.isGranted(.systemAudio)
        canDictate = Self.speechOrder.allSatisfy(actions.isGranted)
        if step == .sound { stage.setVoices(microphone: hasMicrophone, callSound: hasCallSound) }
        if step == .dictation, canDictate, !isArmed {
            isArmed = true
            actions.armTrial()
        }
    }

    /// The calendar was read again while its step stands open.
    func calendarChanged() {
        if step == .calendar, !isCalendarConnected, brand == nil, hasReadyCalendar {
            isCalendarConnected = true
            showDay()
        } else if step == .calendar, isCalendarConnected {
            stage.setEvents(nextEvents)
        }
    }

    // MARK: Moving

    private func enter() {
        switch step {
        case .welcome: show(chapter: 0)
        case .calendar: showDay()
        case .account:
            stage.show(.account, .init(isNotion: brand == .notion), loops: true)
        case .sound:
            let now = Date()
            var content = SetupPicture.Content()
            content.microphone.send(to: hasMicrophone ? 1 : 0, at: now)
            content.callSound.send(to: hasCallSound ? 1 : 0, at: now)
            stage.show(.voices, content)
        case .dictation:
            var content = SetupPicture.Content()
            content.keyLabel = actions.keyLabel()
            stage.show(.key, content, rest: 5)
        case .done:
            stage.showHero()
            ending = Task { [weak self, doneDelay] in
                try? await Task.sleep(for: doneDelay)
                guard !Task.isCancelled else { return }
                self?.finish()
            }
        }
    }

    private func open(_ step: Step) {
        if self.step == .dictation {
            isListening = false
            isArmed = false
            actions.endTrial()
        }
        if self.step == .account { stopWaiting() }
        ending?.cancel()
        fault = nil
        self.step = step
        refreshGrants()
        enter()
    }

    func show(chapter: Int) {
        self.chapter = chapter
        switch Self.story[chapter].scene {
        case nil: stage.showHero()
        case .day: stage.show(.day, .init(isFull: true), loops: true)
        case .voices:
            var content = SetupPicture.Content()
            content.microphone = SetupGlide(1)
            content.callSound = SetupGlide(1)
            stage.show(.voices, content, loops: true)
        case let scene?: stage.show(scene, loops: true)
        }
    }

    /// The story goes round until Start is pressed.
    func nextChapter() {
        guard step == .welcome else { return }
        show(chapter: (chapter + 1) % Self.story.count)
    }

    func back() {
        if step == .account { return open(.calendar) }
        guard let index = plan.firstIndex(of: step), index > 0 else { return }
        open(plan[index - 1])
    }

    /// Goes on, whether the step is done or left for later.
    func next() {
        guard step != .done else { return finish() }
        let index = plan.firstIndex(of: step == .account ? .calendar : step) ?? 0
        open(plan[min(plan.count - 1, index + 1)])
    }

    func finish() {
        ending?.cancel()
        stopWaiting()
        refreshGrants()
        var left: [SetupPart] = []
        if !isCalendarConnected { left.append(.calendar) }
        if !hasMicrophone || !hasCallSound { left.append(.sound) }
        if !canDictate { left.append(.dictation) }
        actions.finish(left)
    }

    // MARK: Refusals

    /// The fault's main button: System Settings, or once more.
    func retry() async {
        let old = fault
        fault = nil
        switch old?.capability {
        case .calendar: if let brand { await choose(brand) }
        case .microphone?, .systemAudio?: if step == .sound, let capability = old?.capability { await turnOn(capability) }
        default: break
        }
    }

    func dismissFault() { fault = nil }

    private func refuse(_ capability: SetupCapability, _ message: String) {
        fault = Fault(kind: .refused, title: String(localized: "\(capability.title) is off"), message: message, capability: capability)
    }

    // MARK: Calendar

    /// Something worth showing is already on this Mac.
    private var hasReadyCalendar: Bool {
        actions.isGranted(.calendar) && actions.calendar().map { $0.readableCalendarCount > 0 && !$0.needsAccount } == true
    }

    private var nextEvents: [SetupPicture.Event] {
        let now = Date()
        return actions.events().filter { !$0.isAllDay && $0.endDate > now }.prefix(3).map { event in
            let isToday = Calendar.current.isDate(event.startDate, inSameDayAs: now)
            return .init(time: isToday ? HudFormat.clock(event.startDate) : HudFormat.cached("EEE", date: event.startDate), title: event.title)
        }
    }

    /// The empty day waits for a calendar; a connected one fills with what is really coming.
    private func showDay() {
        stage.show(.day, .init(isFull: isCalendarConnected, events: isCalendarConnected ? nextEvents : SetupPicture.sampleEvents),
                   rest: isCalendarConnected ? 4 : 5)
    }

    /// One permission for every brand; then the account, if the Mac doesn't have it yet.
    func choose(_ brand: SetupBrand) async {
        guard !isAsking, step == .calendar else { return }
        isAsking = true
        defer { isAsking = false }
        self.brand = brand
        guard await actions.obtain(.calendar, .calendar, true) else {
            guard step == .calendar else { return }
            return refuse(.calendar, String(localized: "Your day stays empty until it is on."))
        }
        await actions.refreshCalendar()
        // The first reading follows the permission by a moment.
        for _ in 0..<20 where actions.calendar() == nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard step == .calendar else { return }
        if actions.calendar().map(brand.isServed) ?? true { connect() } else { open(.account) }
    }

    private func connect() {
        isCalendarConnected = true
        if step == .calendar { showDay() } else { open(.calendar) }
    }

    /// Opens Internet Accounts and goes on by itself once the account is there.
    func openAccounts() {
        guard step == .account, let brand else { return }
        actions.openAccounts()
        accountWatch?.cancel()
        accountWatch = Task { [weak self, accountPoll] in
            for _ in 0..<300 {
                try? await Task.sleep(for: accountPoll)
                guard !Task.isCancelled, let self, self.step == .account else { return }
                await self.actions.refreshCalendar()
                guard !Task.isCancelled, self.step == .account else { return }
                if self.actions.calendar().map(brand.isServed) == true {
                    self.accountWatch = nil
                    self.actions.endAccounts(true)
                    return self.connect()
                }
            }
            self?.stopWaiting()
        }
    }

    private func stopWaiting() {
        guard let accountWatch else { return }
        accountWatch.cancel()
        self.accountWatch = nil
        actions.endAccounts(false)
    }

    // MARK: Sound

    /// The switches only turn on: macOS alone can take a permission back.
    func turnOn(_ capability: SetupCapability) async {
        guard !isAsking, !actions.isGranted(capability) else { return }
        isAsking = true
        defer { isAsking = false }
        let isMicrophone = capability == .microphone
        let granted = await actions.obtain(capability, isMicrophone ? .recordingMicrophone : .prepare, true)
        refreshGrants()
        guard !granted, step == .sound else { return }
        refuse(capability, isMicrophone ? String(localized: "Your side of a call isn’t recorded until it is on.")
                                        : String(localized: "The others in a call aren’t recorded until it is on."))
    }

    // MARK: Dictation

    /// The order dictation asks in: hear, notice the key, type.
    static let speechOrder: [SetupCapability] = [.microphone, .inputMonitoring, .accessibility]

    /// The drawn key was pressed or let go. The first press asks for what is missing; from
    /// then on the real key works too.
    func hold(_ isDown: Bool) {
        guard step == .dictation, fault == nil else { return }
        guard canDictate else {
            if isDown { Task { await allowDictation() } }
            return
        }
        if isDown { actions.startTrial() } else { actions.stopTrial() }
    }

    func allowDictation() async {
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        for capability in Self.speechOrder where !actions.isGranted(capability) {
            guard await actions.obtain(capability, .dictation, false) else { return refreshGrants() }
        }
        refreshGrants()
    }

    func trialBegan() {
        guard step == .dictation else { return }
        fault = nil
        isListening = true
        stage.setHolding(true)
    }

    /// Listening is over; the last words may still be on their way.
    func trialStopped() {
        isListening = false
        stage.setHolding(false)
    }

    /// Words as they are recognised.
    func hear(_ text: String) {
        guard isListening, !text.isEmpty else { return }
        stage.say(text)
    }

    /// What the trial heard; nil with a reason when it couldn't listen.
    func trialEnded(_ text: String?, problem: String? = nil) {
        guard step == .dictation else { return }
        trialStopped()
        if let text, !text.isEmpty {
            stage.say(text)
            hasSpoken = true
        } else if let problem {
            fault = Fault(kind: .failed, title: String(localized: "Dictation didn’t start"), message: problem)
        }
    }
}
