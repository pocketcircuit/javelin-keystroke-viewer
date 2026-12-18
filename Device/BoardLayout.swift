import Foundation

public enum BoardLayout: String, CaseIterable {
    case steno = "Default Steno"
    case uni = "The Uni"
    case polyglot = "The Polyglot"
    case asterisk = "The Asterisk"

    public static let preference = "viewerLayout"

    public static let matchConnected = "Match Connected Board"

    public static func displayed(selection: String, board: BoardLayout) -> BoardLayout {
        BoardLayout(rawValue: selection) ?? board
    }

    public init?(configuration: String) {
        switch configuration {
        case _ where configuration.hasPrefix("uni_"): self = .uni
        case "polyglot": self = .polyglot
        case "asterisk", "asterisk_pre_kickstarter": self = .asterisk
        default: return nil
        }
    }

    public var resource: String {
        switch self {
        case .uni: return "uni-layout"
        case .steno: return "default-steno-viewer"
        case .polyglot: return "polyglot-viewer"
        case .asterisk: return "asterisk-viewer"
        }
    }

    // Firmware button order. Shared contacts let a tall S or star represent
    // either physical switch, while repeated legends retain their own identity.
    private var contacts: String {
        switch self {
        case .uni:
            return "S1 T- P- H- *1 *2 -F -P -L -T -D S2 K- W- R- *3 *4 -R -B -G -S -Z #1 A O E U #2"
        case .polyglot:
            return "Aux1 S1 T- P- H- *1 *2 -F -P -L -T -D Aux2 S2 K- W- R- *3 *4 -R -B -G -S -Z Qwerty Shift Ctrl Alt Win Space VolumeDown Left Down Up Right VolumeUp #1 A O E U #2"
        case .asterisk:
            return "#1 #2 S1 T- P- H- *1|*3 *2|*4 -F -P -L -T -D S2 K- W- R- -R -B -G -S -Z A O E U"
        case .steno:
            return "#1|#2 S1|S2 T- P- H- *1|*2|*3|*4 -F -P -L -T -D K- W- R- -R -B -G -S -Z A O E U"
        }
    }

    private static let contactGroups = Dictionary(uniqueKeysWithValues: allCases.map {
        ($0, $0.contacts.split(separator: " ").map { Set($0.split(separator: "|")) })
    })

    public var keyCount: Int { Self.contactGroups[self]!.count }

    // One mask for each displayed key, in the connected board's bit order.
    public func masks(for source: BoardLayout) -> [UInt64] {
        let inputs = Self.contactGroups[source]!
        return Self.contactGroups[self]!.map { key in
            inputs.enumerated().reduce(UInt64(0)) { mask, input in
                key.isDisjoint(with: input.element) ? mask : mask | (1 << input.offset)
            }
        }
    }

    public func label(at index: Int) -> String {
        let name = Self.contactGroups[self]![index].sorted()[0]
        if name.hasPrefix("*") { return "Star" }
        if name.hasPrefix("#") { return "Number bar" }
        if name == "S1" || name == "S2" { return "Left S" }
        return String(name)
    }
}
