import SwiftUI
import UniformTypeIdentifiers

@main
struct ReplayApp: App {
    var body: some Scene { WindowGroup { ReplayView() } }
}

private struct ReplayView: View {
    @State private var keyboard = KeyboardState()
    @State private var frames = ["EV e: b\nd: AwAAAA==", "EV e: b\nd: AAAAAA==", "EV e: p\no: ST"]
    @State private var next = 0
    @State private var importing = false
    @State private var source = "Sample recording"
    @State private var error: String?
    @State private var board = BoardLayout.uni

    var body: some View {
        VStack {
            Text(source).font(.headline)
            Picker("Recorded board", selection: $board) {
                ForEach([BoardLayout.uni, .polyglot, .asterisk], id: \.self) { Text($0.rawValue).tag($0) }
            }
            .onChange(of: board) { _ in restart() }
            Viewer(keyboard: keyboard)
            Text("Event \(next) of \(frames.count)")
            HStack {
                Button("Open recording") { importing = true }
                Button("Restart") { restart() }
                Button("Next event") {
                    keyboard.apply(frames[next])
                    next += 1
                }.disabled(next == frames.count)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .padding()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText]) { result in
            do {
                let url = try result.get()
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                var framer = Framer()
                let events = framer.feed(Array(try Data(contentsOf: url)) + [10, 10])
                    .filter { $0.hasPrefix("EV e: b\n") || $0.hasPrefix("EV e: p\n") }
                guard !events.isEmpty else { error = "No button or paper tape events found."; return }
                frames = events
                source = url.lastPathComponent
                error = nil
                restart()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func restart() {
        next = 0
        keyboard = KeyboardState(board: board)
    }
}
