import Testing
@testable import NovaKit

@Test func questPhrasesRouteToRook() {
    for t in ["What's next?", "hey nova what should i do", "ab kya karu", "Next task"] { #expect(Router.route(t) == .quest(start: false), "\(t)") }
    for t in ["Start it", "hey nova start it", "shuru karo", "let's start"] { #expect(Router.route(t) == .quest(start: true), "\(t)") }
    // Still what they were: an app launch, a music control.
    #expect(Router.route("start xcode") == .launch("xcode"))
    #expect(Router.route("next song") != .quest(start: false))
}

@Test func rookRepliesCreditRook() {
    #expect(Questline.reply(nil) == "Rook isn't running. Open Questline first.")
    #expect(Questline.reply(.init(quest: nil, next: nil, line: nil)) == "Rook says the list is clear. Rest.")
    #expect(Questline.reply(.init(quest: "2 DSA problems", next: "Swift Day 7", line: nil)) == "Rook says: 2 DSA problems. Then Swift Day 7.")
}
