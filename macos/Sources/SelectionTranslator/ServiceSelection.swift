import AppKit

enum ServiceSelection: Equatable {
    case missing, tooLong
    case english(String)

    // NSServices can report the helper, a window's owner, or a different
    // frontmost app during delivery. The active request, not that PID or a
    // transient isVisible flag, determines whether a repeat means "dismiss".
    func shouldClose(previous: Self?, active: Bool) -> Bool {
        guard active else { return false }
        if case .english = self, let previous { return self == previous }
        return true
    }

    static func read(_ board: NSPasteboard) -> String? {
        guard board.name != .general else { return nil }
        if let text = board.string(forType: .string) ?? board.string(forType: .init("NSStringPboardType")) {
            return text
        }
        if let data = board.data(forType: .rtf) {
            return NSAttributedString(rtf: data, documentAttributes: nil)?.string
        }
        return nil
    }

    static func parse(_ raw: String?) -> Self {
        guard let raw else { return .missing }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard value.count <= 2000 else { return .tooLong }
        guard value.range(of: "[A-Za-z]", options: .regularExpression) != nil else { return .missing }
        return .english(value)
    }
}
