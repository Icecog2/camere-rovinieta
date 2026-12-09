import SwiftUI
import UIKit
import CoreLocation
import CameraCore

struct MainView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var sightings: SightingStore
    @State private var showTest = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Text("Camere Rovinietă")
                        .font(.largeTitle.bold())
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration: 1.5) { showTest = true }

                    if model.testRunning {
                        Text("MOD DE TEST PORNIT")
                            .font(.headline)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Color.orange, in: Capsule())
                            .onTapGesture { showTest = true }
                    }

                    statusCard
                    nextCameraCard

                    Toggle(isOn: $model.alertsEnabled) {
                        Text(model.alertsEnabled ? "Alerte PORNITE" : "Alerte OPRITE")
                            .font(.title2.bold())
                            .foregroundStyle(model.alertsEnabled ? Color.green : Color.red)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))

                    Button {
                        model.reportSighting()
                    } label: {
                        Label("Am văzut o cameră", systemImage: "camera.viewfinder")
                            .font(.title.bold())
                            .frame(maxWidth: .infinity, minHeight: 110)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)

                    if let m = model.sightingMessage {
                        Text(m).font(.callout).foregroundStyle(.secondary)
                    }

                    warnings

                    VStack(spacing: 0) {
                        NavigationLink { SightingsView() } label: {
                            row("Camere văzute", "\(sightings.items.count)", "mappin.and.ellipse")
                        }
                        Divider()
                        NavigationLink { LogView() } label: { row("Jurnal", nil, "list.bullet.rectangle") }
                        Divider()
                        NavigationLink { SettingsView() } label: { row("Setări", nil, "gearshape") }
                    }
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))

                    Text("Lista de camere: versiunea \(model.cameraVersion) · \(model.cameraSource)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Ține apăsat pe titlu pentru modul de test")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding()
            }
            .navigationDestination(isPresented: $showTest) { TestModeView() }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func row(_ title: String, _ value: String?, _ icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon).font(.title3)
            Spacer()
            if let value { Text(value).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding()
        .foregroundStyle(.primary)
    }

    private var directionText: String {
        if !model.status.hasFix { return "Aștept GPS…" }
        if !model.status.onRoute { return "În afara traseului" }
        return model.status.direction?.label.capitalizedFirst ?? "Sens necunoscut"
    }

    private var statusCard: some View {
        VStack(spacing: 6) {
            Text(directionText)
                .font(.system(size: 34, weight: .heavy))
                .foregroundStyle(model.status.onRoute ? Color.primary : Color.orange)
                .minimumScaleFactor(0.6)
            HStack(spacing: 12) {
                if let km = model.status.routeKm {
                    Text(String(format: "km %.1f din %.0f", km, model.route.lengthKm))
                } else if let off = model.status.offsetM, model.status.hasFix {
                    Text(String(format: "%.1f km de traseu", off / 1000))
                }
                if let fix = model.lastFix, fix.speed >= 0, !model.testRunning {
                    Text(String(format: "%.0f km/h", fix.speed * 3.6))
                }
                if model.status.parked { Text("Pauză (parcat)").foregroundStyle(.orange) }
            }
            .font(.headline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var nextCameraCard: some View {
        VStack(spacing: 4) {
            Text(model.status.onRoute ? "Următoarea cameră" : "Cea mai apropiată cameră (linie dreaptă)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let n = model.status.nextCamera {
                Text(n.name).font(.title2.bold()).multilineTextAlignment(.center)
                Text(String(format: "%.1f km", n.distanceKm))
                    .font(.system(size: 48, weight: .heavy))
                    .monospacedDigit()
            } else {
                Text(model.status.direction == nil ? "—" : "Nicio cameră înainte").font(.title2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private var warnings: some View {
        let loc = model.locationAuth
        if loc == .denied || loc == .restricted {
            warning("Locația e refuzată. Deschide Setări și permite locația „Întotdeauna”.")
        } else if loc == .authorizedWhenInUse {
            warning("Locația e doar „Când folosesc aplicația”. Pentru siguranță pune „Întotdeauna” în Setări.")
        }
        if !model.notificationsAllowed {
            warning("Notificările sunt oprite. Fără ele nu primești alerte cu ecranul blocat.")
        }
    }

    private func warning(_ text: String) -> some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
        }
        .foregroundStyle(.primary)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
