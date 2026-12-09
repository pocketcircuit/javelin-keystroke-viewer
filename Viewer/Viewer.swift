import SwiftUI

struct Viewer: View {
    @ObservedObject var session: HIDSession
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(BoardLayout.preference) private var selection = BoardLayout.matchConnected

    var body: some View {
        GeometryReader { geometry in
            let layout = BoardLayout.displayed(selection: selection, board: session.keyboard.board)
            let artwork = LayoutArtwork.layouts[layout]!
            let size = artwork.image.size
            let masks = layout.masks(for: session.keyboard.board)
            let tapeHeight: CGFloat = 44
            let keyboardInset: CGFloat = 12
            let scale = min((geometry.size.width - 2 * keyboardInset) / size.width,
                            (geometry.size.height - tapeHeight - 2 * keyboardInset) / size.height)
            let keyRadius = 27.0947 * scale
            VStack(spacing: 0) {
                paperTape(radius: keyRadius, strokeWidth: 6.02104 * scale)
                    .frame(height: tapeHeight)
                ZStack(alignment: .topLeading) {
                    ForEach(artwork.keys.indices, id: \.self) { index in
                        let rect = artwork.keys[index]
                        let pressed = session.keyboard.held & masks[index] != 0
                        let shape = RoundedRectangle(cornerRadius: keyRadius)
                        shape.fill(pressed ? Color.accentColor.opacity(0.70) : Color(nsColor: .controlBackgroundColor))
                            .overlay(shape.strokeBorder(pressed ? Color.accentColor : .clear, lineWidth: 4))
                            .frame(width: rect.width * scale, height: rect.height * scale)
                            .offset(x: rect.minX * scale, y: rect.minY * scale)
                            .accessibilityElement()
                            .accessibilityLabel("Key \(index + 1), \(layout.label(at: index))")
                            .accessibilityValue(pressed ? "Pressed" : "Released")
                    }
                    Image(nsImage: artwork.image).renderingMode(.template).resizable()
                            .foregroundStyle(.primary)
                            .frame(width: size.width * scale, height: size.height * scale)
                            .accessibilityHidden(true)
                }
                .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(keyboardInset)
            }
        }
    }

    private func paperTape(radius: CGFloat, strokeWidth: CGFloat) -> some View {
        let strokes = session.keyboard.tape
        let spacing: CGFloat = 6
        let slots = CGFloat(KeyboardState.tapeCapacity)
        return GeometryReader { geometry in
            let width = (geometry.size.width - spacing * (slots - 1)) / slots
            let step = width + spacing
            ZStack(alignment: .leading) {
                ForEach(Array(strokes.enumerated()), id: \.element.id) { index, stroke in
                    Text(verbatim: stroke.outline)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                        .frame(width: width, height: geometry.size.height)
                        .overlay(RoundedRectangle(cornerRadius: radius)
                            .strokeBorder(.white, lineWidth: strokeWidth))
                        .help(stroke.outline)
                        .offset(x: CGFloat(index) * step)
                        .transition(.asymmetric(insertion: .offset(x: step), removal: .offset(x: -step)))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
            .clipped()
            // The oldest ID changes only when the full tape advances or the session resets.
            .animation(reduceMotion || strokes.count < KeyboardState.tapeCapacity ? nil : .easeInOut(duration: 0.18),
                       value: strokes.first?.id)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(white: colorScheme == .dark ? 0.24 : 0.82))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Paper tape")
    }

}
