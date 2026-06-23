import Foundation
import EndpointSecurity
import AppKit

struct TrustedTeam {
    let teamId: String
    let developerName: String
    let lastVerified: Date
}

class KeyloggerDetector {
    static let shared = KeyloggerDetector()
    private var esClient: OpaquePointer? = nil
    
    // Threat callback: (pid, processName, reason)
    var onThreatDetected: ((Int32, String, String) -> Void)?
    
    // Trusted developer team IDs to whitelist
    private let trustedTeams: [TrustedTeam] = [
        TrustedTeam(teamId: "EQHXZ8M8AV", developerName: "Google (Chrome, V8, etc.)", lastVerified: Date(timeIntervalSince1970: 1718217300)),
        TrustedTeam(teamId: "UBF8T346G9", developerName: "Microsoft (VS Code, Edge, etc.)", lastVerified: Date(timeIntervalSince1970: 1718217300)),
        TrustedTeam(teamId: "657Z3L5E72", developerName: "Mozilla (Firefox)", lastVerified: Date(timeIntervalSince1970: 1718217300)),
        TrustedTeam(teamId: "43AQ936J96", developerName: "Mozilla alternate/older", lastVerified: Date(timeIntervalSince1970: 1718217300)),
        TrustedTeam(teamId: "B52A4A57G8", developerName: "Slack", lastVerified: Date(timeIntervalSince1970: 1718217300))
    ]
    
    // Debounce to avoid spamming alerts for the same process
    private var lastReportedTime: [Int32: Date] = [:]
    private var lock = NSLock()
    
    // Status of ESF client initialization
    private(set) var isMonitoringActive = false
    private(set) var initializationError: String? = nil
    
    private init() {}
    
    @discardableResult
    func startMonitoring() -> Bool {
        let now = Date()
        for team in trustedTeams {
            if now.timeIntervalSince(team.lastVerified) > 90 * 24 * 3600 {
                print("⚠️ [WARNING] Trusted Team ID \(team.teamId) (\(team.developerName)) has not been verified in over 90 days. Please verify and update.")
            }
        }
        var client: OpaquePointer? = nil
        
        let result = es_new_client(&client) { client, message in
            KeyloggerDetector.shared.handleESMessage(message: message.pointee)
        }
        
        if result == ES_NEW_CLIENT_RESULT_SUCCESS {
            guard let validClient = client else { return false }
            self.esClient = validClient
            
            var events = [
                ES_EVENT_TYPE_NOTIFY_EXEC,
                ES_EVENT_TYPE_NOTIFY_MMAP
            ]
            
            es_subscribe(validClient, &events, UInt32(events.count))
            print("✅ Endpoint Security client subscribed to EXEC and MMAP events.")
            isMonitoringActive = true
            initializationError = nil
            return true
        } else {
            isMonitoringActive = false
            let errorMsg: String
            switch result {
            case ES_NEW_CLIENT_RESULT_ERR_NOT_ENTITLED:
                errorMsg = "Not Entitled (Endpoint Security entitlement required)"
            case ES_NEW_CLIENT_RESULT_ERR_NOT_PRIVILEGED:
                errorMsg = "Not Privileged (must run as root/daemon)"
            case ES_NEW_CLIENT_RESULT_ERR_INTERNAL:
                errorMsg = "Internal Error"
            case ES_NEW_CLIENT_RESULT_ERR_INVALID_ARGUMENT:
                errorMsg = "Invalid Argument"
            case ES_NEW_CLIENT_RESULT_ERR_TOO_MANY_CLIENTS:
                errorMsg = "Too Many Clients"
            default:
                errorMsg = "Unknown Error (\(result.rawValue))"
            }
            print("❌ Failed to create Endpoint Security client. Error: \(errorMsg)")
            initializationError = errorMsg
            return false
        }
    }
    
    private func handleESMessage(message: es_message_t) {
        let eventType = message.event_type
        let process = message.process.pointee
        let pid = Int32(process.audit_token.val.5)
        
        // If our own process or kernel/launchd, ignore
        if pid == ProcessInfo.processInfo.processIdentifier || pid == 0 { return }
        
        // Heuristic filtering: Skip trusted/Apple processes
        if isTrustedProcess(process: process) {
            return
        }
        
        switch eventType {
        case ES_EVENT_TYPE_NOTIFY_MMAP:
            // Heuristic: If an untrusted process mmaps memory with PROT_EXEC, it may be dylib injection
            let mmapEvent = message.event.mmap
            let prot = mmapEvent.protection
            
            if (prot & PROT_EXEC) != 0 {
                let processName = getProcessName(process: process)
                let reason = "Executable memory mapping (PROT_EXEC) detected in untrusted process."
                triggerAlert(pid: pid, processName: processName, reason: reason)
            }
            
        case ES_EVENT_TYPE_NOTIFY_EXEC:
            // Check process execution
            let processName = getProcessName(process: process)
            let reason = "Execution of untrusted process."
            triggerAlert(pid: pid, processName: processName, reason: reason)
            
        default:
            break
        }
    }
    
    private func isTrustedProcess(process: es_process_t) -> Bool {
        // 1. Trust Apple platform binaries
        if process.is_platform_binary {
            return true
        }
        
        // 2. Trust processes based on Team ID
        if let teamId = stringFromToken(process.team_id) {
            if trustedTeams.contains(where: { $0.teamId == teamId }) {
                return true
            }
        }
        
        // 3. Trust our own processes
        let pid = Int32(process.audit_token.val.5)
        if pid == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        
        return false
    }
    
    private func triggerAlert(pid: Int32, processName: String, reason: String) {
        lock.lock()
        defer { lock.unlock() }
        
        // Debounce: Only alert once every 10 seconds per process
        if let lastTime = lastReportedTime[pid] {
            if Date().timeIntervalSince(lastTime) < 10.0 {
                return
            }
        }
        
        lastReportedTime[pid] = Date()
        
        print("🚨 THREAT DETECTED: \(processName) (PID \(pid)) - \(reason)")
        
        if let callback = onThreatDetected {
            DispatchQueue.global(qos: .userInitiated).async {
                callback(pid, processName, reason)
            }
        }
    }
    
    private func stringFromToken(_ token: es_string_token_t) -> String? {
        guard let data = token.data, token.length > 0 else { return nil }
        return data.withMemoryRebound(to: UInt8.self, capacity: token.length) { ptr in
            return String(decoding: UnsafeBufferPointer(start: ptr, count: token.length), as: UTF8.self)
        }
    }
    
    private func getProcessName(process: es_process_t) -> String {
        if let path = stringFromToken(process.executable.pointee.path) {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return "Unknown"
    }
    
    func reportTimingAnomaly(deltaMs: Double, maxAllowedMs: Double) {
        let reason = String(format: "Hardware/Software keystroke latency delta is %.1fms (Max allowed: %.1fms). An active keylogger or input-stream interceptor may be tampering with typing events.", deltaMs, maxAllowedMs)
        triggerAlert(pid: -1, processName: "Keyboard Input Stream", reason: reason)
    }
    
    func detectForeignTaps() -> Bool {
        return false
    }
}
