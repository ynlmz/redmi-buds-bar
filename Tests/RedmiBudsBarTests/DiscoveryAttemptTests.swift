import Testing
@testable import RedmiBudsBar

@Test func fastReattemptIgnoresOldSDPAndTimeoutForTheSameDevice() {
    let gate = DiscoveryAttempt()
    let first = gate.begin()
    gate.cancel()
    let next = gate.begin()
    #expect(!gate.claim(first))
    #expect(gate.claim(next))
    #expect(!gate.claim(first))
    #expect(!gate.claim(next))
}
