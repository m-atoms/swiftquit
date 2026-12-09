//
//  SwiftQuit.swift
//  Swift Quit
//
//  Created by Johnny Baird on 5/25/22.
//

import Foundation
import AppKit
import ApplicationServices

class SwiftQuit {

    private static let windowMonitoringQueue = DispatchQueue(
        label: "onebadidea.Swift-Quit.window-monitoring",
        qos: .utility
    )
    private static var windowPollingTimer: DispatchSourceTimer?
    private static var sessions: [pid_t: Session] = [:]

    private struct Session {
        let app: NSRunningApplication
        var history = WindowHistory()
    }

    /*
     Settings
     */
    
    @objc class func getSettings() -> [String:String] {
        return userDefaults.object(forKey: "SwiftQuitSettings") as? [String:String] ?? ["launchAtLogin":"false","menubarIconEnabled":"true","excludeBehaviour":"excludeApps","launchHidden":"true","closeDelay":"2"]
    }
    
    @objc class func updateSettings(){
        userDefaults.set(swiftQuitSettings, forKey: "SwiftQuitSettings")
    }
    
    @objc class func getExcludedApps() -> [String] {
        return userDefaults.object(forKey: "SwiftQuitExcludedApps") as? [String] ?? []
    }
    
    @objc class func updateExcludedApps(){
        userDefaults.set(swiftQuitExcludedApps, forKey: "SwiftQuitExcludedApps")
    }
    
    @objc class func enableExcludedApps(){
        swiftQuitSettings["excludeBehaviour"] = "excludeApps"
        updateSettings()
    }
    
    @objc class func enableIncludedApps(){
        swiftQuitSettings["excludeBehaviour"] = "includeApps"
        updateSettings()
    }
    
    @objc class func enableMenubarIcon(){
        swiftQuitSettings["menubarIconEnabled"] = "true"
        updateSettings()
    }
    @objc class func disableMenubarIcon(){
        swiftQuitSettings["menubarIconEnabled"] = "false"
        updateSettings()
    }
    
    @objc class func enableLaunchAtLogin(){
        swiftQuitSettings["launchAtLogin"] = "true"
        updateSettings()
    }
    @objc class func disableLaunchAtLogin(){
        swiftQuitSettings["launchAtLogin"] = "false"
        updateSettings()
    }
    
    @objc class func enableLaunchHidden(){
        swiftQuitSettings["launchHidden"] = "true"
        updateSettings()
    }
    @objc class func disableLaunchHidden(){
        swiftQuitSettings["launchHidden"] = "false"
        updateSettings()
    }

    @objc class func setCloseDelay(_ delay: String){
        swiftQuitSettings["closeDelay"] = delay
        updateSettings()
    }

    @objc class func activateAutomaticAppClosing(){
        guard windowPollingTimer == nil else {
            return
        }

        // Window-destroyed events are not delivered reliably on macOS 26.
        // Poll the accessibility window list and detect nonzero-to-zero
        // transitions instead.
        let pollingTimer = DispatchSource.makeTimerSource(
            queue: windowMonitoringQueue
        )
        pollingTimer.schedule(
            deadline: .now(),
            repeating: .milliseconds(500),
            leeway: .milliseconds(100)
        )
        pollingTimer.setEventHandler {
            inspectRunningApplications()
        }
        windowPollingTimer = pollingTimer
        pollingTimer.resume()
    }

    private class func inspectRunningApplications() {
        autoreleasepool {
            let delay = TimeInterval(getSettings()["closeDelay"] ?? "") ?? 2
            // AppKit refreshes running application state on its main run loop.
            // Keep the potentially blocking Accessibility calls on the polling queue.
            let running = DispatchQueue.main.sync { NSWorkspace.shared.runningApplications }
            let applications = running.filter { app in
                guard let path = app.bundleURL?.path else { return false }
                return app.activationPolicy == .regular && app.isFinishedLaunching
                    && !app.isTerminated && app.processIdentifier != getpid()
                    && !excludedSystemApplications.contains(path)
                    && shouldCloseApplication(applicationPath: path)
            }
            let active = Set(applications.map(\.processIdentifier))
            sessions = sessions.filter { active.contains($0.key) }
            for app in applications {
                let pid = app.processIdentifier
                var session = sessions[pid] ?? Session(app: app)
                if !session.app.isEqual(app) {
                    session = Session(app: app)
                }
                let element = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(element, 0.2)
                let windows = snapshot(for: app, element: element)
                #if WINDOW_DIAGNOSTICS
                NSLog("monitor pid=%d snapshot=%@", pid, String(describing: windows))
                #endif
                let shouldQuit = session.history.observe(windows, now: ProcessInfo.processInfo.systemUptime,
                                                         delay: max(1, delay))
                sessions[pid] = session
                if shouldQuit, !app.isTerminated, let path = app.bundleURL?.path,
                   shouldCloseApplication(applicationPath: path),
                   targetReportsVisible(element) {
                    let requested = app.terminate()
                    #if WINDOW_DIAGNOSTICS
                    NSLog("normal quit request accepted=%d", requested)
                    #endif
                }
            }
        }
    }

    // The workspace can still report a hidden app as visible. Confirm with the
    // target immediately before sending a quit. A failed read vetoes the quit.
    private class func targetReportsVisible(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXHiddenAttribute as CFString, &value) == .success
            && (value as? Bool) == false
    }

    private class func snapshot(for app: NSRunningApplication, element: AXUIElement) -> WindowSnapshot? {
        let keys = [kAXHiddenAttribute, kAXWindowsAttribute] as CFArray
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, keys, [], &raw) == .success,
              let values = raw as? [Any], values.count == 2,
              let hidden = values[0] as? Bool else { return nil }
        if hidden { return .hidden }
        guard let windows = values[1] as? [AXUIElement] else { return nil }
        guard !windows.isEmpty else { return .empty }
        guard app.bundleIdentifier == "com.apple.Preview" else { return .occupied }

        // A localized window title cannot distinguish the Open panel from a PDF.
        // A failed/unrecognized identifier counts as an occupied window.
        for window in windows {
            var identifier: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, kAXIdentifierAttribute as CFString, &identifier) == .success,
                  identifier as? String == "open-panel" else { return .occupied }
        }
        return .previewPicker
    }

    private static let excludedSystemApplications: Set<String> = [
        "/System/Library/CoreServices/Spotlight.app",
        "/System/Library/CoreServices/Finder.app",
        "/System/Library/CoreServices/NotificationCenter.app"
    ]
    
    class func shouldCloseApplication(applicationPath: String) -> Bool {
        let currentSettings = getSettings()
        let currentExcludedApplications = getExcludedApps()

        return (
            currentSettings["excludeBehaviour"] == "excludeApps"
                && !currentExcludedApplications.contains(applicationPath)
        ) || (
            currentSettings["excludeBehaviour"] == "includeApps"
                && currentExcludedApplications.contains(applicationPath)
        )
    }
    
    class func hideMenu(){
        statusItem.isVisible = false
    }
    
    class func showMenu(){
        statusItem.isVisible = true
    }
    
    
}

// Count minimized windows as occupied. Hiding an app clears its close history.
// The next visible window can arm the monitor again. A picker by itself
// arms ordinary last-window handling, but opening Preview to choose a file
// never starts a countdown. Only a prior occupied window can do that.
enum WindowSnapshot { case occupied, previewPicker, empty, hidden }

struct WindowHistory {
    private var previous: WindowSnapshot?
    private var since: TimeInterval?
    private var restartDelay = false

    mutating func observe(_ current: WindowSnapshot?, now: TimeInterval, delay: TimeInterval) -> Bool {
        guard let current else {
            restartDelay = restartDelay || since != nil
            since = nil
            return false
        }
        defer {
            previous = current
            restartDelay = false
        }
        if current == .hidden || current == .occupied || (current == .previewPicker && previous == .empty) {
            since = nil
        } else if restartDelay || previous == .occupied || (previous == .previewPicker && current == .empty) {
            since = now
        }
        guard let since, now - since >= delay else { return false }
        self.since = nil
        return true
    }
}
