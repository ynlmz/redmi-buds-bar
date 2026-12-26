import XCTest
@testable import BudsProtocol

final class SessionTests: XCTestCase {
    private func makeSession() -> BudsSession {
        BudsSession(challenge: { hex(Fixture.challengeFromPhone) })
    }

    func testBeginSendsAuthChallenge() {
        var session = makeSession()
        XCTAssertEqual(session.begin(), [hex(Fixture.phoneAuthChallenge)])
    }

    func testLiteStartsWithDirectStateRequests() {
        var session = BudsSession(model: .buds6Lite)
        XCTAssertEqual(session.begin(), [
            hex("fedcbac002000500ffffffffef"),
            hex("fedcbac009000501ffffffffef"),
            hex("fedcbac0f300050200070037ef"),
        ])
        let reply = session.receive(hex("fedcba00020007000004075f2cffef"))
        guard case .deviceInfo(let info)? = reply.events.first else { return XCTFail("expected device info") }
        XCTAssertEqual(info.battery?.left?.percent, 95)
    }

    func testLiteNoiseModesAndNotificationAcknowledgement() {
        var session = BudsSession(model: .buds6Lite)
        _ = session.begin()
        XCTAssertEqual(session.send(.setNoiseMode(.noiseCancelling)), [hex("fedcbac008000403020401ef")])
        XCTAssertEqual(session.send(.setNoiseMode(.off)), [hex("fedcbac008000404020400ef")])
        XCTAssertEqual(session.send(.setNoiseMode(.transparency)), [hex("fedcbac008000405020402ef")])
        let update = session.receive(hex("fedcbac7f400064e04000b0203ef"))
        XCTAssertEqual(update.events, [.config([.noiseModeChanged(mode: .transparency, strength: 3)])])
        XCTAssertEqual(update.outgoing, [hex("fedcba00f40002004eef")])
        XCTAssertEqual(session.receive(hex("fedcba000800020005ef")).events, [.commandAcknowledged(.anc)])
    }

    func testLiteReadsBackThePresetOnlyAfterItsWriteIsAcknowledged() {
        var session = BudsSession(model: .buds6Lite)
        _ = session.begin()
        XCTAssertEqual(session.send(.setEqualizerPreset(.treble)), [hex("fedcbac0f200050303000706ef")])
        XCTAssertTrue(session.receive(hex("fedcba00f200020002ef")).outgoing.isEmpty)
        XCTAssertEqual(session.receive(hex("fedcba00f200020003ef")).outgoing, [hex("fedcbac0f30003040007ef")])
        XCTAssertEqual(session.receive(hex("fedcba00f30006000203000705ef")).events, [.config([.equalizerPreset(.bass)])])
        XCTAssertEqual(session.receive(hex("fedcba00f30006000403000706ef")).events, [.equalizerReadback([.equalizerPreset(.treble)])])
    }

    func testLiteCustomCurvesWriteAfterCustomSlotAcknowledgement() {
        let manual = EqualizerCurve.flat.settingGain(4, at: 0).settingGain(-3, at: 8)
        for curve in [CustomEqualizerPreset.vocalClarity.curve, CustomEqualizerPreset.bassBoost.curve, manual] {
            var session = BudsSession(model: .buds6Lite)
            _ = session.begin()
            XCTAssertEqual(session.send(.setCustomEqualizer(curve)), [hex("fedcbac0f20005030300070aef")])
            XCTAssertTrue(session.receive(hex("fedcba00f200020002ef")).outgoing.isEmpty)
            let curveWrite = session.receive(hex("fedcba00f200020003ef")).outgoing
            let expectedCurve = hex("fedcbac0f2002604") + curve.encodePayload() + [0xEF]
            XCTAssertEqual(curveWrite, [expectedCurve])
            XCTAssertEqual(session.receive(hex("fedcba00f200020004ef")).outgoing, [hex("fedcbac0f300050500070037ef")])

            var entry: [UInt8] = [0, 0, 0x37, 5, 0, 1, 0, 0, 0, 10]
            for (frequency, gain) in zip(EqualizerCurve.bandFrequencies, curve.gains) {
                entry += [UInt8(frequency >> 8), UInt8(frequency & 0xFF), EqualizerCurve.levelCode(for: gain)]
            }
            entry[0] = UInt8(entry.count - 1)
            let payload = [UInt8(3), 0, 7, EqualizerPreset.custom.rawValue] + entry
            let reported = Message(type: .unknown(0x00), opcode: .getConfig, sequence: 5, payload: payload)
            var confirmed = DeviceState()
            for event in session.receive(reported.encode()).events {
                guard case .equalizerReadback = event else { return XCTFail("expected a tagged EQ readback") }
                confirmed.apply(event, model: .buds6Lite)
            }
            XCTAssertEqual(confirmed.equalizerPreset, .custom)
            XCTAssertEqual(confirmed.equalizerCurve, curve)
        }
    }

    func testRejectedResponseNeverConfirmsConnectionOrANCSwitch() {
        var session = BudsSession(model: .buds6Lite)
        for rejected in ["fedcba000200020101ef", "fedcba000800020302ef"] {
            let output = session.receive(hex(rejected))
            guard case .unhandled(let reply)? = output.events.first else {
                return XCTFail("a rejected response must not report success")
            }
            XCTAssertEqual(reply.encode(), hex(rejected))
        }
    }

    /// Replays the captured handshake and checks every frame the phone sent.
    func testFullHandshakeReplay() {
        var session = makeSession()
        _ = session.begin()

        var out = session.receive(hex(Fixture.budsAuthResponse))
        XCTAssertEqual(out.outgoing, [hex(Fixture.phoneAuthConfirm)])

        out = session.receive(hex(Fixture.budsAuthConfirmResponse))
        XCTAssertTrue(out.outgoing.isEmpty)

        out = session.receive(hex(Fixture.budsAuthChallenge))
        XCTAssertEqual(out.outgoing, [hex(Fixture.phoneAuthAnswer)])

        out = session.receive(hex(Fixture.budsAuthConfirm))
        XCTAssertEqual(out.outgoing.first, hex(Fixture.phoneAuthConfirmReply))
        XCTAssertEqual(out.outgoing[1], hex(Fixture.deviceInfoRequest))
        XCTAssertEqual(out.outgoing[2], hex("fedcbac409000503ffffffffef"))
        XCTAssertEqual(out.events, [.authenticated])
        // One GET_CONFIG frame per initial configuration request.
        XCTAssertEqual(out.outgoing.count, 3 + ConfigCode.initialRequests.count)
    }

    func testHandshakeWithConcatenatedBudsFrames() {
        var session = makeSession()
        _ = session.begin()
        _ = session.receive(hex(Fixture.budsAuthResponse))
        let out = session.receive(hex(Fixture.budsAuthConfirmResponse) + hex(Fixture.budsAuthChallenge))
        XCTAssertEqual(out.outgoing, [hex(Fixture.phoneAuthAnswer)])
    }

    func testDeviceInfoResponseEmitsEvent() {
        var session = makeSession()
        let out = session.receive(hex(Fixture.deviceInfoResponse))
        guard case .deviceInfo(let info)? = out.events.first else { return XCTFail("expected device info") }
        XCTAssertEqual(info.name, "REDMI Buds 8")
        XCTAssertTrue(out.outgoing.isEmpty)
    }

    func testStatusNotificationIsAcknowledgedWithSameSequence() {
        var session = makeSession()
        let out = session.receive(hex(Fixture.statusNotify1))
        XCTAssertEqual(out.outgoing, [hex("fedcba040e000200" + "60" + "ef")])
        guard case .status(let updates)? = out.events.first else { return XCTFail("expected status") }
        XCTAssertEqual(updates.count, 1)
    }

    func testConfigNotificationIsAcknowledged() {
        var session = makeSession()
        let out = session.receive(hex(Fixture.configNotify))
        XCTAssertEqual(out.outgoing, [hex("fedcba04f4000200" + "71" + "ef")])
        XCTAssertEqual(out.events, [.config([.noiseModeChanged(mode: .off, strength: 0)])])
    }

    func testResponsesToCommandsAreNotAcknowledgedAgain() {
        var session = makeSession()
        let out = session.receive(hex(Fixture.setConfigResponse))
        XCTAssertTrue(out.outgoing.isEmpty)
        XCTAssertEqual(out.events, [.commandAcknowledged(.setConfig)])
    }

    func testGetConfigResponseEmitsConfigEvent() {
        var session = makeSession()
        let out = session.receive(hex(Fixture.getConfigResponse))
        guard case .config(let updates)? = out.events.first else { return XCTFail("expected config") }
        XCTAssertEqual(updates.count, 2)
    }

    func testUnknownFrameIsSurfaced() {
        var session = makeSession()
        let frame = Message(type: .earbudsNotify, opcode: .unknown(0x77), sequence: 9, payload: [1]).encode()
        let out = session.receive(frame)
        XCTAssertEqual(out.events.count, 1)
        guard case .unhandled(let message)? = out.events.first else { return XCTFail("expected unhandled") }
        XCTAssertEqual(message.opcode, .unknown(0x77))
    }

    func testCommandsContinueSequenceAfterHandshake() {
        var session = makeSession()
        _ = session.begin()                       // seq 0
        _ = session.receive(hex(Fixture.budsAuthResponse)) // seq 1
        let frames = session.send(.setNoiseMode(.transparency))
        XCTAssertEqual(frames, [hex("fedcbac408000402" + "020402" + "ef")])
    }
}
