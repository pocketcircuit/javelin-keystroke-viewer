import Foundation

private func session(_ handle: UnsafeMutableRawPointer) -> LinuxSession {
    Unmanaged<LinuxSession>.fromOpaque(handle).takeUnretainedValue()
}

@_cdecl("viewer_open")
public func viewerOpen() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(LinuxSession()).toOpaque()
}

@_cdecl("viewer_poll")
public func viewerPoll(_ handle: UnsafeMutableRawPointer) -> UnsafeMutablePointer<CChar>? {
    let driver = session(handle)
    driver.tick()
    return driver.snapshot().flatMap { strdup($0) }
}

@_cdecl("viewer_layout")
public func viewerLayout(_ handle: UnsafeMutableRawPointer, _ name: UnsafePointer<CChar>) {
    session(handle).select(layout: String(cString: name))
}

@_cdecl("viewer_close")
public func viewerClose(_ handle: UnsafeMutableRawPointer) {
    Unmanaged<LinuxSession>.fromOpaque(handle).release()
}
