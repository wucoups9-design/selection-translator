import AppKit

@main
struct ServiceSelectionTests {
    static func main() throws {
        let before = NSPasteboard.general.changeCount
        let temporary = NSPasteboard.withUniqueName()
        defer { temporary.releaseGlobally() }
        precondition(ServiceSelection.parse(nil) == .missing)
        precondition(ServiceSelection.parse("  中文 ") == .missing)
        precondition(ServiceSelection.parse(String(repeating: "a", count: 2001)) == .tooLong)
        let phrase = ServiceSelection.english("Good morning")
        precondition(temporary.setString("  Good\nmorning ", forType: .string))
        precondition(ServiceSelection.parse(ServiceSelection.read(temporary)) == phrase)
        let attributed = NSAttributedString(string: "Good morning")
        let rtf = try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                      documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        temporary.clearContents()
        precondition(temporary.setData(rtf, forType: .rtf))
        precondition(ServiceSelection.parse(ServiceSelection.read(temporary)) == phrase)
        precondition(before == NSPasteboard.general.changeCount)
        // Close even while the result is pending, without consulting the foreground PID.
        precondition(phrase.shouldClose(previous: phrase, active: true))
        precondition(!phrase.shouldClose(previous: .english("morning"), active: true))
        precondition(!phrase.shouldClose(previous: phrase, active: false))
        precondition(!phrase.shouldClose(previous: nil, active: false))
        precondition(ServiceSelection.missing.shouldClose(previous: phrase, active: true))
        precondition(ServiceSelection.tooLong.shouldClose(previous: .tooLong, active: true))
        precondition(phrase.shouldClose(previous: nil, active: true)) // OCR
        precondition(!ServiceSelection.missing.shouldClose(previous: nil, active: false))
        precondition(ServiceSelection.parse(" Good\n  morning ").shouldClose(previous: phrase, active: true))

        // No dismissal from elapsed time, a release, or interaction with the panel itself.
        var outside = OutsideClick(count: 87)
        func press(_ count: UInt32, direct: Bool = false, inside: Bool = false,
                   menu: Bool = false, down: Bool = false) -> Bool {
            outside.shouldDismiss(count: count, directDown: direct, inside: inside,
                                  inMenuBar: menu, buttonIsDown: down)
        }
        for _ in 0..<200 { precondition(!press(87)) }
        precondition(!press(88, direct: true, inside: true, down: true))
        precondition(!press(88, down: true))
        precondition(!press(88))
        precondition(!press(89, menu: true))
        precondition(!press(89))
        precondition(press(90))  // a fast tap between polls with no AppKit event
        precondition(press(90, direct: true)) // delivered event without counter
        precondition(press(91, direct: true))
        precondition(!press(91))
        precondition(!press(92, inside: true))
        precondition(!press(92))
        precondition(press(93, down: true))
        precondition(OutsideClick.screenPoint(CGPoint(x: -8, y: -20), mainScreenTop: 982)
                     == CGPoint(x: -8, y: 1002))
        let info = try NSDictionary(contentsOf: URL(fileURLWithPath: "Info.plist"), error: ())
        let services = info["NSServices"] as! [[String:Any]]
        precondition(services.count == 1)
        precondition(services[0]["NSReturnTypes"] == nil)
        precondition((services[0]["NSKeyEquivalent"] as? [String:String])?["default"] == "^z")
        precondition(services[0]["NSMessage"] as? String == "translateSelection")
        print("PASS plain/RTF text, length limits, service shortcut, active repeat, changed selection, click fallback and panel exclusion, clipboard unchanged")
    }
}
