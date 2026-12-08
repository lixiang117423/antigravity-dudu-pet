import AppKit
import Foundation

if CommandLine.arguments.contains("--dump-sessions") {
    let monitor = SessionMonitor()
    let sessions = monitor.collectSnapshotSync()
    let formatter = ISO8601DateFormatter()
    let payload: [[String: Any]] = sessions.map { s in
        [
            "id": s.id,
            "shortId": s.shortId,
            "title": s.title,
            "projectName": s.projectName,
            "status": s.status.rawValue,
            "statusLabel": s.status.label,
            "detailText": s.detailText,
            "toolName": s.toolName,
            "updatedAt": formatter.string(from: s.updatedAt),
            "stepCount": s.stepCount,
            "isUnread": s.isUnread,
        ]
    }
    if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
       let str = String(data: data, encoding: .utf8) {
        print(str)
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = PetAppDelegate()
app.delegate = delegate
app.run()
