import Foundation

struct KeyboardDevice: Equatable, Identifiable {
    let id: UInt64  // I/O Registry entry for this attachment
    let name: String
    let vendor: Int
    let product: Int
    let serial: String?
    let location: Int?

    func sameSerial(as other: Self) -> Bool {
        serial != nil && serial == other.serial && vendor == other.vendor && product == other.product
    }
}

struct DevicePreference: Codable, Equatable {
    let name: String
    let vendor: Int
    let product: Int
    let serial: String?
    let location: Int?
    var requiresPort: Bool

    init(_ device: KeyboardDevice, among devices: [KeyboardDevice]) {
        name = device.name
        vendor = device.vendor
        product = device.product
        serial = device.serial
        location = device.location
        requiresPort = serial == nil || devices.contains { $0.id != device.id && device.sameSerial(as: $0) }
    }

    func matches(_ device: KeyboardDevice) -> Bool {
        guard vendor == device.vendor, product == device.product, serial == device.serial else { return false }
        return !requiresPort || (location != nil && location == device.location)
    }
}

struct DevicePicker {
    var devices: [KeyboardDevice] = []
    var preference: DevicePreference?
    var selectedAttachment: UInt64?

    var ordered: [KeyboardDevice] {
        devices.sorted { ($0.name, $0.location ?? 0, $0.id) < ($1.name, $1.location ?? 0, $1.id) }
    }

    var selected: KeyboardDevice? {
        guard let preference else { return nil }
        if let current = devices.first(where: { $0.id == selectedAttachment }) { return current }
        let matches = devices.filter(preference.matches)
        if matches.count == 1 { return matches[0] }
        return matches.first { $0.location != nil && $0.location == preference.location }
    }

    func candidate(keeping active: UInt64?, excluding failed: Set<UInt64>) -> KeyboardDevice? {
        if preference != nil { return selected.flatMap { failed.contains($0.id) ? nil : $0 } }
        return devices.first { $0.id == active && !failed.contains($0.id) }
            ?? ordered.first { !failed.contains($0.id) }
    }

    func title(for device: KeyboardDevice) -> String {
        let peers = devices.filter { $0.name == device.name && $0.id != device.id }
        guard !peers.isEmpty else { return device.name }
        if let serial = device.serial, !peers.contains(where: { $0.serial == serial }) {
            return "\(device.name) (\(serial))"
        }
        let port = device.location.map { String(format: "USB %08X", $0) } ?? "ID \(device.id)"
        return "\(device.name) (\(port))"
    }
}
