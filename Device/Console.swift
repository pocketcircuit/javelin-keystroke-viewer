import Foundation

public enum Console {
    public static func reports(_ command: String, channel: String? = nil) -> [[UInt8]] {
        let prefix = Array((channel.map { $0 + " " } ?? "").utf8)
        let bytes = Array((command + "\n").utf8)
        let capacity = 64 - prefix.count
        return stride(from: 0, to: bytes.count, by: capacity).map { offset in
            let chunk = bytes[offset..<min(bytes.count, offset + capacity)]
            return prefix + chunk + Array(repeating: 0, count: capacity - chunk.count)
        }
    }
}

// HID drivers supply a report writer for their platform. The shared console
// splits commands at the same boundaries and stops on the first failed report.
public protocol ConsoleReportWriter {
    func writeReport(_ bytes: [UInt8]) -> Bool
}

public extension ConsoleReportWriter {
    func writeCommand(_ text: String, channel: String?) -> Bool {
        Console.reports(text, channel: channel).allSatisfy(writeReport)
    }
}

public struct Framer {
    public init() {}
    private var buffer = Data()
    public mutating func feed(_ bytes: [UInt8]) -> [String] {
        var frames: [String] = []
        for byte in bytes where byte != 0 && byte != 13 {
            buffer.append(byte)
            if buffer.suffix(2).elementsEqual([10, 10]) {
                if let frame = String(data: buffer.dropLast(2), encoding: .utf8) {
                    frames.append(frame)
                }
                buffer.removeAll(keepingCapacity: true)
            } else if buffer.count > 262144 {
                buffer.removeAll()
            }
        }
        return frames
    }
}

public struct TapeEntry: Identifiable {
    public let id: Int
    public let outline: String
}

public struct KeyboardState {
    public init(board: BoardLayout = .uni) { self.board = board }
    public static let tapeCapacity = 5
    public var board: BoardLayout = .uni
    public var held: UInt64 = 0
    public private(set) var tape: [TapeEntry] = []

    public mutating func apply(_ frame: String) {
        let lines = frame.components(separatedBy: "\n")
        switch lines.first {
        case "EV e: b":
            guard let field = lines.first(where: { $0.hasPrefix("d: ") }),
                  let data = Data(base64Encoded: String(field.dropFirst(3))),
                  ((board.keyCount + 1 + 7) / 8...16).contains(data.count), data.dropFirst(8).allSatisfy({ $0 == 0 })
            else { return }
            let mask = data.prefix(8).enumerated().reduce(UInt64(0)) {
                $0 | UInt64($1.element) << ($1.offset * 8)
            }
            guard mask >> (board.keyCount + 1) == 0 else { return }
            held = mask & ((1 << board.keyCount) - 1)
        case "EV e: p":
            guard let field = lines.first(where: { $0.hasPrefix("o: ") }) else { return }
            var outline = String(field.dropFirst(3))
            if outline.hasPrefix("\"") {
                guard let decoded = try? JSONDecoder().decode(String.self, from: Data(outline.utf8)) else { return }
                outline = decoded
            }
            guard !outline.isEmpty else { return }
            let entry = TapeEntry(id: (tape.last?.id ?? 0) + 1, outline: outline)
            if tape.count == Self.tapeCapacity { tape.removeFirst() }
            tape.append(entry)
        default: break
        }
    }
}

// A connection has its own console channel and handshake token. Drivers own
// report I/O and deadlines, while all platforms use the same reply ordering.
public struct ConsoleSession {
    public init() {}
    public enum Action {
        case ignore, updated, connected
        case write(String)
        case failed(String, retryable: Bool)
    }
    private enum Stage { case hello, info, subscribe, reporting, ready }
    private var stage = Stage.hello
    public private(set) var channel: String?
    public private(set) var subscribed = false
    public let token = UUID().uuidString
    public var hello: String { "hello " + token }
    public var unsubscribe: String? { subscribed ? "disable_events button_state,paper_tape" : nil }

    public mutating func receive(_ frame: String, keyboard: inout KeyboardState) -> Action {
        if frame.hasPrefix("EV ") {
            guard subscribed || stage == .subscribe else { return .ignore }
            keyboard.apply(frame)
            return .updated
        }
        if stage == .hello {
            let prefix = String(frame.prefix(3))
            guard prefix.range(of: "^c[0-9]{2}$", options: .regularExpression) != nil,
                  frame == prefix + " ID Hello " + token else { return .ignore }
            channel = prefix
            stage = .info
            return .write("info")
        }
        guard let channel, frame.hasPrefix(channel + " ") else { return .ignore }
        let reply = String(frame.dropFirst(4))
        if reply.hasPrefix("ERR ") { return .failed(reply, retryable: true) }
        switch stage {
        case .info:
            let lines = reply.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            let prefix = "Configuration: "
            guard let configuration = lines.first(where: { $0.hasPrefix(prefix) }),
                  let board = BoardLayout(configuration: String(configuration.dropFirst(prefix.count))) else {
                return .failed("Unsupported keyboard configuration", retryable: false)
            }
            keyboard.board = board
            stage = .subscribe
            return .write("enable_events button_state,paper_tape")
        case .subscribe:
            subscribed = true
            stage = .reporting
            return .write("run_script SlNTNAwACAABkFaSAQAAAA==")
        case .reporting:
            stage = .ready
            return .connected
        default: return .ignore
        }
    }
}
