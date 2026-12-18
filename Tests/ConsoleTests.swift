import XCTest
#if SWIFT_PACKAGE
@testable import JavelinCore
#endif

final class ConsoleTests: XCTestCase {
    func testConsoleHandshakeAndReplay() {
        var session = ConsoleSession()
        var keyboard = KeyboardState()
        var framer = Framer()
        let replies = ["c01 ID Hello stale", "c01 ID Hello " + session.token,
                       "c01 Configuration: polyglot", "EV e: b\nd: AAAAAAAC",
                       "c01 OK", "c01 OK", "EV e: p\no: ST", "EV e: b\nd: AAAAAAAA"]
        var commands: [String] = []
        var held: [UInt64] = []
        var connected = false
        let bytes = Array((replies.joined(separator: "\n\n") + "\n\n").utf8)
        for offset in stride(from: 0, to: bytes.count, by: 13) {
            for frame in framer.feed(Array(bytes[offset..<min(offset + 13, bytes.count)])) {
                switch session.receive(frame, keyboard: &keyboard) {
                case .write(let command): commands.append(command)
                case .updated: held.append(keyboard.held)
                case .connected: connected = true
                case .failed(let reason, _): XCTFail(reason)
                case .ignore: break
                }
            }
        }
        XCTAssertEqual(commands, ["info", "enable_events button_state,paper_tape", "run_script SlNTNAwACAABkFaSAQAAAA=="])
        XCTAssertTrue(connected)
        XCTAssertEqual(keyboard.board, .polyglot)
        XCTAssertEqual(held, [1 << 41, 1 << 41, 0])
        XCTAssertEqual(keyboard.tape.map(\.outline), ["ST"])
        XCTAssertEqual(session.unsubscribe, "disable_events button_state,paper_tape")
    }

    func testReportBoundaries() {
        let command = String(repeating: "x", count: 120)
        let reports = Console.reports(command, channel: "c07")
        XCTAssertEqual(reports.map(\.count), [64, 64, 64])
        XCTAssertTrue(reports.allSatisfy { $0.starts(with: "c07 ".utf8) })
        XCTAssertEqual(reports.flatMap { $0.dropFirst(4).filter { $0 != 0 } }, Array((command + "\n").utf8))
    }

    func testInterleavedFrames() {
        var framer = Framer()
        XCTAssertEqual(framer.feed(Array("EV e: b\r\nd: AQ".utf8) + [0,0]), [])
        XCTAssertEqual(framer.feed(Array("AAAA==\n\nc01 OK\n\nEV e: p\no: PWA\n\n".utf8)),
                       ["EV e: b\nd: AQAAAA==", "c01 OK", "EV e: p\no: PWA"])
    }

    func testMaskAndRelease() {
        var state = KeyboardState()
        for (encoded, mask) in [("AwAAAA==", 3), ("AgAAAA==", 2), ("bad", 2), ("AAAAEA==", 0)] {
            state.apply("EV e: b\nd: " + encoded)
            XCTAssertEqual(state.held, UInt64(mask))
        }
    }

    func testFiveStrokeHistory() {
        var state = KeyboardState()
        for outline in ["OLD", "PWA", "PWA", "\"*\"", "\"#\"", "HRO"] {
            state.apply("EV e: p\no: " + outline)
        }
        XCTAssertEqual(state.tape.map(\.outline), ["PWA", "PWA", "*", "#", "HRO"])
    }
    func testRepeatedStrokeAdvancesFullTapeByOne() {
        var state = KeyboardState()
        let frame = "EV e: p\no: PWA"
        for _ in 0..<KeyboardState.tapeCapacity { state.apply(frame) }
        let before = state.tape.map(\.id)
        state.apply(frame)
        let after = state.tape.map(\.id)
        XCTAssertEqual(Set(after).count, KeyboardState.tapeCapacity)
        XCTAssertEqual(Array(after.dropLast()), Array(before.dropFirst()))
        XCTAssertFalse(before.contains(after.last!))
    }

    func testLayoutFromFirmwareIdentifier() {
        for identifier in ["uni_v2", "uni_v2_kb2040", "uni_custom"] {
            XCTAssertEqual(BoardLayout(configuration: identifier), .uni)
        }
        XCTAssertNil(BoardLayout(configuration: "other_uni_custom"))
        XCTAssertEqual(BoardLayout(configuration: "polyglot"), .polyglot)
        XCTAssertEqual(BoardLayout(configuration: "asterisk_pre_kickstarter"), .asterisk)
    }

    func testAutomaticAndSavedLayoutSelections() {
        for board in [BoardLayout.uni, .polyglot, .asterisk] {
            XCTAssertEqual(BoardLayout.displayed(selection: BoardLayout.matchConnected, board: board), board)
            for manual in BoardLayout.allCases {
                XCTAssertEqual(BoardLayout.displayed(selection: manual.rawValue, board: board), manual)
            }
        }
    }

    func testLayoutMapping() {
        for board in [BoardLayout.uni, .polyglot, .asterisk] {
            XCTAssertEqual(board.masks(for: board), (0..<board.keyCount).map { UInt64(1) << $0 })
        }
        XCTAssertEqual(BoardLayout.steno.masks(for: .uni)[0], (1 << 22) | (1 << 27))
        XCTAssertEqual(BoardLayout.steno.masks(for: .uni)[1], (1 << 0) | (1 << 11))
        XCTAssertEqual(BoardLayout.asterisk.masks(for: .uni)[6], (1 << 4) | (1 << 15))
    }

    func testPolyglotHighButtonAndBoot() {
        var state = KeyboardState(board: .polyglot)
        let data = Data([0, 0, 0, 0, 0, 6])
        state.apply("EV e: b\nd: " + data.base64EncodedString())
        XCTAssertEqual(state.held, 1 << 41)
    }

    private func keyboard(_ id: UInt64, serial: String?, port: Int) -> KeyboardDevice {
        KeyboardDevice(id: id, name: "The Uni", vendor: 0x9000, product: 1, serial: serial, location: port)
    }

    func testAutomaticSelectionAndFailover() {
        let a = keyboard(1, serial: "A", port: 1)
        let b = keyboard(2, serial: "B", port: 2)
        var picker = DevicePicker()
        XCTAssertNil(picker.candidate(keeping: nil, excluding: []))
        picker.devices = [b]
        XCTAssertEqual(picker.candidate(keeping: nil, excluding: []), b)
        picker.devices.append(a)
        XCTAssertEqual(picker.candidate(keeping: b.id, excluding: []), b)
        XCTAssertEqual(picker.candidate(keeping: b.id, excluding: [b.id]), a)
        XCTAssertNotEqual(picker.title(for: a), picker.title(for: b))
    }

    func testExplicitChoiceWaitsAndRestoresAcrossAttachments() throws {
        let selected = keyboard(1, serial: "A", port: 1)
        let other = keyboard(2, serial: "B", port: 2)
        let data = try JSONEncoder().encode(DevicePreference(selected, among: [selected, other]))
        var picker = DevicePicker(devices: [other], preference: try JSONDecoder().decode(DevicePreference.self, from: data))
        XCTAssertNil(picker.candidate(keeping: other.id, excluding: []))
        let restored = keyboard(3, serial: "A", port: 4)
        picker.devices.append(restored)
        XCTAssertEqual(picker.candidate(keeping: other.id, excluding: []), restored)
        XCTAssertNil(picker.candidate(keeping: nil, excluding: [restored.id]))
    }

    func testDuplicateAndMissingSerialNumbersUsePort() {
        for serial: String? in [nil, "shared"] {
            let a = keyboard(1, serial: serial, port: 1)
            let b = keyboard(2, serial: serial, port: 2)
            var picker = DevicePicker(devices: [a, b], preference: DevicePreference(b, among: [a, b]))
            XCTAssertNotEqual(picker.title(for: a), picker.title(for: b))
            XCTAssertEqual(picker.selected, b)
            picker.devices = [a]
            XCTAssertNil(picker.selected)
            picker.devices.append(keyboard(3, serial: serial, port: 2))
            XCTAssertEqual(picker.selected?.id, 3)
        }
    }

}
