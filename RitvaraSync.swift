import AppKit

let files = FileManager.default
let home = files.homeDirectoryForCurrentUser
let state = home.appendingPathComponent("Library/Application Support/RitvaraRenewal")
let original = home.appendingPathComponent("Documents/DisciplineTracker")
let arguments = ProcessInfo.processInfo.arguments

guard let request = arguments.last, arguments.count > 1 else { exit(64) }
let stage = URL(fileURLWithPath: request).standardizedFileURL
guard stage.deletingLastPathComponent().path == state.path,
      stage.lastPathComponent.hasPrefix("sync.") else { exit(64) }

let result = stage.appendingPathComponent("result")
let copy = stage.appendingPathComponent("source")
let project = "DisciplineTracker.xcodeproj/project.pbxproj"

func copyProject() throws {
    // Open the file in this app so macOS can request Files and Folders access.
    let projectFile = try FileHandle(forReadingFrom: original.appendingPathComponent(project))
    try projectFile.close()
    try files.createDirectory(at: copy, withIntermediateDirectories: false)
    let rsync = Process()
    rsync.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
    rsync.arguments = [
        "-a", "--safe-links", "--exclude=.git", "--exclude=.DS_Store", "--exclude=xcuserdata",
        original.path + "/", copy.path + "/"
    ]
    try rsync.run()
    rsync.waitUntilExit()
    guard rsync.terminationStatus == 0,
          files.isReadableFile(atPath: copy.appendingPathComponent(project).path) else {
        throw NSError(domain: "Ritvara Sync", code: Int(rsync.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: "Copierea proiectului a eșuat."])
    }
}

final class SyncDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try copyProject()
            try "ok\n".write(to: result, atomically: true, encoding: .utf8)
        } catch {
            try? "error: \(error.localizedDescription)\n".write(to: result, atomically: true, encoding: .utf8)
        }
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = SyncDelegate()
app.delegate = delegate
app.run()
