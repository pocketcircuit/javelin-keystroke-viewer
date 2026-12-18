import SwiftUI

private final class SVGGeometry: NSObject, XMLParserDelegate {
    var size = CGSize.zero
    var keys: [CGRect] = []
    private var depth = 0

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        func number(_ key: String) -> CGFloat { CGFloat(Double(attributes[key] ?? "") ?? 0) }
        if depth == 0 && element == "svg" {
            size = CGSize(width: number("width"), height: number("height"))
        } else if depth == 1 && element == "rect" {
            keys.append(CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height")))
        }
        depth += 1
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        depth -= 1
    }
}

struct LayoutArtwork {
    let image: Image
    let size: CGSize
    let keys: [CGRect]

    var keyBackground: Color {
        #if os(macOS)
        return Color(nsColor: .controlBackgroundColor)
        #else
        return Color(uiColor: .secondarySystemBackground)
        #endif
    }

    static let layouts: [BoardLayout: Self] = Dictionary(uniqueKeysWithValues: BoardLayout.allCases.map { layout in
        guard let url = Bundle.main.url(forResource: layout.resource, withExtension: "svg"),
              let parser = XMLParser(contentsOf: url) else { preconditionFailure("Missing artwork: \(layout.resource)") }
        let geometry = SVGGeometry()
        parser.delegate = geometry
        precondition(parser.parse() && geometry.keys.count == layout.keyCount)
        #if os(macOS)
        let image = Image(nsImage: NSImage(contentsOf: url)!)
        #else
        let image = Image(layout.resource)
        #endif
        return (layout, Self(image: image, size: geometry.size, keys: geometry.keys.sorted {
            ($0.minY, $0.minX) < ($1.minY, $1.minX)
        }))
    })
}
