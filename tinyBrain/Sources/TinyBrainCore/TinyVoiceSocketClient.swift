import Foundation

/// Default-off tinyVoice IPC client. It owns only an in-memory live context
/// and opaque request/ack bytes; it never opens tinyVoice's database.
public final class TinyVoiceSocketClient: @unchecked Sendable {
    private let client: LocalIPCClient
    private let context: LiveSpeechContext
    private let onStatus: @Sendable (String) -> Void
    private let onEnvelopeAck: @Sendable (String, Data) -> Void
    private let lock = NSLock()
    private var connection: LocalIPCConnection?
    private var isReady = false
    private var reader: Task<Void, Never>?

    public init(
        context: LiveSpeechContext,
        socketURL: URL = LocalIPCTransportLimits.defaultSocketURL,
        onStatus: @escaping @Sendable (String) -> Void = { _ in },
        onEnvelopeAck: @escaping @Sendable (String, Data) -> Void = { _, _ in }
    ) {
        self.context = context
        self.onStatus = onStatus
        self.onEnvelopeAck = onEnvelopeAck
        client = LocalIPCClient(socketURL: socketURL)
    }

    deinit { stop() }

    public func start(clientID: String = "tinyBrain") throws {
        lock.lock()
        if connection != nil {
            lock.unlock()
            return
        }
        lock.unlock()

        let opened = try client.connect(timeout: 5)
        try opened.send(message: .handshake(version: LocalIPCWireProtocol.version, clientID: clientID))

        lock.lock()
        connection = opened
        isReady = false
        lock.unlock()

        reader = Task { [weak self, weak opened] in
            guard let self, let opened else { return }
            do {
                while !Task.isCancelled, opened.isOpen {
                    for message in try opened.readNextMessages(timeout: 30) {
                        await self.consume(message)
                    }
                }
            } catch {
                await self.context.stop()
                self.onStatus("Локальний міст роз’єднано: \(error.localizedDescription)")
            }
        }
    }

    public func stop() {
        lock.lock()
        let opened = connection
        connection = nil
        isReady = false
        let task = reader
        reader = nil
        lock.unlock()
        task?.cancel()
        opened?.close()
        client.disconnect()
    }

    public func submit(envelopeID: String, payload: Data) throws {
        lock.lock()
        let opened = connection
        let ready = isReady
        lock.unlock()
        guard let opened, ready else { throw LocalIPCTransportError.connectionClosed }
        try opened.send(message: .submitEnvelope(envelopeID: envelopeID, payload: payload))
    }

    private func consume(_ message: LocalIPCWireMessage) async {
        switch message {
        case .handshakeAck(let version, let status):
            guard version == LocalIPCWireProtocol.version, status == "ok" else {
                onStatus("Локальний міст відхилив підключення.")
                stop()
                return
            }
            markReady()
            onStatus("Підключено до локального tinyVoice.")
        case .sessionBegin(let sessionID, let generation):
            await context.beginSession(sessionID: sessionID, generation: generation)
        case .liveSegment(let segmentID, let meetingID, let speakerID, let startMs, let endMs, let text, let isPartial, let lane, let chunkIndex, let generation):
            _ = await context.receiveSegment(LiveSpeechSegment(
                segmentID: segmentID,
                meetingID: meetingID,
                speakerID: speakerID,
                startMs: startMs,
                endMs: endMs,
                text: text,
                isPartial: isPartial,
                lane: lane,
                chunkIndex: chunkIndex,
                generation: generation,
                revision: generation
            ))
        case .retractSegment(let segmentID, let generation):
            let snapshot = await context.snapshot()
            guard snapshot.generation == generation else { return }
            _ = await context.retractPartial(segmentID: segmentID)
        case .sessionStop(let generation):
            let snapshot = await context.snapshot()
            guard snapshot.generation == generation else { return }
            await context.stop()
        case .envelopeAck(let envelopeID, let payload):
            onEnvelopeAck(envelopeID, payload)
        case .handshake, .submitEnvelope, .ping, .pong:
            break
        }
    }

    private func markReady() {
        lock.lock()
        isReady = true
        lock.unlock()
    }
}
