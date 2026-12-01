// Run only on a disposable macOS desktop. Uses the production monitor with
// ephemeral include-only settings and closes only PDFs created by this test.
import AppKit
import ApplicationServices
import PDFKit

let userDefaults = UserDefaults(suiteName: "SwiftQuitSmoke-" + UUID().uuidString)!
var swiftQuitSettings = SwiftQuit.getSettings()
var swiftQuitExcludedApps: [String] = []
var statusItem: NSStatusItem!
func preview() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Preview").first
}
func wait(_ seconds: Double, until condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    repeat {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        if condition() { return true }
    } while Date() < deadline
    return false
}
guard AXIsProcessTrusted() else {
    print("SKIP: This executable lacks Accessibility access on the runner.")
    exit(77)
}
guard preview() == nil else { fatalError("Preview already running; use an isolated desktop") }
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let url = dir.appendingPathComponent("Window-test.pdf")
let pdf = PDFDocument()
pdf.insert(PDFPage(), at: 0)
precondition(pdf.write(to: url))
let previewURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview")!
userDefaults.set(["excludeBehaviour": "includeApps", "closeDelay": "2"], forKey: "SwiftQuitSettings")
userDefaults.set([previewURL.path], forKey: "SwiftQuitExcludedApps")
SwiftQuit.activateAutomaticAppClosing()
NSWorkspace.shared.open([url], withApplicationAt: previewURL, configuration: NSWorkspace.OpenConfiguration())
func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}
var document: AXUIElement?
precondition(wait(15) {
    guard let app = preview(),
          let windows = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] else { return false }
    document = windows.first { (attribute($0, kAXDocumentAttribute) as? String)?.hasSuffix("/Window-test.pdf") == true }
    return document != nil
}, "Test PDF did not open")
let window = document!
precondition(AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success)
_ = wait(4) { false }
precondition(preview() != nil, "Minimized Preview quit")
precondition(AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success)
let button = attribute(window, kAXCloseButtonAttribute)!
precondition(CFGetTypeID(button) == AXUIElementGetTypeID())
precondition(AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success)
if !wait(12, until: { preview() == nil }), let app = preview() {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    let windows = attribute(element, kAXWindowsAttribute) as? [AXUIElement]
    NSLog("Remaining AX windows: %@", String(describing: windows?.map { window in
        [kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute, kAXTitleAttribute].map { key in
            String(describing: attribute(window, key))
        }
    }))
    fatalError("Preview stayed running after the red close button")
}
print("PASS: Preview survived minimize and quit after closing the last test PDF")
