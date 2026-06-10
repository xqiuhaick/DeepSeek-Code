import Foundation
import Network

// MARK: - Inbound IM webhook relay (local HTTP)

@MainActor
final class ClawWebhookServer {
    static let shared = ClawWebhookServer()

    private var listener: NWListener?
    var port: UInt16 = 8790
    var onMessage: ((String, String) -> Void)?  // channelLabel, text

    var isRunning: Bool { listener != nil }

    func start(port: UInt16 = 8790, onMessage: @escaping (String, String) -> Void) {
        stop()
        self.port = port
        self.onMessage = onMessage
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let listener = try NWListener(using: .tcp, on: nwPort)
            listener.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.handle(conn) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            NSLog("ClawWebhookServer: \(error)")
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
                defer { connection.cancel() }
                guard let self, let data else { return }
                guard let bodyStart = data.range(of: Data("\r\n\r\n".utf8)) else { return }
                let bodyData = data[bodyStart.upperBound...]
                guard let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                      let text = json["text"] as? String else { return }
                let channel = json["channel"] as? String ?? "webhook"
                self.onMessage?(channel, text)
                self.respond(connection, body: "{\"ok\":true}")
            }
        }
    }

    private func respond(_ connection: NWConnection, body: String) {
        let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in })
    }
}
