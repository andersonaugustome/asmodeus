import Foundation
import SharedModels

actor EventHub {
    private var subscribers: [UUID: AsyncStream<StreamMessage>.Continuation] = [:]

    func subscribe() -> AsyncStream<StreamMessage> {
        let id = UUID()
        return AsyncStream { continuation in
            subscribers[id] = continuation
            continuation.onTermination = { _ in
                Task { await self.unsubscribe(id) }
            }
        }
    }

    func publish(_ message: StreamMessage) {
        for continuation in subscribers.values {
            continuation.yield(message)
        }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }
}
