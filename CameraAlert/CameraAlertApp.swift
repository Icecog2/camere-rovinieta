import SwiftUI
import UIKit

@main
struct CameraAlertApp: App {
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Delegatul notificarilor trebuie pus inainte sa se termine pornirea,
        // ca butonul „Am înțeles” sa mearga si cand iOS trezeste aplicatia.
        AppModel.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.sightings)
                .environmentObject(model.log)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(AppModel.Keys.keepScreenOn) private var keepScreenOn = false

    var body: some View {
        ZStack {
            MainView()
            if let a = model.active {
                AlertOverlay(alert: a)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.active?.id)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepScreenOn }
        .onChange(of: keepScreenOn) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
    }
}
