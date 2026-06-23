import Foundation
import Cocoa
import ServiceManagement
import SwiftUI
import Combine

struct ThreatAlert: Identifiable {
    let id = UUID()
    let pid: Int32
    let processName: String
    let reason: String
}

class VaultClient: NSObject, ObservableObject, MainAppXPCProtocol {
    private var agentConnection: NSXPCConnection?
    
    @Published var isAgentConnected = false
    @Published var telemetryEvents: [TelemetryEvent] = []
    @Published var activeThreat: ThreatAlert? = nil
    @Published var isEndpointSecurityActive = false
    @Published var endpointSecurityError: String? = nil
    
    private var lastNonce: UInt64 = 0
    
    let secureEnclave = SecureEnclaveManager()
    
    override init() {
        super.init()
        installLaunchAgent()
        connectToAgent()
    }
    
    private func installLaunchAgent() {
        if #available(macOS 13.0, *) {
            let service = SMAppService.agent(plistName: "com.keyboardbio.agent.plist")
            do {
                // Force unregister to flush old broken plist cache from launchd
                try? service.unregister()
                
                if service.status != .enabled {
                    try service.register()
                    NSLog("✅ LaunchAgent successfully registered via SMAppService.")
                } else {
                    NSLog("ℹ️ LaunchAgent is already enabled.")
                }
            } catch {
                NSLog("❌ Failed to register LaunchAgent: \(error)")
            }
        }
    }
    
    private func connectToAgent() {
        let connection = NSXPCConnection(machServiceName: "com.keyboardbio.agent.xpc", options: [])
        
        connection.remoteObjectInterface = NSXPCInterface(with: AgentXPCProtocol.self)
        connection.exportedInterface = NSXPCInterface(with: MainAppXPCProtocol.self)
        connection.exportedObject = self
        
        connection.interruptionHandler = { [weak self] in
            NSLog("❌ Vault: XPC connection interrupted. The background agent may have crashed or restarted.")
            DispatchQueue.main.async { self?.isAgentConnected = false }
        }
        connection.invalidationHandler = { [weak self] in
            NSLog("❌ Vault: XPC connection invalidated. This usually indicates a fatal Mach IPC privilege failure, missing entitlements, or the LaunchAgent domain is mismatched.")
            DispatchQueue.main.async { self?.isAgentConnected = false }
        }
        
        connection.resume()
        self.agentConnection = connection
        
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            NSLog("❌ Vault: Failed to get proxy: \(error)")
        } as? AgentXPCProtocol
        
        proxy?.registerVaultClient { success in
            DispatchQueue.main.async {
                self.isAgentConnected = success
                if success {
                    NSLog("✅ Vault: Successfully registered bidrectional stream with Background Agent.")
                    if let profileData = UserDefaults.standard.data(forKey: "keyguard.user_profile"),
                       let profile = try? JSONDecoder().decode(UserProfile.self, from: profileData) {
                        self.updateLatencyThreshold(nanoseconds: profile.maxAllowedDelta)
                    }
                } else {
                    NSLog("❌ Vault: Agent rejected registration.")
                }
            }
        }
    }
    
    // MainAppXPCProtocol
    func receiveTelemetryBatch(timingsData: Data, nonce: UInt64, signature: Data, withReply reply: @escaping (Bool) -> Void) {
        do {
            guard let timings = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSArray.self, from: timingsData) as? [Double] else {
                reply(false)
                return
            }
            
            // Replay Attack Prevention
            if nonce <= self.lastNonce && self.lastNonce != 0 {
                NSLog("🚨 XPC REPLAY ATTACK DETECTED: Invalid nonce \(nonce). Rejecting payload.")
                reply(false)
                return
            }
            self.lastNonce = nonce
            
            // Note: Verify the `signature` here using the Agent's public key
            
            NSLog("🔒 Vault received telemetry batch of size: \(timings.count)")
            
            // Forward to Biometric Engine
            BiometricEngine.shared.processTelemetryBatch(timings)
            
            // Try to sign the telemetry batch if the vault is initialized
            var signature: Data? = nil
            if secureEnclave.isVaultInitialized {
                do {
                    signature = try secureEnclave.signData(timingsData)
                } catch {
                    NSLog("Failed to sign telemetry: \(error)")
                }
            }
            
            let event = TelemetryEvent(timestamp: Date(), size: timings.count / 3, signature: signature)
            
            DispatchQueue.main.async {
                self.telemetryEvents.insert(event, at: 0)
                if self.telemetryEvents.count > 50 {
                    self.telemetryEvents.removeLast()
                }
            }
            
            reply(true)
        } catch {
            NSLog("Failed to decode telemetry data: \(error)")
            reply(false)
        }
    }
    
    // MainAppXPCProtocol - Threat reporting
    func reportThreat(pid: Int32, processName: String, reason: String, withReply reply: @escaping (Bool) -> Void) {
        NSLog("🚨 Threat reported from Agent: \(processName) (PID \(pid)) - \(reason)")
        DispatchQueue.main.async {
            self.activeThreat = ThreatAlert(pid: pid, processName: processName, reason: reason)
            
            // Enrollment / Monitoring Integrity: Trigger immediate lockout if input stream is intercepted (pid == -1)
            if pid == -1 {
                TrustScoreManager.shared.triggerLockout()
            }
        }
        reply(true)
    }
    
    // MainAppXPCProtocol - Agent status reporting
    func updateAgentStatus(isMonitoringActive: Bool, error: String?, withReply reply: @escaping (Bool) -> Void) {
        NSLog("ℹ️ Agent status updated: monitoring=\(isMonitoringActive), error=\(error ?? "None")")
        DispatchQueue.main.async {
            self.isEndpointSecurityActive = isMonitoringActive
            self.endpointSecurityError = error
        }
        reply(true)
    }
    
    // MainAppXPCProtocol - Latency Telemetry
    func reportLatencyDelta(nanoseconds: Double, withReply reply: @escaping (Bool) -> Void) {
        BiometricEngine.shared.processLatencyDelta(nanoseconds)
        reply(true)
    }
    
    func updateLatencyThreshold(nanoseconds: Double) {
        let proxy = agentConnection?.remoteObjectProxyWithErrorHandler { error in
            NSLog("❌ Vault: Failed to get proxy to update threshold: \(error)")
        } as? AgentXPCProtocol
        proxy?.updateLatencyThreshold(nanoseconds: nanoseconds) { _ in }
    }
    
    // Process termination request via Agent
    func terminateProcess(pid: Int32) {
        let proxy = agentConnection?.remoteObjectProxyWithErrorHandler { error in
            NSLog("❌ Vault: Failed to get proxy to terminate process: \(error)")
        } as? AgentXPCProtocol
        
        proxy?.terminateProcess(pid: pid) { success in
            DispatchQueue.main.async {
                if success {
                    NSLog("✅ Successfully terminated process \(pid)")
                } else {
                    NSLog("❌ Agent failed to terminate process \(pid)")
                }
            }
        }
    }
    func setMonitoringPaused(_ paused: Bool) {
        let proxy = agentConnection?.remoteObjectProxyWithErrorHandler { error in
            NSLog("❌ Vault: Failed to get proxy to pause monitoring: \(error)")
        } as? AgentXPCProtocol
        proxy?.setMonitoringPaused(paused) { _ in }
    }
}

@main
struct KeyGuardAppMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("isMonitoringPaused") private var isMonitoringPaused = false
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
        
        MenuBarExtra("KeyGuard", systemImage: isMonitoringPaused ? "pause.circle.fill" : "lock.shield.fill") {
            Button(isMonitoringPaused ? "Resume Monitoring" : "Pause Monitoring") {
                isMonitoringPaused.toggle()
                appDelegate.vault?.setMonitoringPaused(isMonitoringPaused)
            }
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var vault: VaultClient?
    var window: NSWindow!
    
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        // Initialize the Vault
        let vaultClient = VaultClient()
        self.vault = vaultClient
        
        // Setup SwiftUI View
        let contentView = MainView(vaultClient: vaultClient)
        
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.center()
        window.title = "KeyboardBIO - Vault"
        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        
        // Sync initial pause state
        let isPaused = UserDefaults.standard.bool(forKey: "isMonitoringPaused")
        if isPaused {
            vaultClient.setMonitoringPaused(true)
        }
    }
}
