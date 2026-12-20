//
//  PhoneDeckRouter.swift
//  OpenClicky
//
//  What the phone deck answers to each request: the page, the keep-awake video, pairing, the
//  event stream, the dictation button, a tap on an agent's row or a button tile, and the layout. It knows who is allowed (the pairing code, then the
//  key) and nothing about sockets, so every rule here is tested by handing it a request.
//

import Foundation

@MainActor
final class PhoneDeckRouter {
    enum DictationButtonResult: Equatable {
        case toggled
        /// The last take is still being written; a tap now would start nothing.
        case stillWriting
    }

    static let handTrackingPathPrefix = "/hands/"

    private(set) var key: String
    private(set) var pairing = PhoneDeckPairing()

    private let pageBytes: Data
    private let keepAwakeVideoBytes: Data
    private let now: () -> Date
    private let macIsLocked: () -> Bool
    private let currentSnapshotJSON: () -> Data
    private let pressDictationButton: () -> DictationButtonResult
    /// Brings the terminal of the agent in the row with this id to the front; false if there is
    /// no such row any more.
    private let goToAgent: (String) -> Bool
    /// Does what the button with this action id does; false for an id that is not on the list.
    private let pressButton: (String) -> Bool
    /// Keeps the layout a phone arranged; false if the bytes are not a layout.
    private let saveLayout: (Data) -> Bool
    /// Runs what the gesture with this name is set to do; false for a name that is no gesture,
    /// or while hand gestures are switched off.
    private let performHandGesture: (String) -> Bool
    /// One of the hand tracker's files by name; nil while hand gestures are off or not ready.
    private let handTrackingFile: (String) -> (bytes: Data, contentType: String)?

    init(key: String, pageBytes: Data, keepAwakeVideoBytes: Data, now: @escaping () -> Date, macIsLocked: @escaping () -> Bool,
         currentSnapshotJSON: @escaping () -> Data, pressDictationButton: @escaping () -> DictationButtonResult,
         goToAgent: @escaping (String) -> Bool = { _ in false }, pressButton: @escaping (String) -> Bool = { _ in false },
         saveLayout: @escaping (Data) -> Bool = { _ in false }, performHandGesture: @escaping (String) -> Bool = { _ in false },
         handTrackingFile: @escaping (String) -> (bytes: Data, contentType: String)? = { _ in nil }) {
        self.key = key
        self.pageBytes = pageBytes
        self.keepAwakeVideoBytes = keepAwakeVideoBytes
        self.now = now
        self.macIsLocked = macIsLocked
        self.currentSnapshotJSON = currentSnapshotJSON
        self.pressDictationButton = pressDictationButton
        self.goToAgent = goToAgent
        self.pressButton = pressButton
        self.saveLayout = saveLayout
        self.performHandGesture = performHandGesture
        self.handTrackingFile = handTrackingFile
    }

    /// Shows a new pairing code, replacing any other.
    func startNewPairingCode() -> String {
        pairing.startNewCode(now: now())
    }

    func pairingCodeStillShowing() -> String? {
        pairing.codeStillShowing(now: now())
    }

    /// Every phone paired before must pair again.
    func replaceKey(with newKey: String) {
        key = newKey
        pairing.clear()
    }

    func respond(to request: PhoneDeckHTTPRequest) -> PhoneDeckHTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/"), ("HEAD", "/"):
            return PhoneDeckHTTPResponse(statusCode: 200, contentType: "text/html; charset=utf-8", body: pageBytes)
        case ("GET", "/awake.mp4"):
            return .file(keepAwakeVideoBytes, contentType: "video/mp4", rangeHeader: request.headers["range"])
        case ("POST", "/api/pair"):
            return pair(request)
        case ("GET", "/events"):
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            // The first event goes out with the headers, so the phone draws at once.
            let firstBytes = Data("retry: 1500\n".utf8) + PhoneDeckSnapshot.serverSentEvent(currentSnapshotJSON())
            return PhoneDeckHTTPResponse(statusCode: 200, contentType: "text/event-stream", body: firstBytes,
                                         extraHeaders: ["X-Accel-Buffering": "no"], keepsConnectionOpen: true)
        case ("HEAD", "/events"):
            // The page asks this way whether its key is still good after its stream drops.
            return requestCarriesTheKey(request) ? PhoneDeckHTTPResponse(statusCode: 200, contentType: "text/event-stream", body: Data()) : .problem(401, "bad key")
        case ("POST", "/api/dictate"):
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            guard !macIsLocked() else { return .problem(423, "The Mac is locked") }
            switch pressDictationButton() {
            case .toggled: return .json(200, [:])
            case .stillWriting: return .problem(409, "Still writing the last take")
            }
        case ("POST", "/api/agent"):
            // A tap on an agent's row: its terminal comes to the front on the Mac.
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            guard !macIsLocked() else { return .problem(423, "The Mac is locked") }
            guard let rowID = request.queryItems["id"], goToAgent(rowID) else { return .problem(404, "That agent is no longer listed") }
            return .json(200, [:])
        case ("POST", "/api/press"):
            // A tap on a button tile.
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            guard !macIsLocked() else { return .problem(423, "The Mac is locked") }
            guard let actionID = request.queryItems["action"], pressButton(actionID) else { return .problem(404, "No such button") }
            return .json(200, [:])
        case ("POST", "/api/layout"):
            // The phone was rearranged: the Mac keeps the layout for every phone.
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            guard saveLayout(request.body) else { return .problem(400, "That layout could not be read") }
            return .json(200, [:])
        case ("POST", "/api/gesture"):
            // The phone saw a hand gesture. Only its name arrives; the camera's picture stays on the phone.
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            guard !macIsLocked() else { return .problem(423, "The Mac is locked") }
            guard let gestureName = request.queryItems["gesture"], performHandGesture(gestureName) else { return .problem(404, "No such gesture") }
            return .json(200, [:])
        case ("POST", "/api/hands-problem"):
            // Why hand tracking did not start on a phone, for the Mac's log: a phone has no console to read.
            guard requestCarriesTheKey(request) else { return .problem(401, "bad key") }
            let problemText = (request.queryItems["text"] ?? "").filter { !$0.isNewline }.prefix(300)
            if problemText.hasPrefix("note: ") { AppLog.append("phone deck: a phone says \(problemText.dropFirst(6))"); return .json(200, [:]) }
            AppLog.append(problemText == "started" ? "phone deck: hand tracking started on a phone" : "phone deck: hand tracking did not start on a phone (\(problemText))")
            return .json(200, [:])
        case ("GET", let path) where path.hasPrefix(Self.handTrackingPathPrefix):
            // The hand tracker itself: published code and a published model, so no key is asked.
            let fileName = String(path.dropFirst(Self.handTrackingPathPrefix.count))
            guard let file = handTrackingFile(fileName) else { return .problem(404, "not found") }
            // Logged, since a phone that cannot start its tracker cannot always say so itself.
            AppLog.append("phone deck: a phone asked for \(fileName)")
            var response = PhoneDeckHTTPResponse(statusCode: 200, contentType: file.contentType, body: file.bytes)
            // 23 MB that never change under one name: the phone keeps them.
            response.extraHeaders["Cache-Control"] = "public, max-age=31536000, immutable"
            return response
        default:
            return .problem(404, "not found")
        }
    }

    private func requestCarriesTheKey(_ request: PhoneDeckHTTPRequest) -> Bool {
        guard let candidateKey = request.queryItems["k"] else { return false }
        return PhoneDeckKey.matches(candidateKey, key)
    }

    private func pair(_ request: PhoneDeckHTTPRequest) -> PhoneDeckHTTPResponse {
        let typedCode = ((try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any])?["code"] as? String ?? ""
        switch pairing.redeem(code: typedCode, now: now()) {
        case .accepted:
            AppLog.append("phone deck: a phone was paired")
            return .json(200, ["key": key])
        case .wrongCode:
            return .problem(403, "Wrong code")
        case .noCodeIsActive:
            return .problem(403, "No code is showing. On the Mac: Settings, Island, Phone deck, Show a pairing code.")
        }
    }
}
