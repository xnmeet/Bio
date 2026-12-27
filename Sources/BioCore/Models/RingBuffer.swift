import Foundation

/// Fixed-capacity ring buffer preserving chronological order for telemetry sparklines.
public struct RingBuffer<Element: Sendable>: Sendable {
    public let capacity: Int
    private var storage: [Element]

    public init(capacity: Int, initialValues: [Element] = []) {
        let safeCap = max(1, capacity)
        self.capacity = safeCap
        if initialValues.count > safeCap {
            self.storage = Array(initialValues.suffix(safeCap))
        } else {
            self.storage = initialValues
        }
    }

    public mutating func append(_ element: Element) {
        if storage.count >= capacity {
            storage.removeFirst(storage.count - capacity + 1)
        }
        storage.append(element)
    }

    public mutating func clear() {
        storage.removeAll(keepingCapacity: true)
    }

    public var values: [Element] { storage }
    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }
    public var latest: Element? { storage.last }
}

extension RingBuffer where Element == Double {
    public var maxValue: Double {
        storage.max() ?? 0
    }

    public var minValue: Double {
        storage.min() ?? 0
    }

    public var averageValue: Double {
        guard !storage.isEmpty else { return 0 }
        return storage.reduce(0, +) / Double(storage.count)
    }
}
