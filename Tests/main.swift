import AppKit

// UI globals supplied by AppDelegate in the application target.
let userDefaults = UserDefaults(suiteName: "SwiftQuitTests-" + UUID().uuidString)!
var swiftQuitSettings = SwiftQuit.getSettings()
var swiftQuitExcludedApps: [String] = []
var statusItem: NSStatusItem!

func check(_ label: String, _ samples: [WindowSnapshot?], quitsAt: [Int] = []) {
    var history = WindowHistory()
    let actual = samples.indices.filter {
        history.observe(samples[$0], now: Double($0), delay: 2)
    }
    precondition(actual == quitsAt, "\(label): \(actual)")
    print("PASS", label)
}

check("idle process", [.empty, .empty, .empty, .empty])
check("last document", [.occupied, .empty, .empty, .empty, .empty], quitsAt: [3])
check("remaining or minimized window", Array(repeating: .occupied, count: 6))
check("hide, then unhide with no AX windows", [.occupied, .hidden, .hidden, .hidden, .empty, .empty, .empty])
check("hide at quit deadline", [.occupied, .empty, .empty, .hidden, .empty, .empty, .empty])
check("hide after AX failure cancels pending quit", [.occupied, .empty, nil, .hidden, .empty, .empty, .empty])
check("real close after unhide", [.occupied, .hidden, .occupied, .empty, .empty, .empty], quitsAt: [5])
check("Preview document to picker", [.occupied, .previewPicker, .previewPicker, .previewPicker], quitsAt: [3])
check("Preview opened to picker", Array(repeating: .previewPicker, count: 6))
check("picker canceled", [.previewPicker, .empty, .empty, .empty], quitsAt: [3])
check("new picker during delay", [.occupied, .empty, .previewPicker, .previewPicker, .previewPicker])
check("rapid reopen then close", [.occupied, .empty, .occupied, .empty, .empty, .empty], quitsAt: [5])
check("AX failure during delay", [.occupied, .empty, nil, .empty, .empty, .empty], quitsAt: [5])
check("AX timeout exactly as PDF closes", [.occupied, nil, .empty, .empty, .empty], quitsAt: [4])
check("AX timeout before any window", [nil, .empty, .empty, .empty])
check("reopen during AX timeout", [.occupied, .empty, nil, .occupied, .occupied, .occupied])
check("new PDF during picker delay", [.occupied, .previewPicker, .occupied, .occupied, .occupied])

let exception = "/Applications/Bitwarden.app"
let included = "/Applications/Tést App.app"
userDefaults.set([exception], forKey: "SwiftQuitExcludedApps")
userDefaults.set(["excludeBehaviour": "excludeApps"], forKey: "SwiftQuitSettings")
precondition(!SwiftQuit.shouldCloseApplication(applicationPath: exception))
precondition(SwiftQuit.shouldCloseApplication(applicationPath: included))
userDefaults.set(["excludeBehaviour": "includeApps"], forKey: "SwiftQuitSettings")
precondition(SwiftQuit.shouldCloseApplication(applicationPath: exception))
precondition(!SwiftQuit.shouldCloseApplication(applicationPath: included))
print("PASS include and exclude settings")
