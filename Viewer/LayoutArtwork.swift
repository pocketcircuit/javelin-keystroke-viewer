import AppKit

// The artwork and hit regions share the same SVG rectangles. Reading these
// once keeps highlights aligned even when the panel changes size.
struct LayoutArtwork {
    let image: NSImage
    let keys: [CGRect]

    static let layouts: [BoardLayout: Self] = Dictionary(uniqueKeysWithValues: BoardLayout.allCases.map { layout in
        guard let url = Bundle.main.url(forResource: layout.resource, withExtension: "svg"),
              let image = NSImage(contentsOf: url),
              let document = try? XMLDocument(contentsOf: url, options: []),
              let root = document.rootElement() else {
            preconditionFailure("Missing layout artwork: \(layout.resource)")
        }
        let keys = root.elements(forName: "rect").map { element -> CGRect in
            func number(_ name: String) -> CGFloat {
                CGFloat(Double(element.attribute(forName: name)!.stringValue!)!)
            }
            return CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        }.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
        precondition(keys.count == layout.keyCount)
        return (layout, Self(image: image, keys: keys))
    })
}
