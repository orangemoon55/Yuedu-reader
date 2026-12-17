/// Shared first-page/pagination identity policy: first occurrence wins, in server order.
/// Keep media-type-qualified item keys and person IDs; never substitute array positions.
enum LocalCatalogSearchResults {
    static func merging<Element, ID: Hashable>(_ existing: [Element], _ incoming: [Element],
                                               by id: KeyPath<Element, ID>) -> [Element] {
        var seen = Set<ID>()
        return [existing, incoming].joined().filter { seen.insert($0[keyPath: id]).inserted }
    }
}
