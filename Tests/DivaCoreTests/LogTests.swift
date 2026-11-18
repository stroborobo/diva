import DivaCore
import Testing

@Test func pollsShowsEachReplyAsOneCharacter() {
    #expect(DivaLog.polls(["0", nil, "0", "1"]) == "0-01")
    #expect(DivaLog.polls([]) == "")
}
