import Testing
@testable import AudienceFinder

@Suite("Stage")
struct StageTests {
    @Test func allCasesInOrder() {
        #expect(Stage.allCases == [.problem, .solution, .topics, .search])
    }

    @Test func nextStageAdvancesLinearly() {
        #expect(Stage.problem.next == .solution)
        #expect(Stage.solution.next == .topics)
        #expect(Stage.topics.next == .search)
        #expect(Stage.search.next == nil)
    }

    @Test func chatRoleHasAllThreeCases() {
        #expect(ChatRole.allCases == [.user, .assistant, .system])
    }
}
