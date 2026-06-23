import SwiftUI

struct LockoutOverlayView: View {
    @ObservedObject var trustManager = TrustScoreManager.shared
    @State private var passkey = ""
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.9)
                .edgesIgnoringSafeArea(.all)
            
            VStack(spacing: 30) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 80))
                    .foregroundColor(.red)
                
                Text("BIOMETRIC LOCKOUT")
                    .font(.largeTitle)
                    .bold()
                    .foregroundColor(.white)
                
                Text("Unrecognized typing rhythm detected. Vault access suspended.")
                    .foregroundColor(.gray)
                
                SecureField("Enter passphrase to unlock...", text: $passkey)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .frame(width: 300)
                    .padding()
                
                Button("Verify & Unlock") {
                    // In a real app, verify the passkey properly
                    if passkey == "secret" {
                        trustManager.trustScore = 100.0
                        trustManager.state = .monitoring
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
    }
}
