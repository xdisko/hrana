import Foundation

/// Counts the parts of a file that could not be read.
final class Losses: @unchecked Sendable {
    static let key = CodingUserInfoKey(rawValue: "losses")!
    var count = 0
}

/// Reads what it can: one unknown action, e.g. from a newer version, must not throw away everything else.
struct Lenient<Key: CodingKey> {
    let container: KeyedDecodingContainer<Key>
    private let losses: Losses?

    init(_ decoder: Decoder, _ keys: Key.Type) throws {
        container = try decoder.container(keyedBy: keys)
        losses = decoder.userInfo[Losses.key] as? Losses
    }

    func optional<T: Decodable>(_ key: Key) -> T? {
        do { return try container.decodeIfPresent(T.self, forKey: key) } catch {
            losses?.count += 1
            return nil
        }
    }
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T { optional(key) ?? fallback }

    /// Drops only the items that cannot be read.
    func list<T: Decodable>(_ key: Key) -> [T] {
        let items: [Item<T>] = value(key, [])
        losses?.count += items.filter { $0.value == nil }.count
        return items.compactMap(\.value)
    }
    private struct Item<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
}
