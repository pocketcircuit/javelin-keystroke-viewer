import AppKit
import IOKit.hid

// All IOKit callbacks, timers, and UI updates share the main run loop.
final class HIDSession: ObservableObject {
    @Published var status = "Waiting for keyboard"
    @Published var keyboard = KeyboardState()
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var channel: String?
    private var token = ""
    private enum Stage { case hello, info, subscribe, reporting, ready }
    private var stage = Stage.hello
    private var framer = Framer()
    private var timeout: Timer?
    private var retry: Timer?
    private var subscribed = false

    func start() {
        guard manager == nil else { return }
        let manager = IOHIDManagerCreate(nil, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        let match = [kIOHIDVendorIDKey: 0x9000,
                     kIOHIDPrimaryUsagePageKey: 0x4c4a, kIOHIDPrimaryUsageKey: 1]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue().connect(dev)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            let session = Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue()
            if session.device == dev { session.disconnect("Waiting for keyboard") }
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { ctx, result, sender, _, _, buffer, length in
            guard result == kIOReturnSuccess, let ctx, let sender else { return }
            let session = Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue()
            guard let dev = session.device, sender == Unmanaged.passUnretained(dev).toOpaque() else { return }
            let frames = session.framer.feed(Array(UnsafeBufferPointer(start: buffer, count: length)))
            for frame in frames { session.receive(frame) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess { status = "HID access failed (\(result))" }
    }

    private func connect(_ dev: IOHIDDevice) {
        guard device == nil else { return }
        device = dev
        keyboard = KeyboardState()
        status = "Connecting…"
        token = UUID().uuidString
        stage = .hello
        command("hello " + token)
    }

    private func send(_ text: String) -> Bool {
        guard let device else { return false }
        for report in Console.reports(text, channel: channel) {
            if IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, report, report.count) != kIOReturnSuccess {
                return false
            }
        }
        return true
    }

    private func command(_ text: String) {
        guard send(text) else { fail("HID write failed"); return }
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            self?.fail("Console timed out")
        }
    }

    private func receive(_ frame: String) {
        guard device != nil else { return }
        if frame.hasPrefix("EV ") {
            if subscribed || stage == .subscribe { keyboard.apply(frame) }
            return
        }
        if stage == .hello {
            let prefix = String(frame.prefix(3))
            guard prefix.range(of: "^c[0-9]{2}$", options: .regularExpression) != nil,
                  frame == prefix + " ID Hello " + token else { return }
            channel = prefix
            stage = .info
            command("info")
            return
        }
        guard let channel, frame.hasPrefix(channel + " ") else { return }
        let reply = String(frame.dropFirst(4))
        if reply.hasPrefix("ERR ") { fail(reply); return }
        switch stage {
        case .info:
            let lines = reply.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            let prefix = "Configuration: "
            guard let configuration = lines.first(where: { $0.hasPrefix(prefix) }),
                  let board = BoardLayout(configuration: String(configuration.dropFirst(prefix.count))) else {
                disconnect("Unsupported keyboard configuration")
                return
            }
            keyboard.board = board
            stage = .subscribe
            command("enable_events button_state,paper_tape")
        case .subscribe:
            subscribed = true
            stage = .reporting
            command("run_script SlNTNAwACAABkFaSAQAAAA==")
        case .reporting:
            timeout?.invalidate()
            stage = .ready
            status = "Connected"
        default: break
        }
    }

    private func fail(_ message: String) {
        guard let dev = device else { return }
        disconnect(message)
        retry = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            guard let self, let manager = self.manager,
                  let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
                  devices.contains(dev) else { return }
            self.connect(dev)
        }
    }

    private func disconnect(_ message: String) {
        timeout?.invalidate()
        retry?.invalidate()
        device = nil
        subscribed = false
        channel = nil
        framer = Framer()
        keyboard.held = 0
        status = message
    }

    func stop() {
        if subscribed { _ = send("disable_events button_state,paper_tape") }
        disconnect("Waiting for keyboard")
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, 0)
        }
        manager = nil
    }
}
