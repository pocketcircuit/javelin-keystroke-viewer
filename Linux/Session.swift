import Foundation
import CHIDAPI
import JavelinCore

// All calls, including close, run on the caller's event loop.
final class LinuxSession: ConsoleReportWriter {
    var onEvent: ((String) -> Void)?
    private var device: OpaquePointer?
    private var console = ConsoleSession()
    private var framer = Framer()
    private var keyboard = KeyboardState()
    private var deadline: TimeInterval?
    private var nextDiscovery: TimeInterval = 0
    private var name = ""
    private var status = "Waiting for a Javelin keyboard"
    private var dirty = true
    private var selection = BoardLayout.matchConnected
    private var previousPath: String?
    private var unsupported: [String: String] = [:]

    init() { _ = hid_init() }
    deinit {
        close()
        hid_exit()
    }

    func select(layout: String) {
        selection = layout
        dirty = true
    }

    private func close() {
        if let device {
            if let text = console.unsubscribe { _ = writeCommand(text, channel: console.channel) }
            hid_close(device)
        }
        device = nil
        deadline = nil
        keyboard.held = 0
        dirty = true
    }

    private func failed(_ message: String) {
        status = message
        close()
        nextDiscovery = ProcessInfo.processInfo.systemUptime + 2
    }

    func writeReport(_ payload: [UInt8]) -> Bool {
        guard let device else { return false }
        // HIDAPI requires the report ID before the 64 payload bytes.
        let bytes = [UInt8(0)] + payload
        return hid_write(device, bytes, bytes.count) == bytes.count
    }

    private func command(_ text: String) {
        if writeCommand(text, channel: console.channel) { deadline = ProcessInfo.processInfo.systemUptime + 3 }
        else { failed("Console write failed · " + name) }
    }

    private func discover() {
        let list = hid_enumerate(0x9000, 0)
        defer { hid_free_enumeration(list) }
        var item = list
        var candidates: [(path: String, product: String)] = []
        while let entry = item?.pointee {
            item = entry.next
            guard entry.usage_page == 0x4c4a, entry.usage == 1, let path = entry.path else { continue }
            var product = "Javelin keyboard"
            if let wide = entry.product_string {
                product = String(decoding: (0..<wcslen(wide)).map { UInt32(truncatingIfNeeded: wide[$0]) }, as: UTF32.self)
            }
            candidates.append((String(cString: path), product))
        }
        // Rotate after a failure so an unresponsive board cannot starve its peers.
        if let index = candidates.firstIndex(where: { $0.path == previousPath }) {
            candidates = Array(candidates.dropFirst(index + 1)) + candidates.prefix(index + 1)
        }
        let attached = Set(candidates.map(\.path))
        unsupported = unsupported.filter { attached.contains($0.key) }
        for entry in candidates where unsupported[entry.path] == nil {
            guard let opened = hid_open_path(entry.path) else { continue }
            device = opened
            previousPath = entry.path
            name = entry.product
            status = "Connecting · " + name
            console = ConsoleSession()
            keyboard = KeyboardState()
            framer = Framer()
            dirty = true
            command(console.hello)
            return
        }
        let message: String
        if candidates.isEmpty { message = "Waiting for a Javelin keyboard" }
        else if let path = candidates.first?.path, unsupported.count == candidates.count {
            message = unsupported[path] ?? "Unsupported keyboard configuration"
        } else { message = "Cannot open console · check device permissions" }
        if status != message { status = message; dirty = true }
    }

    func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        guard let device else {
            if now >= nextDiscovery {
                nextDiscovery = now + 1
                discover()
            }
            return
        }
        if let deadline, now >= deadline { failed("Console timed out · " + name); return }
        var bytes = [UInt8](repeating: 0, count: 64)
        for _ in 0..<32 {
            let count = hid_read_timeout(device, &bytes, bytes.count, 0)
            if count == 0 { return }
            if count < 0 { failed("Disconnected · " + name); return }
            for frame in framer.feed(Array(bytes.prefix(Int(count)))) {
                switch console.receive(frame, keyboard: &keyboard) {
                case .write(let text): command(text)
                case .connected:
                    status = "Connected · " + name
                    deadline = nil
                    dirty = true
                case .failed(let reason, let retryable):
                    if !retryable, let previousPath { unsupported[previousPath] = reason }
                    failed(reason)
                case .updated:
                    dirty = true
                    onEvent?(frame)
                case .ignore: break
                }
                if self.device == nil { return }
            }
        }
    }

    func snapshot() -> String? {
        guard dirty else { return nil }
        dirty = false
        let layout = BoardLayout.displayed(selection: selection, board: keyboard.board)
        let value: [String: Any] = [
            "status": status, "layout": layout.resource,
            "pressed": layout.masks(for: keyboard.board).map { keyboard.held & $0 != 0 },
            "tape": keyboard.tape.map(\.outline)
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
