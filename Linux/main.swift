import Foundation

private var running: sig_atomic_t = 1
signal(SIGINT) { _ in running = 0 }
signal(SIGTERM) { _ in running = 0 }
let arguments = CommandLine.arguments.dropFirst()
let eventsOnly = arguments.elementsEqual(["--events"])
guard arguments.isEmpty || eventsOnly else {
    FileHandle.standardError.write(Data("Usage: javelin-console [--events]\n".utf8))
    exit(2)
}

func monitor() {
    let session = LinuxSession()
    if eventsOnly {
        session.onEvent = { frame in
            print(frame + "\n")
            fflush(stdout)
        }
    }
    while running != 0 {
        session.tick()
        if !eventsOnly, let state = session.snapshot() {
            print(state)
            fflush(stdout)
        }
        Thread.sleep(forTimeInterval: 0.016)
    }
}
monitor()
