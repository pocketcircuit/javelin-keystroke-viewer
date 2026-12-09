import Foundation

enum Console {
    static func reports(_ command: String, channel: String? = nil) -> [[UInt8]] {
        let prefix = Array((channel.map { $0 + " " } ?? "").utf8)
        let bytes = Array((command + "\n").utf8)
        let capacity = 64 - prefix.count
        return stride(from: 0, to: bytes.count, by: capacity).map { offset in
            let chunk = bytes[offset..<min(bytes.count, offset + capacity)]
            return prefix + chunk + Array(repeating: 0, count: capacity - chunk.count)
        }
    }
}

struct Framer {
    private var buffer = Data()
    mutating func feed(_ bytes: [UInt8]) -> [String] {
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

struct TapeEntry: Identifiable {
    let id: Int
    let outline: String
}

struct KeyboardState {
    static let tapeCapacity = 5
    var board: BoardLayout = .uni
    var held: UInt64 = 0
    private(set) var tape: [TapeEntry] = []

    mutating func apply(_ frame: String) {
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
