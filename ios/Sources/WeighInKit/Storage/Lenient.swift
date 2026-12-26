import Foundation

/// A list that leaves out what can't be read.
struct Lossy<Element: Decodable>: Decodable {
    var values: [Element] = []
    /// How many were left out.
    var left = 0

    private struct Anything: Decodable {
        init(from decoder: Decoder) throws {}
    }

    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        while !list.isAtEnd {
            if let value = try? list.decode(Element.self) {
                values.append(value)
                continue
            }
            left += 1
            let before = list.currentIndex
            if (try? list.decodeNil()) != true { _ = try? list.decode(Anything.self) }
            if list.currentIndex == before { break }
        }
    }
}

extension KeyedDecodingContainer {
    /// Nil when it is missing or something else than expected.
    func value<T: Decodable>(_ key: Key) -> T? { (try? decodeIfPresent(T.self, forKey: key)) ?? nil }

    func list<T: Decodable>(_ key: Key) -> [T] { ((try? decodeIfPresent(Lossy<T>.self, forKey: key)) ?? nil)?.values ?? [] }
}
