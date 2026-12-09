import SwiftUI
import CameraCore

/// Ecranul mare: rosu inainte de camere, verde dupa. Butonul „Am înțeles” ocupa jumatate de ecran.
struct AlertOverlay: View {
    @EnvironmentObject var model: AppModel
    let alert: ActiveAlert

    private var isBefore: Bool { alert.kind == .before }
    private var color: Color { isBefore ? Color(red: 0.80, green: 0.05, blue: 0.05) : Color(red: 0.0, green: 0.50, blue: 0.18) }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Text(isBefore ? "ATENȚIE" : "AI TRECUT")
                        .font(.system(size: 44, weight: .black))
                    Text(subtitle)
                        .font(.title2.bold())
                    Text(alert.cameraName)
                        .font(.system(size: 32, weight: .bold))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .lineLimit(2)
                    if isBefore, let d = alert.distanceKm {
                        Text(String(format: "%.1f km", d))
                            .font(.system(size: 72, weight: .heavy))
                            .monospacedDigit()
                            .minimumScaleFactor(0.5)
                    }
                    HStack(spacing: 16) {
                        if alert.repeatsDone > 0 {
                            Text("Repetarea \(alert.repeatsDone) din \(model.engine.config.maxRepeats)")
                        }
                        if model.listening {
                            Label("Ascult: „am înțeles”, „ok”, „gata”", systemImage: "mic.fill")
                        }
                    }
                    .font(.callout.bold())
                    .opacity(0.9)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Button {
                    model.confirm(alertId: alert.id, source: "buton")
                } label: {
                    Text("Am înțeles")
                        .font(.system(size: 52, weight: .black))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(height: geo.size.height / 2)
                .background(Color.white.opacity(0.22))
            }
            .foregroundStyle(.white)
            .background(color)
        }
        .ignoresSafeArea()
    }

    private var subtitle: String {
        if alert.offRoute { return "Cameră în apropiere (în afara traseului)" }
        if isBefore {
            return alert.cameraCount > 1 ? "\(alert.cameraCount) camere, prima:" : "Cameră rovinietă"
        }
        return alert.cameraCount > 1 ? "de cele \(alert.cameraCount) camere, ultima:" : "de camera"
    }
}
