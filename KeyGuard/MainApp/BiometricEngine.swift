import Foundation
import AppKit
import Combine

struct UserProfile: Codable {
    var means: [Double]
    var stds: [Double]
    var sampleCount: Int
    var maxAllowedDelta: Double
    var recentScores: [Double]?
    var isAdaptationFrozen: Bool?
    
    var safeRecentScores: [Double] {
        get { return recentScores ?? [] }
        set { recentScores = newValue }
    }
    
    var safeIsAdaptationFrozen: Bool {
        get { return isAdaptationFrozen ?? false }
        set { isAdaptationFrozen = newValue }
    }
}

class BiometricEngine {
    static let shared = BiometricEngine()
    let calibrationProgressPublisher = CurrentValueSubject<Double, Never>(0.0)
    
    private var telemetryWindow: [(type: Double, keycode: Int, timestamp: Double)] = []
    
    // Accumulate samples during enrollment
    private var enrollmentSamples: [[Double]] = []
    private let requiredEnrollmentSamples = 30
    private var latencyDeltas: [Double] = []
    
    // Storage Key (represents Keychain/Secure Enclave backed store)
    private let profileKey = "keyguard.user_profile"
    
    // Exponential Moving Average adaptation parameters (via UserDefaults for A/B testing)
    private var adaptationRate: Double {
        let val = UserDefaults.standard.double(forKey: "keyguard.adaptation_rate")
        return val == 0 ? 0.05 : val
    }
    
    private var similarityThreshold: Double {
        let val = UserDefaults.standard.double(forKey: "keyguard.similarity_threshold")
        if val != 0 { return val }
        return isProfileMaturing ? 0.60 : 0.80
    }
    
    private let minStdDev = 0.015 // 15ms floor to prevent extreme sensitivity or division by zero
    private let distanceThreshold = 2.5 // Mahalanobis distance scale factor
    
    // A profile is considered in a degraded-trust state until it gathers sufficient samples.
    var isProfileMaturing: Bool {
        guard let data = UserDefaults.standard.data(forKey: profileKey),
              let profile = try? JSONDecoder().decode(UserProfile.self, from: data) else { return true }
        return profile.sampleCount < 100
    }
    
    private init() {}
    
    func processLatencyDelta(_ delta: Double) {
        let state = TrustScoreManager.shared.state
        if state == .enrollment || state == .calibration {
            latencyDeltas.append(delta)
        }
    }
    
    func processTelemetryBatch(_ batch: [Double]) {
        var i = 0
        while i < batch.count {
            let type = batch[i]
            let keycode = Int(batch[i+1])
            let timestamp = batch[i+2]
            telemetryWindow.append((type, keycode, timestamp))
            i += 3
        }
        
        if telemetryWindow.count > 150 {
            telemetryWindow.removeFirst(telemetryWindow.count - 150)
        }
        
        extractFeatures()
    }
    
    private func extractFeatures() {
        var dwellTimes: [Double] = []
        var flightTimes: [Double] = []
        var deftFeatures: [Double] = []
        
        var lastKeyDownTime: Double? = nil
        var lastKeyDownCode: Int? = nil
        var pendingKeyDowns: [Int: Double] = [:] 
        
        for event in telemetryWindow {
            if event.type == 1.0 { 
                pendingKeyDowns[event.keycode] = event.timestamp
                
                if let lastTime = lastKeyDownTime, let lastCode = lastKeyDownCode {
                    let flight = event.timestamp - lastTime
                    if flight > 0 && flight < 1.0 {
                        flightTimes.append(flight)
                        
                        let distance = KeyboardMap.shared.getDistance(key1: lastCode, key2: event.keycode)
                        let deft = distance > 0 ? flight / distance : flight
                        deftFeatures.append(deft)
                    }
                }
                lastKeyDownTime = event.timestamp
                lastKeyDownCode = event.keycode
                
            } else if event.type == 0.0 { 
                if let downTime = pendingKeyDowns[event.keycode] {
                    let dwell = event.timestamp - downTime
                    if dwell > 0 && dwell < 1.0 {
                        dwellTimes.append(dwell)
                    }
                    pendingKeyDowns.removeValue(forKey: event.keycode)
                }
            }
        }
        
        if dwellTimes.count >= 20 {
            let combinedFeatures = Array(dwellTimes.prefix(20) + flightTimes.prefix(20) + deftFeatures.prefix(20))
            if combinedFeatures.count == 60 {
                let state = TrustScoreManager.shared.state
                if state == .enrollment || state == .calibration {
                    handleEnrollmentSample(combinedFeatures)
                } else if state == .monitoring {
                    handleMonitoringSample(combinedFeatures)
                }
            }
            
            telemetryWindow.removeFirst(telemetryWindow.count / 2)
        }
    }
    
    private func handleEnrollmentSample(_ sample: [Double]) {
        enrollmentSamples.append(sample)
        print("📈 Captured enrollment sample \(enrollmentSamples.count)/\(requiredEnrollmentSamples)")
        
        let progress = Double(enrollmentSamples.count) / Double(requiredEnrollmentSamples)
        calibrationProgressPublisher.send(progress)
        
        if enrollmentSamples.count >= requiredEnrollmentSamples {
            buildProfile()
        }
    }
    
    private func buildProfile() {
        // [BOOTSTRAP VULNERABILITY NOTE]
        // A newly enrolled profile (10 samples) is in a degraded-trust state.
        // It relies on thin data and will adapt aggressively until it reaches maturity (~100 samples).
        // The UI should surface `isProfileMaturing` to visually indicate this state.
        var means = [Double](repeating: 0.0, count: 60)
        var stds = [Double](repeating: 0.0, count: 60)
        
        for f in 0..<60 {
            var sum = 0.0
            var values: [Double] = []
            for s in 0..<enrollmentSamples.count {
                values.append(enrollmentSamples[s][f])
            }
            
            // Outlier rejection: 5th and 95th Percentile filtering
            values.sort()
            let lowerBound = Int(Double(values.count) * 0.05)
            let upperBound = Int(Double(values.count) * 0.95)
            let filteredValues = Array(values[lowerBound..<max(upperBound, lowerBound + 1)])
            
            for val in filteredValues {
                sum += val
            }
            let mean = sum / Double(filteredValues.count)
            means[f] = mean
            
            // Standard deviation
            var varianceSum = 0.0
            for val in filteredValues {
                varianceSum += pow(val - mean, 2)
            }
            let std = sqrt(varianceSum / Double(filteredValues.count))
            stds[f] = max(minStdDev, std)
        }
        
        // Calculate dynamic latency threshold (mean + 3σ)
        let latencyMean = latencyDeltas.reduce(0, +) / Double(max(1, latencyDeltas.count))
        let latencyVariance = latencyDeltas.reduce(0) { $0 + pow($1 - latencyMean, 2) } / Double(max(1, latencyDeltas.count))
        let latencyStd = sqrt(latencyVariance)
        var computedDelta = latencyMean + (3 * latencyStd)
        
        // Floor at 5ms to prevent hyper-sensitivity
        if computedDelta < 5_000_000 { computedDelta = 5_000_000 }
        
        print("⏱️ Calibrated Hardware/Software Latency Threshold: \(computedDelta / 1_000_000.0)ms")
        
        let profile = UserProfile(means: means, stds: stds, sampleCount: enrollmentSamples.count, maxAllowedDelta: computedDelta)
        
        // Save baseline profile
        if let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: profileKey)
            print("🔒 Saved statistical UserProfile containing \(means.count) features to Secure Store.")
            
            // Push threshold to Agent
            DispatchQueue.main.async {
                if let appDelegate = NSApplication.shared.delegate as? AppDelegate, let vault = appDelegate.vault {
                    vault.updateLatencyThreshold(nanoseconds: computedDelta)
                }
            }
        }
        
        enrollmentSamples.removeAll()
        latencyDeltas.removeAll()
        
        // Transition to monitoring
        DispatchQueue.main.async {
            TrustScoreManager.shared.state = .monitoring
            TrustScoreManager.shared.trustScore = 100.0
        }
    }
    
    private func handleMonitoringSample(_ sample: [Double]) {
        // [BOOTSTRAP VULNERABILITY NOTE]
        // Authentication decisions made when `profile.sampleCount < 100` have a higher EER.
        guard let data = UserDefaults.standard.data(forKey: profileKey),
              var profile = try? JSONDecoder().decode(UserProfile.self, from: data) else {
            print("⚠️ UserProfile not found. Reverting to enrollment.")
            DispatchQueue.main.async {
                TrustScoreManager.shared.state = .enrollment
            }
            return
        }
        
        // Hybrid Manhattan-Mahalanobis distance computation
        var totalDistance = 0.0
        for i in 0..<60 {
            let diff = abs(sample[i] - profile.means[i])
            totalDistance += diff / profile.stds[i]
        }
        let averageDistance = totalDistance / 60.0
        
        // Score calculation: exp(-avgDistance / threshold)
        let similarityScore = exp(-averageDistance / distanceThreshold)
        
        print(String(format: "📊 Biometric Match: Manhattan-Mahalanobis Distance = %.3f, Score = %.1f%%", averageDistance, similarityScore * 100.0))
        
        // Update trust score
        TrustScoreManager.shared.updateScore(anomalyScore: similarityScore)
        
        // Maintain recent scores for freeze logic
        var scores = profile.safeRecentScores
        scores.append(similarityScore)
        if scores.count > 20 {
            scores.removeFirst(scores.count - 20)
        }
        profile.safeRecentScores = scores
        
        var frozen = profile.safeIsAdaptationFrozen
        let anomalies = scores.filter { $0 < similarityThreshold }.count
        
        if frozen {
            // Self-healing: 3 consecutive high-confidence scores
            let lastThree = scores.suffix(3)
            if lastThree.count == 3 && lastThree.allSatisfy({ $0 > 0.90 }) {
                frozen = false
                print("❄️🔓 Adaptation un-frozen (self-healed).")
            }
        } else {
            // Freeze condition: 30% anomalies in window (>= 6 out of 20)
            if scores.count >= 20 && anomalies >= 6 {
                frozen = true
                print("❄️🔒 Adaptation frozen due to high anomaly rate.")
            }
        }
        profile.safeIsAdaptationFrozen = frozen
        
        // Online Adaptation: Adapt baseline only on verified positive hits within realistic band
        if !frozen && similarityScore > similarityThreshold && similarityScore < 0.98 {
            for i in 0..<60 {
                // Adapt mean
                profile.means[i] = (1.0 - adaptationRate) * profile.means[i] + adaptationRate * sample[i]
                
                // Adapt standard deviation
                let newStd = abs(sample[i] - profile.means[i])
                profile.stds[i] = (1.0 - adaptationRate) * profile.stds[i] + adaptationRate * max(minStdDev, newStd)
            }
            profile.sampleCount += 1
        }
        
        // Always save to persist recentScores and frozen state
        if let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: profileKey)
        }
    }
}
