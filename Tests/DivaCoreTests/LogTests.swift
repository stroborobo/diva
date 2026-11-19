import DivaCore
import Testing

@Test func pollsShowsEachReplyAsOneCharacter() {
    #expect(DivaLog.polls(["", nil, "other", "app"], target: "app") == "0-x1")
    #expect(DivaLog.polls([], target: "app") == "")
}
