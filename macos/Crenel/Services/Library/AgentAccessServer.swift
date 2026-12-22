import Foundation
import Network
import Observation
import Security

/// Listens on this Mac only. One request per connection.
final class AgentAccessServer: @unchecked Sendable {
    enum Failure: Error { case portInUse, unavailable }

    static let maximumConnections = 16
    private let queue = DispatchQueue(label: "Crenel.agent-access")
    private let handler: AgentAccessHandler
    private let timeout: TimeInterval
    // Touched on `queue` only.
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    init(handler: AgentAccessHandler, timeout: TimeInterval = 15) {
        self.handler = handler
        self.timeout = timeout
    }

    /// Returns once the port is open. `onFailure` runs when it closes later on its own.
    func start(onFailure: @escaping @Sendable () -> Void) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: handler.port) ?? .any)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async {
                self.listener = listener
                var waiting: CheckedContinuation<Void, any Error>? = continuation
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        waiting?.resume()
                        waiting = nil
                    case .failed(let error), .waiting(let error):
                        listener.cancel()
                        if let pending = waiting {
                            waiting = nil
                            pending.resume(throwing: error == .posix(.EADDRINUSE) ? Failure.portInUse : Failure.unavailable)
                        } else {
                            onFailure()
                        }
                    case .cancelled:
                        waiting?.resume(throwing: Failure.unavailable)
                        waiting = nil
                    default: break
                    }
                }
                listener.start(queue: self.queue)
            }
        }
    }

    func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            self.connections.values.forEach { $0.cancel() }
            self.connections = [:]
        }
    }

    private func accept(_ connection: NWConnection) {
        guard listener != nil, connections.count < Self.maximumConnections else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed: connection.cancel()
            case .cancelled:
                self?.connections[id] = nil
                connection.stateUpdateHandler = nil
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) { [weak self, weak connection] in
            guard let self, let connection, self.reading.contains(id) else { return }
            connection.cancel()
        }
        reading.insert(id)
        read(connection, Data())
    }

    /// Connections whose request hasn't fully arrived.
    private var reading = Set<ObjectIdentifier>()

    private func read(_ connection: NWConnection, _ received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let id = ObjectIdentifier(connection)
            let buffer = received + (data ?? Data())
            switch AgentHTTPRequest.parse(buffer) {
            case .incomplete:
                if isComplete || error != nil {
                    self.reading.remove(id)
                    connection.cancel()
                } else {
                    self.read(connection, buffer)
                }
            case .invalid(let status):
                self.reading.remove(id)
                self.send(AgentHTTPResponse(status: status), on: connection)
            case .complete(let request):
                self.reading.remove(id)
                let handler = self.handler
                Task {
                    let response = await handler.respond(to: request)
                    self.queue.async { self.send(response, on: connection) }
                }
            }
        }
    }

    private func send(_ response: AgentHTTPResponse, on connection: NWConnection) {
        connection.send(content: response.encoded, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

/// Whether outside agents may read meetings, for Settings and the notch.
@MainActor
@Observable
final class AgentAccess {
    enum State: Equatable { case off, starting, on, failed(String) }

    private(set) var state = State.off
    /// True for a moment around each read; the closed notch shows it.
    private(set) var isReading = false {
        didSet { if isReading != oldValue { onReading(isReading) } }
    }

    nonisolated static let port: UInt16 = 47_318
    static var address: String { "http://127.0.0.1:\(port)\(AgentAccessHandler.path)" }

    @ObservationIgnored var onReading: (Bool) -> Void = { _ in }
    @ObservationIgnored private let library: MeetingLibrary
    @ObservationIgnored private let tokens: any APIKeyRepository
    @ObservationIgnored private let port: UInt16
    @ObservationIgnored private var server: AgentAccessServer?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var fade: Task<Void, Never>?
    @ObservationIgnored private var isWanted = false

    init(library: MeetingLibrary, port: UInt16 = AgentAccess.port,
         tokens: any APIKeyRepository = KeychainAPIKeyRepository(service: KeychainAPIKeyRepository.agentAccessService)) {
        self.library = library
        self.port = port
        self.tokens = tokens
    }

    /// Follows the switch in Settings. Turning it off closes the port at once.
    func apply(_ isOn: Bool) {
        guard isOn != isWanted else { return }
        isWanted = isOn
        restart()
    }

    func retry() { if isWanted { restart() } }

    /// Makes the old connection command stop working.
    func replaceToken() async {
        try? await tokens.deleteAPIKey()
        if isWanted { restart() }
    }

    /// "Delete all data": closes the port and removes the token.
    func forget() async throws {
        apply(false)
        try await tokens.deleteAPIKey()
    }

    /// What to paste into Terminal to connect Claude Code; nil until there is a token.
    func claudeCommand() async -> String? {
        guard let token = try? await tokens.apiKey() else { return nil }
        return "claude mcp add --transport http crenel http://127.0.0.1:\(port)\(AgentAccessHandler.path) --header \"Authorization: Bearer \(token)\""
    }

    func token() async -> String? { (try? await tokens.apiKey()) ?? nil }

    /// Waits for the last change to settle.
    func settle() async { await work?.value }

    private func restart() {
        server?.stop()
        server = nil
        work?.cancel()
        guard isWanted else { state = .off; return }
        state = .starting
        work = Task { [weak self] in await self?.open() }
    }

    private func open() async {
        do {
            let token: String
            if let saved = try await tokens.apiKey(), !saved.isEmpty { token = saved } else {
                token = try Self.makeToken()
                try await tokens.saveAPIKey(token)
            }
            guard !Task.isCancelled else { return }
            let server = AgentAccessServer(handler: AgentAccessHandler(library: library, token: token, port: port) { [weak self] in
                Task { @MainActor in self?.noteReading() }
            })
            try await server.start { [weak self, weak server] in
                Task { @MainActor in
                    guard let self, let server, self.server === server else { return }
                    self.server = nil
                    self.state = .failed(String(localized: "The connection closed. Try again."))
                }
            }
            guard !Task.isCancelled else { return server.stop() }
            self.server = server
            state = .on
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed((error as? AgentAccessServer.Failure) == .portInUse
                ? String(localized: "Another app is using port \(String(port)).")
                : String(localized: "Agent access couldn’t start. Try again."))
        }
    }

    private func noteReading() {
        guard isWanted else { return }
        isReading = true
        fade?.cancel()
        fade = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.isReading = false
        }
    }

    private static func makeToken() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw AgentAccessServer.Failure.unavailable }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
