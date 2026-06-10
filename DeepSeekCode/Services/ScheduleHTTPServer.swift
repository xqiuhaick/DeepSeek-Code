import Foundation
import Network

// MARK: - Local HTTP server for background schedule ticks

@MainActor
final class ScheduleHTTPServer {
    private var listener: NWListener?
    private var secret: String = ""
    private var onTick: (() -> Void)?

    var port: UInt16 = 8788
    var isRunning: Bool { listener != nil }

    func start(port: UInt16 = 8788, secret: String, onTick: @escaping () -> Void) {
        stop()
        self.port = port
        self.secret = secret
        self.onTick = onTick
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let listener = try NWListener(using: .tcp, on: nwPort)
            listener.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.handle(conn) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            NSLog("ScheduleHTTPServer failed: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            Task { @MainActor in
                guard let self, let data, let req = String(data: data, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                let authorized = req.contains("Bearer \(self.secret)") || req.contains("Authorization: Bearer \(self.secret)")
                let isTick = req.contains("POST") && req.contains("/v1/schedule/tick")
                if authorized && isTick {
                    self.onTick?()
                    self.respond(connection, status: 200, body: "{\"ok\":true}")
                } else {
                    self.respond(connection, status: 401, body: "{\"error\":\"unauthorized\"}")
                }
            }
        }
    }

    private func respond(_ connection: NWConnection, status: Int, body: String) {
        let response = """
        HTTP/1.1 \(status) OK\r
        Content-Type: application/json\r
        Content-Length: \(body.utf8.count)\r
        Connection: close\r
        \r
        \(body)
        """
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
