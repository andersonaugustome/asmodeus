import Foundation

actor RateLimiter {
    private var hits: [String: [Date]] = [:]
    private var counters: [String: [Date]] = [:]

    func recordHit(key: String, now: Date = Date()) {
        hits[key, default: []].append(now)
        prune(&hits[key]!, olderThan: now.addingTimeInterval(-120))
    }

    func count(key: String, window: TimeInterval, now: Date = Date()) -> Int {
        guard var values = hits[key] else { return 0 }
        prune(&values, olderThan: now.addingTimeInterval(-window))
        hits[key] = values
        return values.count
    }

    func recordCounter(key: String, now: Date = Date()) {
        counters[key, default: []].append(now)
        prune(&counters[key]!, olderThan: now.addingTimeInterval(-3600))
    }

    func counter(key: String, window: TimeInterval, now: Date = Date()) -> Int {
        guard var values = counters[key] else { return 0 }
        prune(&values, olderThan: now.addingTimeInterval(-window))
        counters[key] = values
        return values.count
    }

    func reset() {
        hits.removeAll()
        counters.removeAll()
    }

    private func prune(_ values: inout [Date], olderThan cutoff: Date) {
        if let index = values.firstIndex(where: { $0 >= cutoff }) {
            if index > 0 {
                values.removeFirst(index)
            }
        } else {
            values.removeAll()
        }
    }
}
