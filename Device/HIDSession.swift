import AppKit
import IOKit.hid

// All IOKit callbacks, timers, and UI updates share the main run loop.
final class HIDSession: ObservableObject, ConsoleReportWriter {
    enum Connection {
        case idle, connecting, connected, failed(String)
    }

    private(set) var picker = DevicePicker()
    private(set) var active: KeyboardDevice?
    private var connection = Connection.idle
    private var errorDevice: KeyboardDevice?
    private var handles: [UInt64: IOHIDDevice] = [:]
    private struct Failure {
        let reason: String
        let retryable: Bool
    }
    private var failures: [UInt64: Failure] = [:]
    private let preferenceKey = "viewerInputDevice"
    var menuDidChange: (() -> Void)?

    init() {
        if let data = UserDefaults.standard.data(forKey: preferenceKey) {
            picker.preference = try? JSONDecoder().decode(DevicePreference.self, from: data)
        }
    }

    var status: String {
        switch connection {
        case .idle:
            return picker.preference.map { "Disconnected · " + $0.name } ?? "Waiting for a Javelin keyboard"
        case .connecting: return "Connecting · " + (active.map(picker.title) ?? "")
        case .connected: return "Connected · " + (active.map(picker.title) ?? "")
        case .failed(let message):
            return errorDevice.map { message + " · " + picker.title(for: $0) } ?? message
        }
    }
    @Published var keyboard = KeyboardState()
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var console = ConsoleSession()
    private var framer = Framer()
    private var timeout: Timer?
    private var retry: Timer?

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
            Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue().attach(dev)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            let session = Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue()
            session.remove(dev)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { ctx, result, sender, _, _, buffer, length in
            guard result == kIOReturnSuccess, let ctx, let sender else { return }
            let session = Unmanaged<HIDSession>.fromOpaque(ctx).takeUnretainedValue()
            guard let dev = session.device, sender == Unmanaged.passUnretained(dev).toOpaque() else { return }
            let frames = session.framer.feed(Array(UnsafeBufferPointer(start: buffer, count: length)))
            let token = session.console.token
            for frame in frames where session.console.token == token { session.receive(frame) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess {
            connection = .failed("HID access failed (\(result))")
            menuDidChange?()
        }
    }

    private func attach(_ dev: IOHIDDevice) {
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(dev), &id) == KERN_SUCCESS,
              handles[id] == nil else { return }
        func number(_ key: String) -> Int? { (IOHIDDeviceGetProperty(dev, key as CFString) as? NSNumber)?.intValue }
        func string(_ key: String) -> String? {
            let value = (IOHIDDeviceGetProperty(dev, key as CFString) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        let entry = KeyboardDevice(id: id, name: string(kIOHIDProductKey) ?? "Javelin keyboard",
                                   vendor: number(kIOHIDVendorIDKey) ?? 0, product: number(kIOHIDProductIDKey) ?? 0,
                                   serial: string(kIOHIDSerialNumberKey), location: number(kIOHIDLocationIDKey))
        handles[id] = dev
        picker.devices.append(entry)
        if let pref = picker.preference, !pref.requiresPort,
           picker.devices.filter(pref.matches).count > 1 {
            picker.preference?.requiresPort = true
            savePreference()
        }
        reconcile()
    }

    private func remove(_ dev: IOHIDDevice) {
        guard let id = handles.first(where: { $0.value == dev })?.key else { return }
        handles.removeValue(forKey: id)
        picker.devices.removeAll { $0.id == id }
        failures.removeValue(forKey: id)
        if picker.selectedAttachment == id { picker.selectedAttachment = nil }
        if active?.id == id { endSession(unsubscribe: false) }
        reconcile()
    }

    func select(_ id: UInt64?) {
        if let id {
            guard let entry = picker.devices.first(where: { $0.id == id }) else { return }
            picker.preference = DevicePreference(entry, among: picker.devices)
            failures.removeValue(forKey: id)
        } else {
            picker.preference = nil
        }
        picker.selectedAttachment = id
        savePreference()
        reconcile()
    }

    private func savePreference() {
        if let preference = picker.preference {
            UserDefaults.standard.set(try? JSONEncoder().encode(preference), forKey: preferenceKey)
        } else {
            UserDefaults.standard.removeObject(forKey: preferenceKey)
        }
    }

    private func reconcile() {
        defer { menuDidChange?() }
        retry?.invalidate()
        if let entry = picker.candidate(keeping: active?.id, excluding: Set(failures.keys)),
           let handle = handles[entry.id] {
            guard active?.id != entry.id else { return }
            endSession(unsubscribe: true)
            active = entry
            device = handle
            keyboard = KeyboardState()
            connection = .connecting
            beginHandshake()
            return
        }
        endSession(unsubscribe: true)
        let candidates = picker.preference == nil ? picker.ordered : [picker.selected].compactMap { $0 }
        errorDevice = candidates.first { failures[$0.id] != nil }
        if let entry = errorDevice, let failure = failures[entry.id] {
            connection = .failed(failure.reason)
        }
        guard candidates.contains(where: { failures[$0.id]?.retryable == true }) else { return }
        let timer = Timer(timeInterval: 5, repeats: false) { [weak self] timer in
            guard let self, self.retry === timer else { return }
            self.failures = self.failures.filter { !$0.value.retryable }
            self.reconcile()
        }
        retry = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func beginHandshake() {
        command(console.hello)
    }

    func writeReport(_ bytes: [UInt8]) -> Bool {
        guard let device else { return false }
        return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, bytes, bytes.count) == kIOReturnSuccess
    }

    private func command(_ text: String) {
        guard writeCommand(text, channel: console.channel) else { fail("HID write failed"); return }
        timeout?.invalidate()
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self] timer in
            guard let self, self.timeout === timer else { return }
            self.fail("Console timed out")
        }
        timeout = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func receive(_ frame: String) {
        guard device != nil else { return }
        switch console.receive(frame, keyboard: &keyboard) {
        case .ignore, .updated: break
        case .write(let text): command(text)
        case .connected:
            timeout?.invalidate()
            connection = .connected
            menuDidChange?()
        case .failed(let reason, let retryable): fail(reason, retryable: retryable)
        }
    }

    private func fail(_ message: String, retryable: Bool = true) {
        guard let active else { return }
        failures[active.id] = Failure(reason: message, retryable: retryable)
        reconcile()
    }

    private func endSession(unsubscribe: Bool) {
        timeout?.invalidate()
        timeout = nil
        if unsubscribe, let text = console.unsubscribe { _ = writeCommand(text, channel: console.channel) }
        device = nil
        active = nil
        errorDevice = nil
        connection = .idle
        console = ConsoleSession()
        framer = Framer()
        keyboard.held = 0
    }

    func stop() {
        retry?.invalidate()
        retry = nil
        endSession(unsubscribe: true)
        handles.removeAll()
        failures.removeAll()
        picker.devices.removeAll()
        picker.selectedAttachment = nil
        menuDidChange?()
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, 0)
        }
        manager = nil
    }
}
