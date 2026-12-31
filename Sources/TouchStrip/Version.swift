/// A version as releases are numbered: numbers separated by dots, such as 0.2.0. The tag of a
/// release puts a v in front. Anything else is not a version, so that a tag of another kind is
/// never mistaken for a newer release.
struct Version: Comparable, CustomStringConvertible {
    private let parts: [Int]
    /// The version as it was written, without the v.
    let description: String

    init?(_ text: String) {
        let numbers = text.hasPrefix("v") ? text.dropFirst() : Substring(text)
        var parts: [Int] = []
        for piece in numbers.split(separator: ".", omittingEmptySubsequences: false) {
            // Plain digits, and few enough of them for an Int.
            guard (1...9).contains(piece.count), piece.allSatisfy({ ("0"..."9").contains($0) }),
                  let number = Int(piece) else { return nil }
            parts.append(number)
        }
        self.parts = parts
        description = String(numbers)
    }

    /// A part that is not written counts as zero: 1.0 and 1.0.0 are the same version.
    private func part(_ index: Int) -> Int {
        index < parts.count ? parts[index] : 0
    }

    static func == (left: Version, right: Version) -> Bool {
        !(left < right) && !(right < left)
    }

    static func < (left: Version, right: Version) -> Bool {
        for index in 0..<max(left.parts.count, right.parts.count) where left.part(index) != right.part(index) {
            return left.part(index) < right.part(index)
        }
        return false
    }
}
