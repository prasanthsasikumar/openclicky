//
//  PhoneDeckPlugin.swift
//  OpenClicky
//
//  The phone deck as a plugin: a phone on the same Wi-Fi, stood on the desk, shows screens of
//  tiles to swipe between: a line per coding agent, a large button that starts and stops a
//  dictation take, and buttons that each do one thing on the Mac. Off unless switched on
//  in Settings → Island › More, and while it is off nothing of it exists: no listening socket,
//  no log watcher, no timer. Everything it needs lives in this folder; the rest of the app knows
//  it through `PhoneDeckHost` and one line in `CompanionManager.start`.
//
//  The phone opens a page this app serves (`phone-deck.html`), pairs once with a six-digit code
//  shown in Settings, and then holds an event stream open. The button takes the dictation key's
//  own path (`performExternalShortcut`), so a take from the phone is refused, shown and recorded
//  exactly as one from the keyboard: no permission is needed beyond what OpenClicky already has.
//

import AppKit
import Combine
import Foundation

/// The parts of the app the phone deck reaches.
@MainActor
protocol PhoneDeckHost: AnyObject {
    func performExternalShortcut(_ shortcutEvent: CompanionShortcutEvent)
    /// Where a dictation take is right now, whoever started it.
    var phoneDeckDictationState: PhoneDeckDictationState { get }
    /// Sends the state every time a take moves on.
    var phoneDeckDictationStateChanges: AnyPublisher<PhoneDeckDictationState, Never> { get }
}

@MainActor
final class PhoneDeckPlugin: ObservableObject {
    static let enabledKey = "openclicky.phoneDeck.enabled"
    /// The port asked for first. If it is taken the system picks one; Settings shows whichever.
    static let preferredPort: UInt16 = 4519
    /// The encrypted listener's port, asked for the same way. It exists only while hand gestures
    /// are on: a phone's browser hands the camera to an https page only.
    static let preferredSecurePort: UInt16 = 4520

    static let shared = PhoneDeckPlugin(
        defaults: .standard,
        keyFileURL: PhoneDeckKey.standardFileURL,
        makeAgentSessionWatcher: {
            AgentSessionWatcher(roots: .standard, watchedInterval: PhoneDeckPlugin.logsAreReadEverySeconds, recentWindow: PhoneDeckPlugin.unseenStaysListedSeconds)
        },
        makeServer: { PhoneDeckServer(preferredPort: PhoneDeckPlugin.preferredPort) },
        macIsLocked: { PhoneDeckPlugin.macIsLockedNow() },
        terminalAccess: .live,
        makeSecureServer: {
            guard let secureIdentity = PhoneDeckSecureIdentity.loadOrCreate(at: PhoneDeckSecureIdentity.standardFileURL) else { return nil }
            return PhoneDeckServer(preferredPort: PhoneDeckPlugin.preferredSecurePort, secureIdentity: secureIdentity)
        },
        handTrackingFiles: PhoneDeckHandTrackingFiles(folderURL: PhoneDeckHandTrackingFiles.standardFolderURL),
        postSystemShortcut: { PhoneDeckSystemShortcut.post($0) }
    )

    /// While a phone is looking the logs are looked at every second: a glance at the phone should
    /// find what the agent is doing now. A log not written since the last look is not read again.
    static let logsAreReadEverySeconds: TimeInterval = 1
    /// A finished agent the person has not looked at stays on the phone this long.
    static let unseenStaysListedSeconds: TimeInterval = 2 * 60 * 60

    @Published private(set) var isEnabled: Bool
    /// The port being listened on; nil while off, or if nothing could be listened on.
    @Published private(set) var listeningPort: UInt16?
    /// How many phones hold the deck open right now.
    @Published private(set) var connectedPhoneCount = 0
    /// The pairing code Settings is showing, and when it stops working.
    @Published private(set) var pairingCodeShowing: String?
    @Published private(set) var pairingCodeExpiresAt: Date?
    /// Hand gestures over the phone (`PhoneDeckHandGestures.swift`); off unless switched on.
    @Published private(set) var handGesturesAreOn: Bool
    /// The encrypted listener's port; nil while hand gestures are off or it could not listen.
    @Published private(set) var secureListeningPort: UInt16?
    /// Where the hand tracker's files are: on their way, here, or why not.
    @Published private(set) var handTrackerState: PhoneDeckHandTrackingFiles.State = .missing
    let handGestureBindings: PhoneDeckHandGestureBindings

    /// Called when the rows Settings should show change (the switch), so an open Settings page is
    /// drawn again. Set by the plugin's settings rows.
    var onSettingsShapeChanged: (() -> Void)?

    private let defaults: UserDefaults
    private let keyFileURL: URL
    private let makeAgentSessionWatcher: () -> AgentSessionWatcher
    private let makeServer: () -> PhoneDeckServer
    private let macIsLocked: () -> Bool
    private let terminalAccess: PhoneDeckTerminalAccess
    private let makeSecureServer: () -> PhoneDeckServer?
    private let handTrackingFiles: PhoneDeckHandTrackingFiles?
    /// Presses one of macOS's own shortcuts (`PhoneDeckSystemShortcut`); nil in tests, where the
    /// key goes the way every other button's does.
    private let postSystemShortcut: ((HandheldKeyCombination) -> Void)?
    private weak var host: PhoneDeckHost?

    private var server: PhoneDeckServer?
    private var secureServer: PhoneDeckServer?
    private var handTrackerStateSubscription: AnyCancellable?
    /// Phones holding a stream open on each listener; `connectedPhoneCount` is their sum.
    private var plainEventStreamCount = 0
    private var secureEventStreamCount = 0
    private var router: PhoneDeckRouter?
    private var agentSessionWatcher: AgentSessionWatcher?
    private var dictationStateSubscription: AnyCancellable?
    private var dictationState: PhoneDeckDictationState = .idle
    private var dictationStateSince = Date()
    private var lastSnapshotSent: Data?
    private var pairingCodeExpiryWork: DispatchWorkItem?
    private var lockObservers: [NSObjectProtocol] = []
    /// When the person last looked at each row's agent: tapped it, or had its tab in front.
    private let layoutStore: PhoneDeckLayoutStore
    /// Runs a button tile's action the way a handheld's button would be run.
    private var buttonRunner: HandheldActionRunner?
    private var seenAtByRowID: [String: Date] = [:]
    private var isAskingWhichTabIsInFront = false

    init(defaults: UserDefaults, keyFileURL: URL, makeAgentSessionWatcher: @escaping () -> AgentSessionWatcher,
         makeServer: @escaping () -> PhoneDeckServer, macIsLocked: @escaping () -> Bool, terminalAccess: PhoneDeckTerminalAccess = .none,
         makeSecureServer: @escaping () -> PhoneDeckServer? = { nil }, handTrackingFiles: PhoneDeckHandTrackingFiles? = nil,
         postSystemShortcut: ((HandheldKeyCombination) -> Void)? = nil) {
        self.defaults = defaults
        self.keyFileURL = keyFileURL
        self.makeAgentSessionWatcher = makeAgentSessionWatcher
        self.makeServer = makeServer
        self.macIsLocked = macIsLocked
        self.terminalAccess = terminalAccess
        self.makeSecureServer = makeSecureServer
        self.handTrackingFiles = handTrackingFiles
        self.postSystemShortcut = postSystemShortcut
        handGestureBindings = PhoneDeckHandGestureBindings(defaults: defaults)
        handGesturesAreOn = defaults.bool(forKey: PhoneDeckHandGestureBindings.enabledKey)
        layoutStore = PhoneDeckLayoutStore(defaults: defaults)
        isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    /// Called once as the app starts. Serving begins only if the plugin is switched on.
    func attach(to host: PhoneDeckHost) {
        self.host = host
        if let handheldActionHost = host as? HandheldActionHost { buttonRunner = HandheldActionRunner(host: handheldActionHost) }
        if isEnabled { startServing() }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled {
            startServing()
        } else {
            stopServing()
        }
        onSettingsShapeChanged?()
    }

    /// Shows a new six-digit code in Settings for a phone to type.
    func showNewPairingCode() {
        guard let router else { return }
        pairingCodeShowing = router.startNewPairingCode()
        pairingCodeExpiresAt = Date().addingTimeInterval(PhoneDeckPairing.codeLifetimeSeconds)
        pairingCodeExpiryWork?.cancel()
        let expiryWork = DispatchWorkItem { [weak self] in self?.refreshPairingCodeShowing() }
        pairingCodeExpiryWork = expiryWork
        DispatchQueue.main.asyncAfter(deadline: .now() + PhoneDeckPairing.codeLifetimeSeconds + 1, execute: expiryWork)
    }

    /// Every phone paired so far has to pair again.
    func forgetAllPhones() {
        let newKey = PhoneDeckKey.replace(at: keyFileURL)
        router?.replaceKey(with: newKey)
        server?.closeEveryEventStream()
        secureServer?.closeEveryEventStream()
        refreshPairingCodeShowing()
        AppLog.append("phone deck: all phones forgotten")
    }

    /// Puts the standard screens back on every phone.
    func resetLayout() {
        layoutStore.reset()
        publishSnapshotIfChanged()
        AppLog.append("phone deck: layout reset")
    }

    /// The addresses a phone can open, the one by name first (it survives a change of network).
    /// With hand gestures on they are the encrypted listener's: only a page opened there is
    /// given the camera.
    var addresses: [String] {
        if handGesturesAreOn, let secureListeningPort { return PhoneDeckAddresses.current(port: secureListeningPort, scheme: "https") }
        guard let listeningPort else { return [] }
        return PhoneDeckAddresses.current(port: listeningPort)
    }

    // MARK: Hand gestures

    func setHandGesturesOn(_ on: Bool) {
        guard on != handGesturesAreOn else { return }
        handGesturesAreOn = on
        defaults.set(on, forKey: PhoneDeckHandGestureBindings.enabledKey)
        if server != nil {
            if on { startHandGestures() } else { stopHandGestures() }
            publishSnapshotIfChanged()
        }
        onSettingsShapeChanged?()
    }

    /// The encrypted listener and the hand tracker's files; both exist only while the switch is on.
    private func startHandGestures() {
        guard secureServer == nil, let router else { return }
        if let handTrackingFiles {
            handTrackerStateSubscription = handTrackingFiles.$state.sink { [weak self] newState in
                // The published value changes after this is called, so it is read a turn later.
                DispatchQueue.main.async {
                    self?.handTrackerState = newState
                    self?.publishSnapshotIfChanged()
                }
            }
            handTrackingFiles.makeReady()
        }
        guard let newSecureServer = makeSecureServer() else { return }
        newSecureServer.respond = { [weak router] request in
            router?.respond(to: request) ?? .problem(503, "the deck is switched off")
        }
        newSecureServer.onListeningPortChanged = { [weak self] newListeningPort in
            self?.secureListeningPort = newListeningPort
            self?.publishSnapshotIfChanged()
        }
        newSecureServer.onEventStreamCountChanged = { [weak self] newEventStreamCount in
            guard let self else { return }
            self.secureEventStreamCount = newEventStreamCount
            self.eventStreamCountChanged(to: self.plainEventStreamCount + self.secureEventStreamCount)
        }
        secureServer = newSecureServer
        newSecureServer.start()
    }

    private func stopHandGestures() {
        handTrackerStateSubscription = nil
        handTrackingFiles?.release()
        handTrackerState = .missing
        secureServer?.stop()
        secureServer = nil
        secureListeningPort = nil
    }

    /// The phone saw a gesture: whatever the person set it to do is done, by a button's path.
    private func performHandGesture(named gestureName: String) -> Bool {
        guard handGesturesAreOn, let gesture = PhoneDeckHandGesture(rawValue: gestureName) else { return false }
        // Set to do nothing: the phone is told it was understood, and nothing happens.
        guard let gestureAction = handGestureBindings.action(for: gesture) else { return true }
        guard buttonRunner != nil else { return false }
        AppLog.append("phone deck: hand gesture (\(gesture.rawValue) → \(gestureAction.id))")
        run(gestureAction)
        return true
    }

    private var handGesturesStatus: PhoneDeckHandGesturesStatus? {
        guard handGesturesAreOn else { return nil }
        var note = ""
        switch handTrackerState {
        case .ready: note = secureListeningPort == nil ? "The Mac could not open its encrypted port" : ""
        case .downloading, .missing: note = "The Mac is fetching the hand tracker"
        case .failed(let reason): note = reason
        }
        return PhoneDeckHandGesturesStatus(trackerIsReady: handTrackerState == .ready, securePort: secureListeningPort, note: note)
    }

    // MARK: Serving

    private func startServing() {
        guard server == nil, let host else { return }
        let newRouter = PhoneDeckRouter(
            key: PhoneDeckKey.loadOrCreate(at: keyFileURL),
            pageBytes: Self.bundledFile(named: "phone-deck", withExtension: "html"),
            keepAwakeVideoBytes: Self.bundledFile(named: "phone-deck-awake", withExtension: "mp4"),
            now: Date.init,
            macIsLocked: macIsLocked,
            currentSnapshotJSON: { [weak self] in self?.snapshotJSON() ?? Data("{}".utf8) },
            pressDictationButton: { [weak self] in self?.pressDictationButton() ?? .stillWriting },
            goToAgent: { [weak self] rowID in self?.goToAgent(inRowWithID: rowID) ?? false },
            pressButton: { [weak self] actionID in self?.pressButton(withActionID: actionID) ?? false },
            saveLayout: { [weak self] layoutBytes in self?.saveLayout(fromJSON: layoutBytes) ?? false },
            performHandGesture: { [weak self] gestureName in self?.performHandGesture(named: gestureName) ?? false },
            handTrackingFile: { [weak self] fileName in self?.handTrackingFiles?.file(named: fileName) }
        )
        router = newRouter

        dictationState = host.phoneDeckDictationState
        dictationStateSince = Date()
        dictationStateSubscription = host.phoneDeckDictationStateChanges
            .removeDuplicates()
            .sink { [weak self] newDictationState in
                guard let self, newDictationState != self.dictationState else { return }
                self.dictationState = newDictationState
                self.dictationStateSince = Date()
                self.publishSnapshotIfChanged()
            }

        // The logs are read only while a phone is looking: the watcher is made here and switched
        // on with the first event stream.
        let newAgentSessionWatcher = makeAgentSessionWatcher()
        newAgentSessionWatcher.onRefresh = { [weak self] _ in
            self?.publishSnapshotIfChanged()
            self?.noteTheTabInFrontAsSeen()
        }
        agentSessionWatcher = newAgentSessionWatcher

        let newServer = makeServer()
        newServer.respond = { [weak newRouter] request in
            newRouter?.respond(to: request) ?? .problem(503, "the deck is switched off")
        }
        newServer.onListeningPortChanged = { [weak self] newListeningPort in
            self?.listeningPort = newListeningPort
        }
        newServer.onEventStreamCountChanged = { [weak self] newEventStreamCount in
            guard let self else { return }
            self.plainEventStreamCount = newEventStreamCount
            self.eventStreamCountChanged(to: self.plainEventStreamCount + self.secureEventStreamCount)
        }
        server = newServer
        newServer.start()
        if handGesturesAreOn { startHandGestures() }

        // Locking the Mac blanks the phone at once, and unlocking brings the rows back.
        for lockNotificationName in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            lockObservers.append(DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(lockNotificationName), object: nil, queue: .main
            ) { [weak self] _ in
                // The session's own record of the lock changes a moment after the notification.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.publishSnapshotIfChanged() }
            })
        }
    }

    private func stopServing() {
        for lockObserver in lockObservers { DistributedNotificationCenter.default().removeObserver(lockObserver) }
        lockObservers.removeAll()
        dictationStateSubscription = nil
        buttonRunner?.releaseEverythingHeld(reason: "the phone deck was switched off")
        agentSessionWatcher?.onRefresh = nil
        agentSessionWatcher?.setEnabled(false)
        agentSessionWatcher = nil
        stopHandGestures()
        server?.stop()
        server = nil
        plainEventStreamCount = 0
        secureEventStreamCount = 0
        router = nil
        lastSnapshotSent = nil
        seenAtByRowID = [:]
        listeningPort = nil
        connectedPhoneCount = 0
        pairingCodeExpiryWork?.cancel()
        pairingCodeShowing = nil
        pairingCodeExpiresAt = nil
    }

    private func eventStreamCountChanged(to newEventStreamCount: Int) {
        let aPhoneJustStartedLooking = connectedPhoneCount == 0 && newEventStreamCount > 0
        let theLastPhoneLeft = connectedPhoneCount > 0 && newEventStreamCount == 0
        connectedPhoneCount = newEventStreamCount
        if aPhoneJustStartedLooking {
            agentSessionWatcher?.setEnabled(true)
            agentSessionWatcher?.beginWatching()
            // A code that was typed in is used up: Settings stops showing it.
            refreshPairingCodeShowing()
        } else if theLastPhoneLeft {
            // A question a phone's button opened would otherwise wait for a tap that cannot come.
            buttonRunner?.releaseEverythingHeld(reason: "the last phone left")
            agentSessionWatcher?.endWatching()
            agentSessionWatcher?.setEnabled(false)
            lastSnapshotSent = nil
        }
    }

    private func refreshPairingCodeShowing() {
        let codeStillShowing = router?.pairingCodeStillShowing()
        if codeStillShowing != pairingCodeShowing { pairingCodeShowing = codeStillShowing }
        if codeStillShowing == nil { pairingCodeExpiresAt = nil }
    }

    // MARK: What the phone is sent

    private func snapshotJSON() -> Data {
        let now = Date()
        let rows = PhoneDeckSnapshot.rows(from: agentSessionWatcher?.sessions ?? [], now: now, seenAt: seenAtByRowID)
        return PhoneDeckSnapshot.json(rows: rows, dictationState: dictationState, dictationStateSince: dictationStateSince,
                                      dictationNote: "", macIsLocked: macIsLocked(), now: now, layout: layoutStore.layout, handGestures: handGesturesStatus)
    }

    /// The same without the clock, to tell whether anything the phone draws has changed.
    private func snapshotJSONWithoutTheClock() -> Data {
        let rows = PhoneDeckSnapshot.rows(from: agentSessionWatcher?.sessions ?? [], now: Date(), seenAt: seenAtByRowID)
        return PhoneDeckSnapshot.json(rows: rows, dictationState: dictationState, dictationStateSince: dictationStateSince,
                                      dictationNote: "", macIsLocked: macIsLocked(), now: Date(timeIntervalSince1970: 0), layout: layoutStore.layout, handGestures: handGesturesStatus)
    }

    private func publishSnapshotIfChanged() {
        guard let server, connectedPhoneCount > 0 else { return }
        let comparableSnapshot = snapshotJSONWithoutTheClock()
        guard comparableSnapshot != lastSnapshotSent else { return }
        lastSnapshotSent = comparableSnapshot
        let snapshotEvent = PhoneDeckSnapshot.serverSentEvent(snapshotJSON())
        server.sendToEveryEventStream(snapshotEvent)
        secureServer?.sendToEveryEventStream(snapshotEvent)
    }

    // MARK: Agents looked at, and going to one

    /// A tap on a row: the agent's terminal comes to the front, and it counts as looked at.
    private func goToAgent(inRowWithID rowID: String) -> Bool {
        guard let session = agentSessionWatcher?.sessions.first(where: { PhoneDeckSnapshot.rowID(for: $0) == rowID }) else { return false }
        AppLog.append("phone deck: go to agent (\(session.project))")
        terminalAccess.bringForward(session)
        seenAtByRowID[rowID] = Date()
        publishSnapshotIfChanged()
        return true
    }

    /// A finished agent whose Terminal tab the person has in front has been looked at. Terminal is
    /// asked only while some finished agent is still unlooked at, and one question at a time.
    private func noteTheTabInFrontAsSeen() {
        guard !isAskingWhichTabIsInFront, connectedPhoneCount > 0, let agentSessionWatcher else { return }
        let unseenSessions = agentSessionWatcher.sessions.filter { session in
            session.activity == .idle && (seenAtByRowID[PhoneDeckSnapshot.rowID(for: session)] ?? .distantPast) < session.lastEventAt
        }
        guard !unseenSessions.isEmpty else { return }
        isAskingWhichTabIsInFront = true
        terminalAccess.deviceOfFrontTab { [weak self] deviceOfFrontTab in
            guard let self else { return }
            self.isAskingWhichTabIsInFront = false
            guard let deviceOfFrontTab else { return }
            for unseenSession in unseenSessions where self.terminalAccess.terminalDevice(unseenSession) == deviceOfFrontTab {
                self.seenAtByRowID[PhoneDeckSnapshot.rowID(for: unseenSession)] = Date()
            }
            self.publishSnapshotIfChanged()
        }
    }

    // MARK: Button tiles and the layout

    /// A tap on a button tile: one press of a handheld's button bound to the same action.
    private func pressButton(withActionID actionID: String) -> Bool {
        guard let buttonAction = PhoneDeckButtonAction.action(withID: actionID), buttonRunner != nil else { return false }
        AppLog.append("phone deck: button (\(buttonAction.id))")
        run(buttonAction)
        return true
    }

    private func run(_ buttonAction: PhoneDeckButtonAction) {
        if buttonAction.isSystemShortcut, let postSystemShortcut, case .keyCombination(let keyCombination) = buttonAction.handheldAction {
            postSystemShortcut(keyCombination)
            return
        }
        let controlID = "phoneDeck." + buttonAction.id
        buttonRunner?.handle(HandheldEvent(controlID: controlID, gesture: .single, sequence: 0),
                             bindings: HandheldBindings([(controlID: controlID, gesture: .single, action: buttonAction.handheldAction)]))
    }

    private func saveLayout(fromJSON layoutBytes: Data) -> Bool {
        guard let newLayout = PhoneDeckLayout.read(fromJSON: layoutBytes) else { return false }
        layoutStore.save(newLayout)
        publishSnapshotIfChanged()
        AppLog.append("phone deck: layout saved (\(newLayout.screens.count) screens)")
        return true
    }

    // MARK: The dictation button

    /// One tap of the dictation key: with no take open it starts one that stays open, with one
    /// open it ends it. What the keyboard's tap does, by the keyboard's path.
    private func pressDictationButton() -> PhoneDeckRouter.DictationButtonResult {
        guard let host else { return .stillWriting }
        if host.phoneDeckDictationState == .finishing { return .stillWriting }
        AppLog.append("phone deck: dictation button (\(host.phoneDeckDictationState == .listening ? "stop" : "start"))")
        host.performExternalShortcut(.dictationPressed)
        host.performExternalShortcut(.dictationReleased(wasTap: true))
        return .toggled
    }

    // MARK: Pieces

    private static func bundledFile(named resourceName: String, withExtension fileExtension: String) -> Data {
        guard let fileURL = Bundle.main.url(forResource: resourceName, withExtension: fileExtension), let fileBytes = try? Data(contentsOf: fileURL) else {
            AppLog.append("phone deck: \(resourceName).\(fileExtension) is missing from the app")
            return Data()
        }
        return fileBytes
    }

    static func macIsLockedNow() -> Bool {
        guard let sessionDictionary = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (sessionDictionary["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }
}

/// The addresses of this Mac a phone on the same network can open.
enum PhoneDeckAddresses {
    static func current(port: UInt16, scheme: String = "http") -> [String] {
        var addresses: [String] = []
        // "Someones-MacBook.local": understood by iPhones and newer Android phones, and still
        // right after the Mac moves to another network.
        let hostName = ProcessInfo.processInfo.hostName
        if hostName.hasSuffix(".local") { addresses.append("\(scheme)://\(hostName):\(port)") }
        for numericAddress in localIPv4Addresses() { addresses.append("\(scheme)://\(numericAddress):\(port)") }
        return addresses
    }

    /// The IPv4 addresses of the interfaces that are up and not the loopback.
    static func localIPv4Addresses() -> [String] {
        var firstInterface: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&firstInterface) == 0, let firstInterface else { return [] }
        defer { freeifaddrs(firstInterface) }
        var foundAddresses: [String] = []
        for interface in sequence(first: firstInterface, next: { $0.pointee.ifa_next }) {
            let flags = Int32(interface.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let socketAddress = interface.pointee.ifa_addr,
                  socketAddress.pointee.sa_family == UInt8(AF_INET) else { continue }
            var hostNameBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socketAddress, socklen_t(socketAddress.pointee.sa_len), &hostNameBuffer, socklen_t(hostNameBuffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let numericAddress = String(cString: hostNameBuffer)
            // 169.254.x.x is an interface that never got an address: a phone cannot reach it.
            if !numericAddress.hasPrefix("169.254.") { foundAddresses.append(numericAddress) }
        }
        return foundAddresses
    }
}

// MARK: - The app as the host

extension CompanionManager: PhoneDeckHost {
    var phoneDeckDictationState: PhoneDeckDictationState {
        PhoneDeckDictationState(takeState: dictationTakeController.state)
    }

    var phoneDeckDictationStateChanges: AnyPublisher<PhoneDeckDictationState, Never> {
        dictationTakeController.$state.map { PhoneDeckDictationState(takeState: $0) }.eraseToAnyPublisher()
    }
}

extension PhoneDeckDictationState {
    init(takeState: DictationTakeController.TakeState) {
        switch takeState {
        case .idle: self = .idle
        // The microphone is opening: to the person holding the phone, it is already listening.
        case .starting, .listening: self = .listening
        case .finishing: self = .finishing
        }
    }
}

/// macOS's own shortcuts (the desktops, Mission Control). The system matches them where the
/// keyboard's events come in, before any app is offered them, so a key posted to the session,
/// as a button's key is, passes them by: with that, nothing happened (2026-12-06). These are
/// posted where the hardware's are.
enum PhoneDeckSystemShortcut {
    static func post(_ keyCombination: HandheldKeyCombination) {
        guard AXIsProcessTrusted(), let eventSource = CGEventSource(stateID: .hidSystemState) else {
            AppLog.append("phone deck: shortcut not pressed (no accessibility permission)")
            return
        }
        for isKeyDown in [true, false] {
            guard let keyEvent = CGEvent(keyboardEventSource: eventSource, virtualKey: CGKeyCode(keyCombination.keyCode), keyDown: isKeyDown) else { continue }
            keyEvent.flags = CGEventFlags(rawValue: keyCombination.modifierFlags)
            // The app's own shortcut tap sees these too and must not read the ⌃ as the person's.
            keyEvent.setIntegerValueField(.eventSourceUserData, value: FrontAppTextInserter.liveTypingEventMarker)
            keyEvent.post(tap: .cghidEventTap)
        }
    }
}
