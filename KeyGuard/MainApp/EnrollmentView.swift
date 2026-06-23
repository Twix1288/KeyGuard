import SwiftUI

struct EnrollmentView: View {
    @State private var phraseIndex = 0
    @State private var typedText = ""
    let phrases = [
        "the quick brown fox jumps over the lazy dog",
        "pack my box with five dozen liquor jugs",
        "how vexingly quick daft zebras jump"
    ]
    @ObservedObject var trustManager = TrustScoreManager.shared
    
    var body: some View {
        VStack(spacing: 20) {
            if trustManager.state == .enrollment {
                Text("Biometric Enrollment")
                    .font(.largeTitle)
                    .bold()
                
                Text("Type the following phrase naturally to capture your baseline:")
                    .foregroundColor(.secondary)
                
                if phraseIndex < phrases.count {
                    Text(phrases[phraseIndex])
                        .font(.title2)
                        .padding()
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(8)
                    
                    TextField("Type here...", text: $typedText)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .padding(.horizontal, 40)
                        .onChange(of: typedText) { newValue in
                            if newValue.lowercased() == phrases[phraseIndex].lowercased() {
                                typedText = ""
                                phraseIndex += 1
                                if phraseIndex == phrases.count {
                                    trustManager.state = .calibration
                                }
                            }
                        }
                    
                    ProgressView(value: Double(phraseIndex), total: Double(phrases.count))
                        .padding(.horizontal, 40)
                }
            } else if trustManager.state == .calibration {
                Text("Background Calibration ⏳")
                    .font(.title)
                    .foregroundColor(.orange)
                
                Text("Your baseline needs more data. Please continue typing normally in any other application (email, browser, chat).")
                    .multilineTextAlignment(.center)
                    .padding()
                
                Text("Waiting for ~200 more keystrokes...")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                ProgressView(value: trustManager.calibrationProgress, total: 1.0)
                    .padding(.horizontal, 40)
                    .animation(.easeInOut, value: trustManager.calibrationProgress)
            } else {
                Text("Enrollment Complete! 🎉")
                    .font(.title)
                    .foregroundColor(.green)
            }
        }
        .padding()
        .frame(minWidth: 500, minHeight: 400)
    }
}
