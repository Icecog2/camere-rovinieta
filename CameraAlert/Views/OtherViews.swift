import SwiftUI
import UIKit
import CoreLocation
import CameraCore

// MARK: - Jurnal

struct LogView: View {
    @EnvironmentObject var log: EventLog
    @State private var confirmClear = false

    var body: some View {
        List {
            Section {
                ShareLink(item: log.exportFile()) {
                    Label("Exportă jurnalul", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("Ultimele 500 de evenimente. Dacă vezi „fără locații” sau „s-a închis brusc”, aplicația a fost oprită de iOS pe drum.")
            }
            Section("Evenimente (cele mai noi sus)") {
                ForEach(log.entries.reversed()) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(EventLog.timeFormatter.string(from: e.date))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(e.text).font(.callout)
                    }
                }
            }
        }
        .navigationTitle("Jurnal")
        .toolbar {
            Button("Șterge") { confirmClear = true }
        }
        .confirmationDialog("Ștergi tot jurnalul?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Șterge jurnalul", role: .destructive) { log.clear() }
        }
    }
}

// MARK: - Camere vazute

struct SightingsView: View {
    @EnvironmentObject var store: SightingStore
    @State private var confirmClear = false

    var body: some View {
        List {
            Section {
                ShareLink(item: store.exportFile()) {
                    Label("Exportă ca JSON", systemImage: "square.and.arrow.up")
                }
                .disabled(store.items.isEmpty)
            } footer: {
                Text("Trimite fișierul (pe WhatsApp, e-mail sau în Fișiere) ca să corectăm coordonatele din cameras.json.")
            }
            Section("Salvate (\(store.items.count))") {
                ForEach(store.items.reversed()) { s in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(EventLog.timeFormatter.string(from: s.data)).font(.headline)
                        Text(String(format: "%.5f, %.5f (±%.0f m)", s.lat, s.lon, s.precizieM))
                            .font(.callout.monospacedDigit())
                        Text(details(s))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { idx in
                    // lista e afisata inversat
                    let n = store.items.count
                    store.remove(at: IndexSet(idx.map { n - 1 - $0 }))
                }
            }
        }
        .navigationTitle("Camere văzute")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            Button("Șterge tot") { confirmClear = true }.disabled(store.items.isEmpty)
        }
        .confirmationDialog("Ștergi toate camerele salvate? Exportă-le înainte.", isPresented: $confirmClear,
                            titleVisibility: .visible) {
            Button("Șterge tot", role: .destructive) { store.removeAll() }
        }
    }
}

private func details(_ s: Sighting) -> String {
    var parts: [String] = []
    if let v = s.vitezaKmh { parts.append(String(format: "%.0f km/h", v)) }
    parts.append(TravelDirection(rawValue: s.sens)?.label ?? "sens necunoscut")
    if let km = s.routeKm {
        parts.append(String(format: "km %.1f pe traseu", km))
    } else {
        parts.append("în afara traseului")
    }
    return parts.joined(separator: " · ")
}

// MARK: - Setari

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(AppModel.Keys.voiceConfirm) private var voiceConfirm = true
    @AppStorage(AppModel.Keys.keepScreenOn) private var keepScreenOn = false
    @AppStorage(AppModel.Keys.cameraListURL) private var customURL = ""
    @State private var pending = 0
    @State private var refreshing = false

    var body: some View {
        Form {
            Section("Voce") {
                Toggle("Confirmare cu vocea („am înțeles”, „ok”, „gata”)", isOn: $voiceConfirm)
                info("Voce în română", model.voice.hasRomanianVoice ? "da" : "NU (instalează din Setări › Accesibilitate › Conținut vorbit › Voci)")
                info("Recunoaștere în română", model.voice.hasRomanianRecognizer
                     ? (model.voice.recognizerOnDevice ? "da, pe telefon" : "da, prin internet")
                     : "NU există pe telefonul ăsta")
                info("Microfon", model.voice.micAuthorized ? "permis" : "nepermis")
                info("Recunoaștere vocală", model.voice.speechAuthorized ? "permisă" : "nepermisă")
                info("Ascultare în fundal (ultima)", model.voice.lastBackgroundListen ?? "încă nu s-a încercat")
                Button("Probă voce + ascultare") {
                    model.voice.speak("Probă. Spune am înțeles.", listen: true) {
                        model.voice.say("Confirmat")
                    }
                }
                Button("Cere permisiunile pentru voce") {
                    model.voice.requestPermissions { _ in }
                }
            }

            Section("Notificări") {
                info("Permise", model.notificationsAllowed ? "da" : "NU")
                info("Programate acum", "\(pending) (limita iOS: 64)")
                Button("Notificare de probă peste 10 secunde") { model.notifications.postTest() }
                Text("Blochează telefonul după ce apeși și verifică butonul „Am înțeles” de pe ecranul blocat.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Locație") {
                info("Permisiune", model.locationAuth.text)
                Button("Cere permisiunea „Întotdeauna”") { model.location.requestPermission() }
                Button("Deschide Setările iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }

            Section("Ecran") {
                Toggle("Ține ecranul aprins cât e aplicația deschisă", isOn: $keepScreenOn)
            }

            Section {
                info("Versiune", "\(model.cameraVersion) · \(model.cameraSource)")
                TextField("https://raw.githubusercontent.com/…/main/cameras.json", text: $customURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.caption)
                Button(refreshing ? "Verific…" : "Verifică acum dacă e o listă nouă") {
                    refreshing = true
                    Task {
                        await model.refreshCameras()
                        await MainActor.run { refreshing = false }
                    }
                }
                .disabled(refreshing)
            } header: {
                Text("Lista de camere")
            } footer: {
                Text("Lasă adresa goală ca să folosești repo-ul din care a fost construită aplicația: \(Bundle.main.object(forInfoDictionaryKey: "CameraListURL") as? String ?? "-")")
            }

            Section("Despre") {
                info("Traseu", String(format: "%.1f km, Dej → Jilava", model.route.lengthKm))
                info("Aplicația", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")
            }
        }
        .navigationTitle("Setări")
        .onAppear {
            model.refreshPermissions()
            model.notifications.pendingCount { pending = $0 }
        }
    }

    private func info(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k)
            Spacer()
            Text(v).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Mod de test

struct TestModeView: View {
    @EnvironmentObject var model: AppModel
    @State private var mode: TestMode = .dusIntors

    var body: some View {
        List {
            Section {
                Picker("Sens", selection: $mode) {
                    ForEach(TestMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading) {
                    Text(String(format: "Viteză: %.1f km pe secundă", model.testSpeedKmPerSec))
                    Slider(value: $model.testSpeedKmPerSec, in: 0.2...5, step: 0.2)
                }
                Toggle("Oprește la fiecare alertă până confirm", isOn: $model.testPauseOnAlert)
                if model.testRunning {
                    Button(role: .destructive) { model.stopTest() } label: {
                        Label("Oprește testul", systemImage: "stop.fill").font(.title3.bold())
                    }
                } else {
                    Button { model.startTest(mode) } label: {
                        Label("Pornește testul", systemImage: "play.fill").font(.title3.bold())
                    }
                }
            } footer: {
                Text("Simulează cursa pe traseu (camion la 90 km/h, timpul accelerat). Alertele reale de pe GPS sunt oprite cât merge testul. Notificările de test au [TEST] în titlu.")
            }

            if model.testRunning || !model.testLog.isEmpty {
                Section("Acum") {
                    HStack {
                        Text(String(format: "km %.1f", model.testKm)).font(.title2.bold().monospacedDigit())
                        Spacer()
                        Text(model.status.direction?.label ?? "sens necunoscut")
                    }
                    if let n = model.status.nextCamera {
                        Text(String(format: "Următoarea: %@ în %.1f km", n.name, n.distanceKm))
                    }
                }
                Section("Ce s-a întâmplat") {
                    ForEach(Array(model.testLog.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line).font(.callout)
                    }
                }
            }

            ForEach(TravelDirection.allCases, id: \.self) { d in
                Section("Grupuri \(d.label)") {
                    ForEach(model.groups(d)) { g in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.cameras.map(\.camera.nume).joined(separator: ", ")).font(.callout.bold())
                            Text(String(format: "camere la km %@ · alertă la km %.1f · după la km %.1f",
                                        g.cameras.map { String(format: "%.1f", $0.routeKm) }.joined(separator: ", "),
                                        g.first.routeKm - d.sign * model.engine.config.beforeKm,
                                        g.last.routeKm + d.sign * model.engine.config.afterKm))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Mod de test")
    }
}
