import Foundation
import Network
import Security

// A small HTTP/1.1 server for iPhone Access: just what Safari needs to show a
// page, load pictures and play a video from the middle. It knows nothing of
// files or passwords; `PhoneRouter` decides what is answered.

struct HTTPRequest: Equatable {
    var method: String
    var path: String
    var query: [String: String] = [:]
    /// By name in lower case.
    var headers: [String: String] = [:]
    var body = Data()

    static let maximumHead = 16 * 1024
    /// The longest body accepted: a password or a path.
    static let maximumBody = 8 * 1024

    /// Reads the request line and the headers, without the empty line after them.
    static func parse(head: Data) -> HTTPRequest? {
        guard let text = String(data: head, encoding: .utf8) else { return nil }
        var lines = text.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2] == "HTTP/1.1" || first[2] == "HTTP/1.0", first[1].hasPrefix("/"),
              !first[0].isEmpty, first[0].allSatisfy({ $0.isASCII && $0.isUppercase }) else { return nil }
        let parts = first[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        guard let path = String(parts[0]).removingPercentEncoding, !path.contains("\0") else { return nil }
        var request = HTTPRequest(method: String(first[0]), path: path)
        for pair in parts.count > 1 ? parts[1].split(separator: "&") : [] {
            let sides = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let name = String(sides[0]).removingPercentEncoding,
                  let value = (sides.count > 1 ? String(sides[1]) : "").removingPercentEncoding else { return nil }
            request.query[name] = value
        }
        for line in lines where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return nil }
            let name = line[..<colon].lowercased()
            // Two lengths or hosts, or a space before the colon, are signs of a trick.
            guard !name.contains(where: \.isWhitespace), request.headers[name] == nil || !["host", "content-length"].contains(name) else { return nil }
            request.headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return request
    }

    /// Whether the answer may be compressed this way.
    func accepts(_ encoding: String) -> Bool {
        (headers["accept-encoding"] ?? "").lowercased().split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == encoding }
    }

    func cookie(_ name: String) -> String? {
        for pair in (headers["cookie"] ?? "").split(separator: ";") {
            let sides = pair.split(separator: "=", maxSplits: 1)
            if sides.count == 2, sides[0].trimmingCharacters(in: .whitespaces) == name { return sides[1].trimmingCharacters(in: .whitespaces) }
        }
        return nil
    }

    enum Part: Equatable { case all, bytes(Range<Int64>), impossible }

    /// The part of a file asked for, which is how Safari plays a video. Several
    /// parts at once are answered with the whole file, as HTTP allows.
    func part(of size: Int64) -> Part {
        guard let range = headers["range"], range.hasPrefix("bytes="), !range.contains(",") else { return .all }
        let sides = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 2, sides.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return .all }
        switch (Int64(sides[0]), Int64(sides[1])) {
        case (let from?, nil) where sides[1].isEmpty:
            return from < size ? .bytes(from..<size) : .impossible
        case (let from?, let to?):
            guard from <= to else { return .all }
            return from < size ? .bytes(from..<min(to, size - 1) + 1) : .impossible
        case (nil, let last?) where sides[0].isEmpty:
            return last > 0 && size > 0 ? .bytes(max(0, size - last)..<size) : .impossible
        default: return .all
        }
    }
}

struct HTTPResponse {
    enum Body {
        case data(Data)
        case file(FileHandle, Range<Int64>)

        var count: Int64 {
            switch self {
            case .data(let data): return Int64(data.count)
            case .file(_, let range): return range.upperBound - range.lowerBound
            }
        }
    }

    var status: Int
    var headers: [String: String] = [:]
    var body = Body.data(Data())

    private static let reasons = [200: "OK", 204: "No Content", 206: "Partial Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                                  404: "Not Found", 405: "Method Not Allowed", 413: "Content Too Large", 415: "Unsupported Media Type",
                                  416: "Range Not Satisfiable", 421: "Misdirected Request", 422: "Unprocessable Content",
                                  429: "Too Many Requests", 431: "Request Header Fields Too Large", 500: "Internal Server Error"]

    func head(keepAlive: Bool) -> Data {
        var lines = ["HTTP/1.1 \(status) \(Self.reasons[status] ?? "Status")"]
        var all = headers
        all["Content-Length"] = String(body.count)
        all["Connection"] = keepAlive ? "keep-alive" : "close"
        for (name, value) in all.sorted(by: { $0.key < $1.key }) {
            // A line break in a value would start a header of its own.
            lines.append("\(name): \(value.filter { !$0.isNewline && $0 != "\0" })")
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }
}

final class PhoneServer: @unchecked Sendable {
    typealias Handler = @Sendable (HTTPRequest) async -> HTTPResponse

    private let queue = DispatchQueue(label: "com.kristof.finderplus.phone", qos: .userInitiated)
    private let listener: NWListener
    private let handler: Handler
    private var connections: [ObjectIdentifier: PhoneConnection] = [:]
    private static let maximumConnections = 48

    /// Port 0 lets macOS choose, for tests.
    init(port: UInt16, identity: SecIdentity, handler: @escaping Handler) throws {
        let tls = NWProtocolTLS.Options()
        guard let identity = sec_identity_create(identity) else { throw ProtectionError.randomFailure }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        // IPv6 addresses of a home network are often reachable from the internet; private IPv4 ones aren't.
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port) ?? .any)
        self.handler = handler
    }

    /// Reports the port once it listens, or why it can't.
    func start(_ changed: @escaping @Sendable (Result<UInt16, Error>) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: changed(.success(self?.listener.port?.rawValue ?? 0))
            case .failed(let error), .waiting(let error): changed(.failure(error))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
    }

    func stop() {
        queue.async {
            self.listener.cancel()
            self.connections.values.forEach { $0.close() }
            self.connections = [:]
        }
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < Self.maximumConnections, Self.isLocal(connection.endpoint) else { connection.cancel(); return }
        let peer = PhoneConnection(connection, queue: queue, handler: handler)
        let id = ObjectIdentifier(peer)
        connections[id] = peer
        peer.start { [weak self] in self?.connections[id] = nil }
    }

    private static func isLocal(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(.ipv4(let address), _) = endpoint else { return false }
        return LocalAddress.isPrivate(address.rawValue.map(String.init).joined(separator: "."))
    }
}

/// One connection of the phone: request after request, all on the server's queue.
private final class PhoneConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let handler: PhoneServer.Handler
    private var buffer = Data()
    private var ended: (() -> Void)?
    private var timer: DispatchSourceTimer?
    private var lastActivity = Date()
    private var isAnswering = false
    private static let chunk = 512 * 1024

    init(_ connection: NWConnection, queue: DispatchQueue, handler: @escaping PhoneServer.Handler) {
        self.connection = connection
        self.queue = queue
        self.handler = handler
    }

    func start(_ ended: @escaping () -> Void) {
        self.ended = ended
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        // Also ends a connection that never finishes its handshake or its request.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 15, repeating: 15)
        timer.setEventHandler { [weak self] in
            guard let self, !self.isAnswering, Date().timeIntervalSince(self.lastActivity) > 60 else { return }
            self.close()
        }
        timer.resume()
        self.timer = timer
        connection.start(queue: queue)
        receive()
    }

    func close() {
        timer?.cancel()
        timer = nil
        connection.cancel()
        ended?()
        ended = nil
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, self.ended != nil else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.lastActivity = Date()
                self.next(isComplete: isComplete)
            } else if isComplete || error != nil {
                self.close()
            } else {
                self.receive()
            }
        }
    }

    /// Answers the request at the start of the buffer once all of it has arrived.
    private func next(isComplete: Bool = false) {
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            if buffer.count > HTTPRequest.maximumHead { refuse(431) } else if isComplete { close() } else { receive() }
            return
        }
        guard end.lowerBound - buffer.startIndex <= HTTPRequest.maximumHead else { return refuse(431) }
        guard var request = HTTPRequest.parse(head: Data(buffer[..<end.lowerBound])), request.headers["transfer-encoding"] == nil else { return refuse(400) }
        let announced = request.headers["content-length"] ?? "0"
        guard let length = Int(announced), length >= 0 else { return refuse(400) }
        guard length <= HTTPRequest.maximumBody else { return refuse(413) }
        guard buffer.endIndex - end.upperBound >= length else {
            if isComplete { close() } else { receive() }
            return
        }
        request.body = Data(buffer[end.upperBound..<end.upperBound + length])
        buffer = Data(buffer[(end.upperBound + length)...])
        isAnswering = true
        let asked = request
        Task {
            let response = await handler(asked)
            queue.async { self.send(response, to: asked) }
        }
    }

    private func refuse(_ status: Int) {
        isAnswering = true
        send(HTTPResponse(status: status), to: nil)
    }

    private func send(_ response: HTTPResponse, to request: HTTPRequest?) {
        guard ended != nil else { return }
        let keepAlive = request.map { $0.headers["connection"]?.lowercased() != "close" } ?? false
        var head = response.head(keepAlive: keepAlive)
        // The length is announced also when only the headers were asked for.
        let isHead = request?.method == "HEAD"
        if case .data(let data) = response.body, !isHead { head.append(data) }
        connection.send(content: head, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            guard error == nil else { return self.close() }
            if case .file(let handle, let range) = response.body, !isHead {
                self.stream(handle, range, keepAlive: keepAlive)
            } else {
                self.finished(keepAlive: keepAlive)
            }
        })
    }

    /// Reads the next piece only when the last one is on its way, so that a long
    /// video never sits in memory. Reading is off the queue: a slow drive must
    /// not hold up the other connections.
    private func stream(_ handle: FileHandle, _ range: Range<Int64>, keepAlive: Bool) {
        guard !range.isEmpty else { return finished(keepAlive: keepAlive) }
        DispatchQueue.global(qos: .userInitiated).async {
            let count = Int(min(Int64(Self.chunk), range.upperBound - range.lowerBound))
            let data = try? { try handle.seek(toOffset: UInt64(range.lowerBound)); return try handle.read(upToCount: count) }()
            self.queue.async {
                // A file that got shorter can't keep what was announced: only ending the connection says so.
                guard self.ended != nil, let data, !data.isEmpty else { return self.close() }
                self.connection.send(content: data, completion: .contentProcessed { error in
                    guard error == nil else { return self.close() }
                    self.stream(handle, range.lowerBound + Int64(data.count)..<range.upperBound, keepAlive: keepAlive)
                })
            }
        }
    }

    private func finished(keepAlive: Bool) {
        isAnswering = false
        lastActivity = Date()
        guard keepAlive else {
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in self?.close() })
            return
        }
        if buffer.isEmpty { receive() } else { next() }
    }
}
