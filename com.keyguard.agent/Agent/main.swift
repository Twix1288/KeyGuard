import Foundation
import Cocoa
import CryptoKit

class AgentDelegate: NSObject, NSXPCListenerDelegate, AgentXPCProtocol {
    private var vaultClient: MainAppXPCProtocol?
    private var telemetryBuffer = [Double]()
    private var currentNonce: UInt64 = 0
    private var secureEnclaveKey: SecureEnclave.P256.Signing.PrivateKey?
    
    override init() {
        super.init()
        
        do {
            secureEnclaveKey = try SecureEnclave.P256.Signing.PrivateKey()
            NSLog("✅ Agent generated ephemeral Secure Enclave signing key.")
        } catch {
            NSLog("❌ Failed to generate Secure Enclave key for Agent: \(error)")
        }
        
        DualLayerEngine.shared.onValidKeystroke = { [weak self] eventType, timestamp, keycode in
            self?.handleValidKeystroke(eventType: eventType, timestamp: timestamp, keycode: keycode)
        }
        
        DualLayerEngine.shared.onLatencyDelta = { [weak self] delta in
            self?.vaultClient?.reportLatencyDelta(nanoseconds: delta) { _ in }
        }
        
        KeyloggerDetector.shared.onThreatDetected = { [weak self] pid, processName, reason in
            self?.reportThreatToApp(pid: pid, processName: processName, reason: reason)
        }
    }
    
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: AgentXPCProtocol.self)
        newConnection.exportedObject = self
        
        newConnection.remoteObjectInterface = NSXPCInterface(with: MainAppXPCProtocol.self)
        
        newConnection.interruptionHandler = {
            NSLog("❌ Agent: XPC Connection interrupted. The Main App might have crashed or the connection dropped.")
            self.vaultClient = nil
        }
        
        newConnection.invalidationHandler = {
            NSLog("❌ Agent: XPC Connection invalidated. The connection was rejected or fatally broken. Usually due to Mach IPC port rights or missing entitlements.")
            self.vaultClient = nil
            DualLayerEngine.shared.stop()
        }
        
        newConnection.resume()
        return true
    }
    
    // AgentXPCProtocol Implementation
    func registerVaultClient(withReply reply: @escaping (Bool) -> Void) {
        if let connection = NSXPCConnection.current() {
            self.vaultClient = connection.remoteObjectProxyWithErrorHandler { error in
                NSLog("Failed to get remote object proxy: \(error)")
            } as? MainAppXPCProtocol
            NSLog("✅ Vault Client successfully registered with the Background Agent.")
            
            reply(true)
            
            // Start the dual-layer engine
            DualLayerEngine.shared.start()
            let esActive = KeyloggerDetector.shared.startMonitoring()
            
            // Notify client of current agent status
            self.vaultClient?.updateAgentStatus(isMonitoringActive: esActive, error: KeyloggerDetector.shared.initializationError) { success in
                NSLog("Vault client updated with Agent status. Success: \(success)")
            }
        } else {
            reply(false)
        }
    }
    
    func terminateProcess(pid: Int32, withReply reply: @escaping (Bool) -> Void) {
        NSLog("💀 Terminating process with PID: \(pid)")
        let result = kill(pid, SIGKILL)
        reply(result == 0)
    }
    
    func updateLatencyThreshold(nanoseconds: Double, withReply reply: @escaping (Bool) -> Void) {
        NSLog("⚙️ Agent updated latency threshold to \(nanoseconds) ns")
        DualLayerEngine.shared.maxAllowedDelta = nanoseconds
        reply(true)
    }
    
    func setMonitoringPaused(_ paused: Bool, withReply reply: @escaping (Bool) -> Void) {
        NSLog(paused ? "⏸️ Agent monitoring paused" : "▶️ Agent monitoring resumed")
        DualLayerEngine.shared.isPaused = paused
        reply(true)
    }
    
    private func reportThreatToApp(pid: Int32, processName: String, reason: String) {
        guard let client = vaultClient else {
            NSLog("⚠️ Threat detected, but no vault client is connected to receive it.")
            return
        }
        client.reportThreat(pid: pid, processName: processName, reason: reason) { acknowledged in
            NSLog("Threat acknowledgment status: \(acknowledged)")
        }
    }
    
    private func handleValidKeystroke(eventType: Double, timestamp: Double, keycode: Int) {
        // [type(1=down, 0=up), keycode, timestamp]
        telemetryBuffer.append(eventType)
        telemetryBuffer.append(Double(keycode))
        telemetryBuffer.append(timestamp)
        
        if telemetryBuffer.count >= 30 {
            flushTelemetry()
        }
    }
    
    private func flushTelemetry() {
        guard let client = vaultClient else { return }
        
        do {
            let data = try NSKeyedArchiver.archivedData(withRootObject: telemetryBuffer, requiringSecureCoding: false)
            currentNonce += 1
            
            // Cryptographically sign the batch and nonce
            var signatureData = Data()
            if let privateKey = secureEnclaveKey {
                var payloadToSign = data
                var nonceBytes = currentNonce
                payloadToSign.append(Data(bytes: &nonceBytes, count: MemoryLayout<UInt64>.size))
                
                let signature = try privateKey.signature(for: payloadToSign)
                signatureData = signature.derRepresentation
            }
            
            client.receiveTelemetryBatch(timingsData: data, nonce: currentNonce, signature: signatureData) { success in
                if !success {
                    NSLog("⚠️ Vault rejected telemetry batch.")
                }
            }
            telemetryBuffer.removeAll()
        } catch {
            NSLog("Failed to serialize or sign telemetry: \(error)")
        }
    }
    

}

// Entry Point
let listener = NSXPCListener(machServiceName: "com.keyboardbio.agent.xpc")
let delegate = AgentDelegate()
listener.delegate = delegate
listener.resume()
NSLog("KeyboardBIO Dual-Layer Agent is running on Mach port: com.keyboardbio.agent.xpc")
RunLoop.main.run()
