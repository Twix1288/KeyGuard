import Foundation
import Combine

enum AuthenticationState: String {
    case enrollment = "ENROLLMENT"
    case calibration = "CALIBRATION"
    case monitoring = "MONITORING"
    case lockout = "LOCKOUT"
}

class TrustScoreManager: ObservableObject {
    static let shared = TrustScoreManager()
    
    @Published var trustScore: Double = 100.0
    @Published var state: AuthenticationState = .enrollment
    @Published var calibrationProgress: Double = 0.0
    
    private var cancellables = Set<AnyCancellable>()
    
    private init() {
        BiometricEngine.shared.calibrationProgressPublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$calibrationProgress)
    }
    
    private let decayFactor = 0.95 
    
    func updateScore(anomalyScore: Double) {
        guard state != .lockout else { return }
        
        DispatchQueue.main.async {
            let newScore = (self.trustScore * self.decayFactor) + ((anomalyScore * 100.0) * (1.0 - self.decayFactor))
            self.trustScore = min(100.0, max(0.0, newScore))
            
            if self.trustScore < 40.0 {
                self.triggerLockout()
            } else if self.trustScore > 80.0 {
                self.state = .monitoring
            }
        }
    }
    
    func triggerLockout() {
        self.state = .lockout
        self.trustScore = 0.0
        print("🚨 BIOMETRIC LOCKOUT TRIGGERED")
    }
}
