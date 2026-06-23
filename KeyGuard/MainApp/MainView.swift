import SwiftUI

struct TelemetryEvent: Identifiable {
    let id = UUID()
    let timestamp: Date
    let size: Int
    let signature: Data?
}

struct MainView: View {
    @ObservedObject var vaultClient: VaultClient
    @ObservedObject var trustScoreManager = TrustScoreManager.shared
    
    var body: some View {
        Group {
            if trustScoreManager.state == .enrollment || trustScoreManager.state == .calibration {
                EnrollmentView()
            } else {
                ZStack {
                    VStack(spacing: 20) {
            HeaderView()
            
            VStack {
                Text("Trust Score")
                    .font(.headline)
                
                Gauge(value: trustScoreManager.trustScore, in: 0...100) {
                    Text(String(format: "%.0f%%", trustScoreManager.trustScore))
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(trustScoreManager.trustScore > 80 ? .green : (trustScoreManager.trustScore > 40 ? .orange : .red))
                .scaleEffect(1.5)
                .padding()
                
                Text("State: \(trustScoreManager.state.rawValue)")
                    .font(.subheadline)
                    .foregroundColor(trustScoreManager.state == .lockout ? .red : .secondary)
            }
            .padding()
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.1), radius: 5, x: 0, y: 2)
            
            HStack(spacing: 15) {
                StatusCard(
                    title: "Agent Connection",
                    status: vaultClient.isAgentConnected ? "Connected" : "Disconnected",
                    isSuccess: vaultClient.isAgentConnected,
                    icon: vaultClient.isAgentConnected ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash"
                )
                
                StatusCard(
                    title: "Secure Enclave Vault",
                    status: vaultClient.secureEnclave.isVaultInitialized ? "Active" : "Inactive",
                    isSuccess: vaultClient.secureEnclave.isVaultInitialized,
                    icon: vaultClient.secureEnclave.isVaultInitialized ? "lock.shield.fill" : "lock.open"
                )
                
                StatusCard(
                    title: "Endpoint Security",
                    status: vaultClient.isEndpointSecurityActive ? "Active" : (vaultClient.endpointSecurityError ?? "Inactive"),
                    isSuccess: vaultClient.isEndpointSecurityActive,
                    icon: vaultClient.isEndpointSecurityActive ? "shield.fill" : "shield.slash.fill"
                )
            }
            .padding(.horizontal)
            
            if !vaultClient.secureEnclave.isVaultInitialized {
                Button(action: {
                    do {
                        try vaultClient.secureEnclave.initializeVault()
                    } catch {
                        print("Failed to initialize vault: \(error)")
                    }
                }) {
                    Label("Initialize Secure Enclave Vault", systemImage: "key.fill")
                        .padding()
                }
                .buttonStyle(.borderedProminent)
            }
            
            VStack(alignment: .leading) {
                Text("Recent Telemetry Batches")
                    .font(.headline)
                    .padding(.horizontal)
                
                List(vaultClient.telemetryEvents) { event in
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Batch Size: \(event.size) events")
                                .font(.subheadline)
                            Text(event.timestamp, style: .time)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        if let sig = event.signature {
                            Label("Signed by Secure Enclave", systemImage: "checkmark.seal.fill")
                                .foregroundColor(.green)
                                .font(.caption)
                                .help(sig.base64EncodedString())
                        } else {
                            Label("Unsigned", systemImage: "xmark.seal")
                                .foregroundColor(.red)
                                .font(.caption)
                        }
                    }
                }
                .frame(minHeight: 200)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .padding(.horizontal)
            }
        }
        .padding(.vertical)
        .frame(minWidth: 500, minHeight: 450)
        
                    if trustScoreManager.state == .lockout {
                        LockoutOverlayView()
                    }
                }
                .alert(item: $vaultClient.activeThreat) { threat in
                    Alert(
                        title: Text("Security Threat Detected"),
                        message: Text("Process '\(threat.processName)' (PID \(threat.pid)) triggered an Endpoint Security event:\n\n\(threat.reason)\n\nWould you like to terminate this process?"),
                        primaryButton: .destructive(Text("Terminate")) {
                            vaultClient.terminateProcess(pid: threat.pid)
                        },
                        secondaryButton: .cancel(Text("Dismiss"))
                    )
                }
            }
        }
    }
}

struct HeaderView: View {
    var body: some View {
        VStack {
            Image(systemName: "keyboard.badge.eye.fill")
                .resizable()
                .scaledToFit()
                .frame(height: 40)
                .foregroundColor(.accentColor)
            Text("KeyboardBIO Vault")
                .font(.title)
                .fontWeight(.bold)
        }
    }
}

struct StatusCard: View {
    let title: String
    let status: String
    let isSuccess: Bool
    let icon: String
    
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundColor(isSuccess ? .green : .orange)
            
            Text(title)
                .font(.headline)
            
            Text(status)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.1), radius: 5, x: 0, y: 2)
    }
}
