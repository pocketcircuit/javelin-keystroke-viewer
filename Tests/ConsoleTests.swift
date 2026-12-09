import XCTest

final class ConsoleTests: XCTestCase {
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

}
