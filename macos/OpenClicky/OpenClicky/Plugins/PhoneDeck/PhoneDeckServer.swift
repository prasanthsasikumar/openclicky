//
//  PhoneDeckServer.swift
//  OpenClicky
//
//  The phone deck's sockets: listens on the local network, reads one request per connection,
//  hands it to the plugin, and sends back what the plugin answers. The one long-lived kind of
//  connection is the event stream a paired phone holds open; everything the plugin publishes is
//  written to each of those.
//
//  Everything runs on the main queue, so the plugin (a main-actor object) is called directly and
//  there is no state shared across threads. The load is one or two phones on a desk.
//

import Foundation
import Network
import Security

@MainActor
final class PhoneDeckServer {
    /// A browser that connects and then says nothing is dropped after this long.
    static let secondsAllowedToSendARequest: TimeInterval = 10
    /// A phone that has not finished reading a response after this long is dropped.
    static let secondsAllowedToReadAResponse: TimeInterval = 120
    /// More open event streams than this and the oldest is closed: a phone that reloads leaves
    /// its old stream behind until the socket notices.
    static let mostEventStreams = 6
    /// A comment line this often keeps a phone's stream from being dropped as idle.
    static let keepAliveSeconds: TimeInterval = 20

    /// Answers one request. A response that keeps the connection open makes it an event stream.
    var respond: ((PhoneDeckHTTPRequest) -> PhoneDeckHTTPResponse)?
    /// Called when the number of phones holding an event stream changes.
    var onEventStreamCountChanged: ((Int) -> Void)?
    /// Called once the server is listening (with its port) and again with nil if it stops or fails.
    var onListeningPortChanged: ((UInt16?) -> Void)?

    private(set) var listeningPort: UInt16?
    var eventStreamCount: Int { eventStreamConnections.count }

    private let preferredPort: UInt16
    /// With an identity the listener speaks https; without, plain http.
    private let secureIdentity: SecIdentity?
    private var listener: NWListener?
    private var isStopped = true
    private var hasFallenBackToAnyPort = false
    private var pendingConnections: [ObjectIdentifier: PendingConnection] = [:]
    private var eventStreamConnections: [NWConnection] = []
    private var keepAliveTimer: Timer?

    private final class PendingConnection {
        let connection: NWConnection
        var receivedBytes = Data()
        init(connection: NWConnection) { self.connection = connection }
    }

    init(preferredPort: UInt16, secureIdentity: SecIdentity? = nil) {
        self.preferredPort = preferredPort
        self.secureIdentity = secureIdentity
    }

    func start() {
        guard listener == nil else { return }
        isStopped = false
        hasFallenBackToAnyPort = false
        startListener(onPort: NWEndpoint.Port(rawValue: preferredPort) ?? .any)
        let keepAliveTimer = Timer(timeInterval: Self.keepAliveSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sendToEveryEventStream(Data(": keep\n\n".utf8)) }
        }
        RunLoop.main.add(keepAliveTimer, forMode: .common)
        self.keepAliveTimer = keepAliveTimer
    }

    func stop() {
        isStopped = true
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        listener?.cancel()
        listener = nil
        for pendingConnection in pendingConnections.values { pendingConnection.connection.cancel() }
        pendingConnections.removeAll()
        for eventStreamConnection in eventStreamConnections { eventStreamConnection.cancel() }
        eventStreamConnections.removeAll()
        if listeningPort != nil {
            listeningPort = nil
            onListeningPortChanged?(nil)
        }
        onEventStreamCountChanged?(0)
    }

    func sendToEveryEventStream(_ bytes: Data) {
        for eventStreamConnection in eventStreamConnections {
            eventStreamConnection.send(content: bytes, completion: .contentProcessed { [weak self] sendError in
                guard sendError != nil else { return }
                MainActor.assumeIsolated { self?.closeEventStream(eventStreamConnection) }
            })
        }
    }

    /// Ends every open stream: the phones' key was replaced.
    func closeEveryEventStream() {
        for eventStreamConnection in eventStreamConnections { eventStreamConnection.cancel() }
        eventStreamConnections.removeAll()
        onEventStreamCountChanged?(0)
    }

    // MARK: Listening

    private func startListener(onPort port: NWEndpoint.Port) {
        let parameters: NWParameters
        if let secureIdentity, let listenerIdentity = sec_identity_create(secureIdentity) {
            let secureOptions = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(secureOptions.securityProtocolOptions, listenerIdentity)
            sec_protocol_options_set_min_tls_protocol_version(secureOptions.securityProtocolOptions, .TLSv12)
            parameters = NWParameters(tls: secureOptions)
        } else {
            parameters = NWParameters.tcp
        }
        parameters.allowLocalEndpointReuse = true
        guard let newListener = try? NWListener(using: parameters, on: port) else {
            listenerFailed()
            return
        }
        newListener.stateUpdateHandler = { [weak self, weak newListener] newState in
            MainActor.assumeIsolated {
                guard let self, let newListener, self.listener === newListener else { return }
                switch newState {
                case .ready:
                    self.listeningPort = newListener.port?.rawValue
                    AppLog.append("phone deck: listening on port \(self.listeningPort.map(String.init) ?? "?")\(self.secureIdentity == nil ? "" : " (encrypted)")")
                    self.onListeningPortChanged?(self.listeningPort)
                case .failed(let listenerError):
                    AppLog.append("phone deck: could not listen (\(listenerError))")
                    newListener.cancel()
                    self.listener = nil
                    self.listenerFailed()
                default:
                    break
                }
            }
        }
        newListener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener = newListener
        newListener.start(queue: .main)
    }

    /// The preferred port is taken (another copy of the app, or anything else): any free port
    /// does, since the address the phone opens is shown in Settings either way.
    private func listenerFailed() {
        guard !isStopped else { return }
        if !hasFallenBackToAnyPort {
            hasFallenBackToAnyPort = true
            startListener(onPort: .any)
            return
        }
        if listeningPort != nil { listeningPort = nil }
        onListeningPortChanged?(nil)
    }

    // MARK: One request per connection

    private func accept(_ connection: NWConnection) {
        let pendingConnection = PendingConnection(connection: connection)
        let connectionID = ObjectIdentifier(connection)
        pendingConnections[connectionID] = pendingConnection
        connection.stateUpdateHandler = { [weak self] newState in
            switch newState {
            case .failed, .cancelled:
                MainActor.assumeIsolated { self?.forget(connection) }
            default:
                break
            }
        }
        connection.start(queue: .main)
        receiveMore(for: pendingConnection)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondsAllowedToSendARequest) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.pendingConnections[connectionID] != nil else { return }
                connection.cancel()
            }
        }
    }

    private func receiveMore(for pendingConnection: PendingConnection) {
        pendingConnection.connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] receivedChunk, _, streamEnded, receiveError in
            MainActor.assumeIsolated {
                guard let self, self.pendingConnections[ObjectIdentifier(pendingConnection.connection)] != nil else { return }
                if let receivedChunk { pendingConnection.receivedBytes.append(receivedChunk) }
                switch PhoneDeckHTTPRequestParser.parse(pendingConnection.receivedBytes) {
                case .request(let request):
                    self.answer(request, on: pendingConnection.connection)
                case .malformed:
                    self.send(.problem(400, "not understood"), for: nil, on: pendingConnection.connection)
                case .incomplete:
                    if streamEnded || receiveError != nil {
                        pendingConnection.connection.cancel()
                    } else {
                        self.receiveMore(for: pendingConnection)
                    }
                }
            }
        }
    }

    private func answer(_ request: PhoneDeckHTTPRequest, on connection: NWConnection) {
        let response = respond?(request) ?? .problem(503, "the deck is switched off")
        send(response, for: request, on: connection)
    }

    private func send(_ response: PhoneDeckHTTPResponse, for request: PhoneDeckHTTPRequest?, on connection: NWConnection) {
        pendingConnections[ObjectIdentifier(connection)] = nil
        if response.keepsConnectionOpen {
            // The headers are handed to the connection before anyone hears of the new stream:
            // what the plugin publishes on hearing of it must reach the phone after them.
            connection.send(content: response.serialized(), completion: .contentProcessed { [weak self] sendError in
                guard sendError != nil else { return }
                MainActor.assumeIsolated { self?.closeEventStream(connection) }
            })
            eventStreamConnections.append(connection)
            while eventStreamConnections.count > Self.mostEventStreams {
                eventStreamConnections.removeFirst().cancel()
            }
            onEventStreamCountChanged?(eventStreamConnections.count)
            return
        }
        // The response is marked as the last thing this side will say, and the connection is then
        // left for the phone to close once it has read it all. Closing it here as soon as the
        // bytes were handed over cut a large file short for a phone reading slowly over Wi-Fi
        // (the hand tracker's 15 MB, 2026-12-06).
        connection.send(content: response.serialized(includesBody: request?.method != "HEAD"), contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { [weak self] sendError in
            MainActor.assumeIsolated {
                if sendError != nil { connection.cancel() } else { self?.closeOnceThePhoneHasReadEverything(connection) }
            }
        })
    }

    /// Waits for the phone to close its side, and gives up on one that never does.
    private func closeOnceThePhoneHasReadEverything(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { _, _, _, _ in
            // Anything at all ends it: the phone closed, the connection failed, or it sent more
            // on a connection it was told is finished.
            connection.cancel()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondsAllowedToReadAResponse) { connection.cancel() }
    }

    private func closeEventStream(_ connection: NWConnection) {
        connection.cancel()
        forget(connection)
    }

    private func forget(_ connection: NWConnection) {
        pendingConnections[ObjectIdentifier(connection)] = nil
        guard let streamIndex = eventStreamConnections.firstIndex(where: { $0 === connection }) else { return }
        eventStreamConnections.remove(at: streamIndex)
        onEventStreamCountChanged?(eventStreamConnections.count)
    }
}
