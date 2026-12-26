import Foundation
import Testing
@testable import RedmiBudsBar

@Suite struct PanelRequestTests {
    @Test func convertsATopLeftFrameToAppKitCoordinates() throws {
        let url = try #require(URL(string: "redmibudsbar://toggle-panel?x=1200&y=0&w=30&h=24"))
        let request = try #require(PanelRequest(url: url))
        #expect(request.anchor(primaryScreenMaxY: 900) == CGRect(x: 1200, y: 876, width: 30, height: 24))
    }

    @Test(arguments: [
        "redmibudsbar://toggle-panel", "redmibudsbar://toggle-panel?x=1&y=1&w=30",
        "redmibudsbar://toggle-panel?x=1&y=1&w=30&h=24&z=1", "redmibudsbar://toggle-panel?x=1&y=1&w=0&h=24",
        "redmibudsbar://toggle-panel?x=1&y=1&w=257&h=24", "redmibudsbar://toggle-panel?x=1&y=1&w=30&h=129",
        "redmibudsbar://toggle-panel?x=nan&y=1&w=30&h=24", "redmibudsbar://toggle-panel?x=inf&y=1&w=30&h=24",
        "redmibudsbar://toggle-panel?x=a&y=1&w=30&h=24", "redmibudsbar://quit?x=1&y=1&w=30&h=24",
        "https://toggle-panel?x=1&y=1&w=30&h=24",
    ])
    func rejectsAnythingElse(_ string: String) throws {
        #expect(PanelRequest(url: try #require(URL(string: string))) == nil)
    }
}
