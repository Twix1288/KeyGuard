import Foundation
import Cocoa
import CoreGraphics
import IOKit.hid
import os
import Carbon.HIToolbox

class DualLayerEngine {
    static let shared = DualLayerEngine()
    
    // Hardware Timestamps Buffer
    private var hardwareTimestamps: [UInt64] = []
    private var bufferLock = os_unfair_lock_s()
    
    // The magical tag we apply to legitimate keystrokes
    private let MAGIC_TAG: Int64 = 0x1337BEEF
    
    // Telemetry Callback: (eventType, timestamp, keycode)
    var onValidKeystroke: ((Double, Double, Int) -> Void)?
    
    // Latency Telemetry Callback: (deltaNanoseconds)
    var onLatencyDelta: ((Double) -> Void)?
    
    // Dynamic Threshold (0 means calibration mode)
    var maxAllowedDelta: Double = 0
    
    // CGEventTap
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    
    // IOHIDManager
    private var hidManager: IOHIDManager?
    private var isHardwareLayerActive = false
    
    // Concurrency-safe Pause Flag
    private let pauseLock = NSLock()
    private var _isPaused = false
    var isPaused: Bool {
        get {
            pauseLock.lock()
            defer { pauseLock.unlock() }
            return _isPaused
        }
        set {
            pauseLock.lock()
            _isPaused = newValue
            pauseLock.unlock()
        }
    }
    
    private init() {}
    
    func start() {
        startHardwareLayer()
        startSoftwareLayer()
    }
    
    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let manager = hidManager {
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }
    // MARK: - Layer 1: Hardware Intercept (IOKit)
    private func startHardwareLayer() {
        hidManager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        guard let manager = hidManager else {
            NSLog("❌ Failed to create IOHIDManager")
            return
        }
        
        let keyboardMatch: [String: Any] = [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
        ]
        IOHIDManagerSetDeviceMatching(manager, keyboardMatch as CFDictionary)
        
        let callback: IOHIDValueCallback = { context, result, sender, value in
            let engine = Unmanaged<DualLayerEngine>.fromOpaque(context!).takeUnretainedValue()
            if engine.isPaused { return }
            
            os_unfair_lock_lock(&engine.bufferLock)
            
            let timestamp = IOHIDValueGetTimeStamp(value)
            let intValue = IOHIDValueGetIntegerValue(value)
            if intValue > 0 {
                engine.hardwareTimestamps.append(timestamp)
                if engine.hardwareTimestamps.count > 50 {
                    engine.hardwareTimestamps.removeFirst(engine.hardwareTimestamps.count - 50)
                }
            }
            os_unfair_lock_unlock(&engine.bufferLock)
            
            // SEI Handling: If Secure Event Input is active, we emit blind telemetry directly
            if IsSecureEventInputEnabled() {
                let currentTime = Date().timeIntervalSince1970
                if let callback = engine.onValidKeystroke {
                    DispatchQueue.global(qos: .userInitiated).async {
                        // Keycode -1 signifies an SEI blinded key
                        // Pass 1.0 as event type to represent keyDown
                        callback(1.0, currentTime, -1)
                    }
                }
            }
        }
        
        IOHIDManagerRegisterInputValueCallback(manager, callback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        
        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if openResult == kIOReturnSuccess {
            isHardwareLayerActive = true
            NSLog("✅ Layer 1: IOKit Hardware Intercept active.")
        } else {
            isHardwareLayerActive = false
            NSLog("⚠️ Layer 1: Failed to open IOHIDManager. Error: \(openResult). Root privileges or Input Monitoring required.")
        }
    }
    

    // MARK: - Layer 2: OS Intercept (CGEventTap)
    private func startSoftwareLayer() {
        if !CGPreflightListenEventAccess() {
            NSLog("⚠️ CGPreflightListenEventAccess is false. Attempting to request access...")
            let accessGranted = CGRequestListenEventAccess()
            if !accessGranted {
                NSLog("❌ Accessibility / Input Monitoring access denied. Cannot start CGEventTap.")
                return
            }
        }
        
        // Listen to keyDown, keyUp, and the two tap disabled events
        let eventMask = (1 << CGEventType.keyDown.rawValue) | 
                        (1 << CGEventType.keyUp.rawValue) |
                        (1 << CGEventType.tapDisabledByTimeout.rawValue) |
                        (1 << CGEventType.tapDisabledByUserInput.rawValue)
        
        // Use .defaultTap to actively intercept and modify events
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: { (proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? in
                let engine = Unmanaged<DualLayerEngine>.fromOpaque(refcon!).takeUnretainedValue()
                return engine.safeHandleSoftwareEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            NSLog("❌ Failed to create event tap. Make sure the LaunchAgent has Accessibility permissions.")
            return
        }
        
        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        NSLog("✅ Layer 2: CGEventTap Intercept active.")
    }
    
    private func safeHandleSoftwareEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // OS-Level Timeout Recovery
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            print("⚠️ CGEventTap disabled by OS timeout/user. Attempting to re-enable...")
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        
        // Graceful Passthrough on Error/Exception (simulated via strict do-catch logic internally)
        // If anything fails in the logic, we must return the event so the keyboard keeps working.
        
        // If it's already tagged, let it through (it's either our injected noise or already processed)
        if event.getIntegerValueField(.eventSourceUserData) == MAGIC_TAG {
            return Unmanaged.passUnretained(event)
        }
        
        // If monitoring is paused, pass through untouched
        if isPaused {
            return Unmanaged.passUnretained(event)
        }
        
        // Loop Break: If the event was created by our own PID (our injected noise), drop it silently
        let myPID = Int64(ProcessInfo.processInfo.processIdentifier)
        if event.getIntegerValueField(.eventSourceUnixProcessID) == myPID {
            return nil
        }
        
        if type == .keyDown || type == .keyUp {
            // Anti-Spoofing: Cross-reference with hardware layer
            let isSpoof = verifyHardwareOrigin(event: event) == false
            
            if isSpoof {
                print("🚨 SYNTHETIC SPOOF DETECTED: Dropping keylogger injection.")
                // Drop the event entirely
                return nil
            } else {
                // Legitimate keystroke
                event.setIntegerValueField(.eventSourceUserData, value: MAGIC_TAG)
                
                let timestamp = Date().timeIntervalSince1970
                let keycode = Int(event.getIntegerValueField(.keyboardEventKeycode))
                
                // Offload Heavy Processing: Asynchronous dispatch of the telemetry
                if let callback = onValidKeystroke {
                    let eventType = (type == .keyDown) ? 1.0 : 0.0
                    DispatchQueue.global(qos: .userInitiated).async {
                        callback(eventType, timestamp, keycode)
                    }
                }
            }
        }
        
        return Unmanaged.passUnretained(event)
    }
    
    private func verifyHardwareOrigin(event: CGEvent) -> Bool {
        // If the hardware layer failed to initialize or isn't active, pass events through to prevent keyboard lockout.
        guard isHardwareLayerActive else { return true }
        
        os_unfair_lock_lock(&bufferLock)
        defer { os_unfair_lock_unlock(&bufferLock) }
        
        if hardwareTimestamps.isEmpty {
            return maxAllowedDelta == 0  // true during calibration, false during enforcement
        }
        
        let hardwareTime = hardwareTimestamps.removeFirst()
        let eventTime = event.timestamp
        
        let deltaNanoseconds = abs(Double(eventTime) - Double(hardwareTime))
        
        if maxAllowedDelta > 0 && deltaNanoseconds > maxAllowedDelta {
            print("🚨 TIMING ANOMALY: Hardware/Software latency delta is \(deltaNanoseconds / 1_000_000.0)ms (Max allowed: \(maxAllowedDelta / 1_000_000.0)ms). Potential interceptor.")
            
            // Report to KeyloggerDetector
            DispatchQueue.global(qos: .userInitiated).async {
                KeyloggerDetector.shared.reportTimingAnomaly(deltaMs: deltaNanoseconds / 1_000_000.0, maxAllowedMs: self.maxAllowedDelta / 1_000_000.0)
            }
            return false
        }
        
        if maxAllowedDelta == 0 {
            if let callback = onLatencyDelta {
                DispatchQueue.global(qos: .userInitiated).async {
                    callback(deltaNanoseconds)
                }
            }
        }
        
        return true
    }
}
