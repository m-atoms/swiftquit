import AppKit

final class Probe: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let baseline = CommandLine.arguments.contains("--baseline")
    var closedWhileVisible = false
    var baselineComplete = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { NSApp.hide(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            precondition(NSApp.isHidden, "Test app failed to hide")
            self.window.close()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 11) {
            precondition(NSApp.isHidden && !self.window.isVisible)
            print("PASS hidden without a window past the quit delay")
            NSApp.unhide(nil)
            self.window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) {
            precondition(!NSApp.isHidden && self.window.isVisible)
            self.closedWhileVisible = true
            self.window.close()
        }
        if baseline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 24) {
                self.baselineComplete = true
                NSApp.terminate(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 32) {
            fatalError("Swift Quit did not quit the app after the visible close")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        precondition(closedWhileVisible, "The hidden app quit early")
        precondition(!baseline || baselineComplete, "The control quit by itself")
        print(baseline ? "PASS control stayed running after the visible close"
                       : "PASS quit after restoring and closing the last window")
    }
}

let app = NSApplication.shared
let probe = Probe()
app.setActivationPolicy(.regular)
app.delegate = probe
app.run()
