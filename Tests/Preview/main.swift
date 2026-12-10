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
let packaged = CommandLine.arguments.contains("--packaged")
if !packaged { SwiftQuit.activateAutomaticAppClosing() }
NSWorkspace.shared.open([url], withApplicationAt: previewURL, configuration: NSWorkspace.OpenConfiguration())
func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}
func testWindow(_ file: URL) -> AXUIElement {
    var document: AXUIElement?
    precondition(wait(15) {
        guard let app = preview(),
              let windows = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] else { return false }
        document = windows.first { (attribute($0, kAXDocumentAttribute) as? String)?.hasSuffix("/" + file.lastPathComponent) == true }
        return document != nil
    }, "Test PDF did not open")
    return document!
}
func close(_ window: AXUIElement) {
    let button = attribute(window, kAXCloseButtonAttribute)!
    precondition(CFGetTypeID(button) == AXUIElementGetTypeID())
    precondition(AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success)
}
_ = testWindow(url)
let originalPreview = preview()!
let root = AXUIElementCreateApplication(originalPreview.processIdentifier)
func hidden() -> Bool? { attribute(root, kAXHiddenAttribute) as? Bool }
// Invoke Preview's Command-H menu action and observe the target itself.
let menuBar = attribute(root, kAXMenuBarAttribute)! as! AXUIElement
let menus = attribute(menuBar, kAXChildrenAttribute) as! [AXUIElement]
let appMenu = menus.first { attribute($0, kAXTitleAttribute) as? String == originalPreview.localizedName }!
let submenu = (attribute(appMenu, kAXChildrenAttribute) as! [AXUIElement])[0]
let items = attribute(submenu, kAXChildrenAttribute) as! [AXUIElement]
let hideItem = items.first {
    (attribute($0, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "h"
        && (attribute($0, kAXMenuItemCmdModifiersAttribute) as? Int) == 0
}!
precondition(AXUIElementPerformAction(hideItem, kAXPressAction as CFString) == .success)
precondition(wait(5) { hidden() == true }, "Preview did not hide")
precondition(!wait(4) { originalPreview.isTerminated || hidden() == false }, "Hidden Preview did not survive the quit delay")
NSWorkspace.shared.openApplication(at: previewURL, configuration: NSWorkspace.OpenConfiguration())
precondition(wait(5) { hidden() == false && !originalPreview.isTerminated }, "Preview did not unhide")
let window = testWindow(url)
precondition(AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success)
_ = wait(4) { false }
precondition(preview() != nil, "Minimized Preview quit")
precondition(AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success)
let secondURL = dir.appendingPathComponent("Second.pdf")
precondition(pdf.write(to: secondURL))
NSWorkspace.shared.open([secondURL], withApplicationAt: previewURL, configuration: NSWorkspace.OpenConfiguration())
let secondWindow = testWindow(secondURL)
precondition(!CFEqual(window, secondWindow), "Test requires two separate windows")
close(secondWindow)
_ = wait(4) { false }
precondition(preview() != nil, "Closing one of two PDFs quit Preview")
close(testWindow(url))
if !wait(12, until: { preview() == nil }), let app = preview() {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    let windows = attribute(element, kAXWindowsAttribute) as? [AXUIElement]
    NSLog("Remaining AX windows: %@", String(describing: windows?.map { window in
        [kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute].map { key in
            String(describing: attribute(window, key))
        }
    }))
    fatalError("Preview stayed running after the red close button")
}
print("PASS: Preview survived minimize and closing one of two PDFs, then quit after closing the last test PDF")

// Opening Preview directly is also a normal way to start choosing a PDF.
// Leave the picker idle longer than the quit delay before opening a document.
if packaged {
    NSWorkspace.shared.openApplication(at: previewURL, configuration: NSWorkspace.OpenConfiguration())
    func hasPicker() -> Bool {
        guard let app = preview(),
              let windows = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] else { return false }
        return windows.contains { (attribute($0, kAXIdentifierAttribute) as? String) == "open-panel" }
    }
    if !wait(3, until: hasPicker) {
        // Some desktops launch Preview without bringing up the chooser.
        // Exercise File > Open explicitly in that case.
        let app = preview()!
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let bar = attribute(root, kAXMenuBarAttribute)! as! AXUIElement
        let menus = attribute(bar, kAXChildrenAttribute) as! [AXUIElement]
        let file = menus.first { attribute($0, kAXTitleAttribute) as? String == "File" }!
        let submenu = (attribute(file, kAXChildrenAttribute) as! [AXUIElement])[0]
        let items = attribute(submenu, kAXChildrenAttribute) as! [AXUIElement]
        let open = items.first { (attribute($0, kAXMenuItemCmdCharAttribute) as? String)?.lowercased() == "o" }!
        precondition(AXUIElementPerformAction(open, kAXPressAction as CFString) == .success)
        precondition(wait(8, until: hasPicker), "Preview File > Open did not display its picker")
    }
    _ = wait(4) { false }
    precondition(preview() != nil, "A picker opened directly was terminated")
    NSWorkspace.shared.open([url], withApplicationAt: previewURL, configuration: NSWorkspace.OpenConfiguration())
    let pickedWindow = testWindow(url)
    _ = wait(2) { false }
    close(pickedWindow)
    precondition(wait(12) { preview() == nil }, "Opening Preview to its picker prevented automatic quit after the PDF closed")
    print("PASS: opening to the picker, opening a PDF, and closing the document")
}
