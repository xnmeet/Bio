/// Keep the chosen drive in view across insertions, removals and volume renames.
package struct StoragePager {
    package private(set) var drives: [StorageSpace] = []
    package private(set) var page = 0
    private var selectedID: String?
    private static let perPage = 2

    package init() {}

    package var count: Int { max(1, (drives.count + Self.perPage - 1) / Self.perPage) }

    package var visible: ArraySlice<StorageSpace> {
        drives.dropFirst(page * Self.perPage).prefix(Self.perPage)
    }

    package mutating func update(_ next: [StorageSpace]) {
        let previous = visible
        drives = next
        if let selectedID, let index = next.firstIndex(where: { $0.id == selectedID }) {
            page = index / Self.perPage
            return
        }
        selectedID = nil
        for drive in previous {
            if let index = next.firstIndex(where: { $0.id == drive.id }) {
                page = index / Self.perPage
                return
            }
        }
        page = min(page, count - 1)
    }

    package mutating func move(forward: Bool) {
        page = (page + (forward ? 1 : count - 1)) % count
        selectedID = nil
    }

    package mutating func show(id: String) {
        guard let index = drives.firstIndex(where: { $0.id == id }) else { return }
        selectedID = id
        page = index / Self.perPage
    }
}
