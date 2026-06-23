import Foundation

@objc(MainAppXPCProtocol)
public protocol MainAppXPCProtocol {
    /// Receive a serialized batch of keystroke telemetry from the Agent
    func receiveTelemetryBatch(timingsData: Data, nonce: UInt64, signature: Data, withReply reply: @escaping (Bool) -> Void)
    
    /// Report a security threat detected by the Agent
    func reportThreat(pid: Int32, processName: String, reason: String, withReply reply: @escaping (Bool) -> Void)
    
    /// Report Endpoint Security client initialization status from the Agent
    func updateAgentStatus(isMonitoringActive: Bool, error: String?, withReply reply: @escaping (Bool) -> Void)
    
    /// Report hardware/software latency delta during enrollment
    func reportLatencyDelta(nanoseconds: Double, withReply reply: @escaping (Bool) -> Void)
}

@objc(AgentXPCProtocol)
public protocol AgentXPCProtocol {
    /// Register the main app's exported object with the agent so the agent can stream telemetry
    func registerVaultClient(withReply reply: @escaping (Bool) -> Void)
    
    /// Request the Agent to terminate a malicious/untrusted process
    func terminateProcess(pid: Int32, withReply reply: @escaping (Bool) -> Void)
    
    /// Update the latency threshold for hardware/software timing verification
    func updateLatencyThreshold(nanoseconds: Double, withReply reply: @escaping (Bool) -> Void)
    
    /// Pause or resume keystroke telemetry collection
    func setMonitoringPaused(_ paused: Bool, withReply reply: @escaping (Bool) -> Void)
}
