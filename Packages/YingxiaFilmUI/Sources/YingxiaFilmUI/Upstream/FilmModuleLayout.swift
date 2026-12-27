import Foundation

/// Only board presentation. Removing a row never touches a subscription, watch
/// history, favorite or video. Absent ids remain recoverable across refreshes.
struct FilmModuleLayout: Codable, Equatable {
    static let fixed = ["resume", "favorites", "updates", "media", "networks"]

    /// A lazy filtered Collection can revisit indices while slicing. A mutable
    /// membership test there can change startIndex after prefix found its end.
    static func preview<Item: Identifiable>(_ items: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        var result: [Item] = []
        for item in items where seen.insert(item.id).inserted {
            result.append(item)
            if result.count == 14 { break }
        }
        return result
    }
    var order: [String] = []
    var hidden: Set<String> = []
    var removed: Set<String> = []
    var banner = "updates"
    var bannerOff = false
    var symbol: String?

    func arranged(_ ids: [String], editing: Bool) -> [String] {
        let available = Set(ids)
        var seen = Set<String>()
        return (order + ids).filter { id in
            available.contains(id) && !removed.contains(id) && (editing || !hidden.contains(id)) && seen.insert(id).inserted
        }
    }
    mutating func toggle(_ id: String) {
        if !hidden.insert(id).inserted { hidden.remove(id) }
        if banner == id && hidden.contains(id) { bannerOff = true }
    }
    mutating func remove(_ id: String) {
        removed.insert(id); hidden.remove(id)
        if banner == id { bannerOff = true }
    }
    mutating func move(_ id: String, step: Int, within ids: [String]) {
        var rows = arranged(ids, editing: true)
        guard let index = rows.firstIndex(of: id), (step == 1 || step == -1), rows.indices.contains(index + step) else { return }
        rows.swapAt(index, index + step)
        order = rows
    }
    mutating func selectBanner(_ id: String) {
        banner = id; bannerOff = false; hidden.remove(id); removed.remove(id)
    }
    mutating func copyRow(_ id: String, from source: FilmModuleLayout) {
        removed.remove(id); hidden.remove(id)
        order.removeAll { $0 == id }
        let position = source.order.firstIndex(of: id) ?? Self.fixed.firstIndex(of: id) ?? order.count
        order.insert(id, at: min(position, order.count))
    }
}
