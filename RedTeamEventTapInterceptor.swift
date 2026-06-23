import Foundation
import CoreGraphics

// RedTeamEventTapInterceptor: A red-team simulation tool that installs a CGEventTap
// at the head of the session and intercepts/modifies/drops keys.
// This is used to test KeyGuard's ability to detect software-layer event interception.

print("🕵️ Starting Red Team Event Tap Interceptor...")

// Ensure we have Accessibility/Input Monitoring access
if !CGPreflightListenEventAccess() {
    print("❌ Error: Accessibility permissions required. Please enable Terminal/Xcode in System Settings -> Privacy & Security -> Accessibility.")
    exit(1)
}

let eventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)

// Install a tap at the head of the session
guard let eventTap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .defaultTap,
    eventsOfInterest: CGEventMask(eventMask),
    callback: { (proxy, type, event, refcon) -> Unmanaged<CGEvent>? in
        let keycode = event.getIntegerValueField(.keyboardEventKeycode)
        
        // Simulating an active interceptor:
        // Let's modify keypresses or drop specific keys to simulate interception/spoofing.
        if type == .keyDown {
            print("😈 Intercepted KeyDown: Keycode \(keycode) - Modifying timestamp to simulate spoofing...")
            // Modify the timestamp to simulate a jitter/delay attack
            event.timestamp = event.timestamp + 100_000_000 // Add 100ms jitter
        }
        
        return Unmanaged.passUnretained(event)
    },
    userInfo: nil
) else {
    print("❌ Failed to create event tap. Make sure this process has Accessibility permissions.")
    exit(1)
}

let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
CGEvent.tapEnable(tap: eventTap, enable: true)

print("✅ Red Team Event Tap actively running. Press Ctrl+C to exit.")
CFRunLoopRun()
