import Foundation
import SwiftUI
import CoreLocation
import UIKit
import CameraCore

enum TestMode: String, CaseIterable, Identifiable {
    case spreBucuresti = "Spre București"
    case spreCluj = "Spre Cluj"
    case dusIntors = "Dus-întors"
    var id: String { rawValue }
}

/// Leaga totul: GPS -> logica (AlertEngine) -> notificari, voce, ecrane.
/// Toate metodele se cheama pe firul principal.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // Starea afisata
    @Published var status = EngineStatus()
    @Published var active: ActiveAlert?
    @Published var listening = false
    @Published var lastFix: CLLocation?
    @Published var cameraVersion = 0
    @Published var cameraSource = ""
    @Published var locationAuth: CLAuthorizationStatus = .notDetermined
    @Published var notificationsAllowed = true
    @Published var sightingMessage: String?
    @Published var alertsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(alertsEnabled, forKey: Keys.alertsEnabled)
            applyEnabled()
        }
    }

    // Modul de test
    @Published var testRunning = false
    @Published var testKm: Double = 0
    @Published var testLog: [String] = []
    @Published var testSpeedKmPerSec: Double = 1
    @Published var testPauseOnAlert = true

    enum Keys {
        static let alertsEnabled = "alertsEnabled"
        static let voiceConfirm = "voiceConfirm"
        static let keepScreenOn = "keepScreenOn"
        static let cameraListURL = "cameraListURL"
        static let running = "sessionRunning"
    }

    let log = EventLog.shared
    let notifications = NotificationManager()
    let voice = VoiceService()
    let location = LocationService()
    let cameraStore: CameraStore
    let sightings = SightingStore()
    let route: RoutePolyline
    private(set) var engine: AlertEngine

    private var testEngine: AlertEngine?
    private var testTimer: Timer?
    private var testSimDate = Date()
    private var testPlan: [(from: Double, to: Double)] = []

    private var started = false
    private var timer: Timer?
    private var lastProcessed: Date?
    private var lastFixDate: Date?
    private var lastLocationLog = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    var voiceConfirmEnabled: Bool {
        UserDefaults.standard.object(forKey: Keys.voiceConfirm) as? Bool ?? true
    }

    private var currentEngine: AlertEngine { testEngine ?? engine }

    private init() {
        let routeURL = Bundle.main.url(forResource: "route", withExtension: "json")!
        // swiftlint:disable:next force_try
        let file = try! RouteFile.decode(Data(contentsOf: routeURL))
        let r = RoutePolyline(file: file)
        let store = CameraStore()
        route = r
        cameraStore = store
        engine = AlertEngine(route: r, cameras: store.list.camere)
        alertsEnabled = UserDefaults.standard.object(forKey: Keys.alertsEnabled) as? Bool ?? true
    }

    // MARK: - Pornire

    func start() {
        guard !started else { return }
        started = true
        let d = UserDefaults.standard
        if d.bool(forKey: Keys.running) {
            log.add("⚠️ Data trecută aplicația s-a închis brusc (oprită de iOS, închisă din comutator sau blocată)")
        }
        d.set(true, forKey: Keys.running)
        log.add("Aplicația a pornit · traseu \(String(format: "%.1f", route.lengthKm)) km · \(cameraStore.list.camere.count) camere (v\(cameraStore.list.versiune))")

        notifications.setup()
        notifications.onConfirm = { [weak self] id in self?.confirm(alertId: id, source: "notificare") }
        notifications.removeAll()

        voice.log = { [weak self] in self?.log.add($0) }
        voice.onListeningChanged = { [weak self] v in self?.listening = v }

        location.log = { [weak self] in self?.log.add($0) }
        location.onLocation = { [weak self] loc, src in self?.handle(location: loc, source: src) }
        location.onAuthorizationChange = { [weak self] s in
            guard let self else { return }
            if self.locationAuth != s { self.log.add("Permisiune locație: \(s.text)") }
            self.locationAuth = s
        }
        locationAuth = location.authorization

        cameraVersion = cameraStore.list.versiune
        cameraSource = cameraStore.source

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log.add("Aplicația a trecut în fundal")
            self?.log.save()
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log.add("Aplicația a revenit pe ecran")
            self?.refreshPermissions()
        })
        observers.append(nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log.add("Aplicația se închide")
            UserDefaults.standard.set(false, forKey: Keys.running)
            self?.log.save()
        })
        observers.append(nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log.add("⚠️ Avertisment de memorie de la iOS")
        })

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.secondTick()
        }

        Task { await self.refreshCameras() }
        if alertsEnabled { enableFlow() }
        refreshPermissions()
    }

    func refreshPermissions() {
        locationAuth = location.authorization
        notifications.checkAuthorization { [weak self] ok in self?.notificationsAllowed = ok }
    }

    private func enableFlow() {
        engine.enabled = true
        notifications.requestAuthorization { [weak self] ok in
            self?.notificationsAllowed = ok
            if !ok { self?.log.add("⚠️ Notificările nu sunt permise") }
        }
        location.requestPermission()
        if voiceConfirmEnabled && !(voice.speechAuthorized && voice.micAuthorized) {
            voice.requestPermissions { [weak self] ok in
                self?.log.add(ok ? "Permisiuni microfon și recunoaștere vocală: da"
                                 : "⚠️ Fără microfon/recunoaștere vocală: confirmarea merge doar cu butonul")
            }
        }
        location.start()
    }

    private func applyEnabled() {
        if alertsEnabled {
            log.add("Alerte PORNITE")
            enableFlow()
        } else {
            log.add("Alerte OPRITE")
            process(engine.disable(), from: engine)
            location.stop()
            status = engine.status
        }
    }

    // MARK: - Locatie

    private func handle(location loc: CLLocation, source: String) {
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 200 else { return }
        if let last = lastProcessed, loc.timestamp.timeIntervalSince(last) < 0.5 { return }
        lastProcessed = loc.timestamp

        let now = Date()
        if let prev = lastFixDate {
            let gap = loc.timestamp.timeIntervalSince(prev)
            if gap > 90 {
                log.add("⚠️ \(Int(gap)) s fără locații (aplicația a fost probabil suspendată sau fără GPS)")
            }
        }
        lastFixDate = loc.timestamp
        lastFix = loc
        let speed: Double? = loc.speed >= 0 ? loc.speed * 3.6 : nil
        if now.timeIntervalSince(lastLocationLog) >= 60 {
            lastLocationLog = now
            let km = engine.status.routeKm.map { String(format: " · km %.1f", $0) } ?? " · în afara traseului"
            log.add(String(format: "Locație %.5f, %.5f ±%.0f m · %.0f km/h", loc.coordinate.latitude,
                           loc.coordinate.longitude, loc.horizontalAccuracy, speed ?? -1) + km + " (\(source))")
        }

        guard !testRunning, alertsEnabled else { return }
        let p = GeoPoint(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
        process(engine.update(location: p, speedKmh: speed, at: now), from: engine)
        process(engine.tick(now: now), from: engine)
        status = engine.status
    }

    private func secondTick() {
        guard !testRunning else { return }
        process(engine.tick(now: Date()), from: engine)
    }

    // MARK: - Evenimente din logica

    private func process(_ events: [EngineEvent], from source: AlertEngine) {
        let isTest = source !== engine
        for e in events {
            switch e {
            case .fire(let a):
                log.add("\(isTest ? "[TEST] " : "")ALERTĂ \(a.kind == .before ? "înainte" : "după"): \(a.text)")
                notifications.post(a, repeats: source.config.maxRepeats, interval: source.config.repeatInterval, test: isTest)
                announce(a, text: a.text)
            case .repeatDue(let a, let n):
                log.add("\(isTest ? "[TEST] " : "")Repetarea \(n): \(a.currentText)")
                announce(a, text: a.currentText)
            case .cancel(let a, let reason):
                log.add("\(isTest ? "[TEST] " : "")Alertă oprită (\(reason.rawValue)): \(a.text)")
                notifications.remove(alertId: a.id, includingDelivered: reason != .expired)
                voice.stopListening()
            case .confirmed(let a):
                log.add("\(isTest ? "[TEST] " : "")Confirmat: \(a.text)")
                notifications.remove(alertId: a.id)
                voice.stopListening()
            case .log(let s):
                log.add((isTest ? "[TEST] " : "") + s)
            }
        }
        if source === currentEngine {
            active = source.active
        }
    }

    private func announce(_ a: ActiveAlert, text: String) {
        let id = a.id
        voice.speak(text, listen: voiceConfirmEnabled) { [weak self] in
            self?.confirm(alertId: id, source: "voce")
        }
    }

    /// „Am înțeles”: din butonul de pe ecran, din notificare sau cu vocea.
    func confirm(alertId: String?, source: String) {
        let eng = currentEngine
        let events = eng.confirm(alertId: alertId)
        if events.isEmpty, let id = alertId {
            notifications.remove(alertId: id)   // notificare veche
            return
        }
        log.add("Confirmare prin \(source)")
        if eng === testEngine {
            testLog.append(String(format: "km %.1f ✅ confirmat prin %@", testKm, source))
        }
        process(events, from: eng)
        if source == "voce" {
            voice.say("Confirmat")
        } else {
            voice.stopSpeaking()
        }
    }

    // MARK: - Lista de camere

    func refreshCameras() async {
        do {
            let result = try await cameraStore.refresh()
            await MainActor.run {
                switch result {
                case .updated(let v):
                    self.log.add("Lista de camere actualizată de pe GitHub: versiunea \(v)")
                    self.rebuildEngine()
                case .upToDate(let v):
                    self.log.add("Lista de camere e la zi (versiunea \(v))")
                }
                self.cameraVersion = self.cameraStore.list.versiune
                self.cameraSource = self.cameraStore.source
            }
        } catch {
            await MainActor.run {
                self.log.add("Lista de camere nu s-a descărcat (\(error.localizedDescription)); folosesc lista \(self.cameraStore.source)")
            }
        }
    }

    private func rebuildEngine() {
        if let a = engine.active { notifications.remove(alertId: a.id) }
        engine = AlertEngine(route: route, cameras: cameraStore.list.camere)
        engine.enabled = alertsEnabled
        active = testEngine?.active
        status = engine.status
    }

    // MARK: - Am vazut o camera

    func reportSighting() {
        let save: (CLLocation?) -> Void = { [weak self] loc in
            guard let self else { return }
            guard let loc else {
                self.sightingMessage = "Nu am locația GPS. Mai apasă o dată peste câteva secunde."
                return
            }
            let p = self.route.project(GeoPoint(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude))
            let s = Sighting(data: Date(), lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                             precizieM: loc.horizontalAccuracy,
                             vitezaKmh: loc.speed >= 0 ? (loc.speed * 3.6).rounded() : nil,
                             sens: self.status.direction?.rawValue ?? "necunoscut",
                             routeKm: p.distanceM <= 1500 ? (p.routeKm * 100).rounded() / 100 : nil,
                             distantaFataDeTraseuM: p.distanceM.rounded())
            self.sightings.add(s)
            let kmText = s.routeKm.map { String(format: "km %.1f pe traseu", $0) } ?? "în afara traseului"
            self.log.add(String(format: "Am văzut o cameră: %.5f, %.5f (%@)", s.lat, s.lon, kmText))
            self.sightingMessage = "Salvat (\(kmText), \(self.sightings.items.count) în total)"
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        if let l = lastFix, -l.timestamp.timeIntervalSinceNow < 10 {
            save(l)
        } else {
            sightingMessage = "Caut locația…"
            location.requestPermission()
            location.requestOneShot(save)
        }
    }

    // MARK: - Modul de test

    func startTest(_ mode: TestMode) {
        stopTest()
        let L = route.lengthKm
        switch mode {
        case .spreBucuresti: testPlan = [(0, L)]
        case .spreCluj: testPlan = [(L, 0)]
        case .dusIntors: testPlan = [(0, L), (L, 0)]
        }
        if let a = engine.active {
            // alerta reala ramane in logica, dar ascundem ecranul cat merge testul
            log.add("Testul pornește peste o alertă reală: \(a.text)")
        }
        let te = AlertEngine(route: route, cameras: cameraStore.list.camere)
        testEngine = te
        testRunning = true
        testKm = testPlan[0].from
        testSimDate = Date()
        testLog = ["Pornit: \(mode.rawValue), \(String(format: "%.1f", testSpeedKmPerSec)) km pe secundă"]
        log.add("[TEST] Pornit: \(mode.rawValue)")
        active = nil
        notifications.requestAuthorization { _ in }
        testTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.testStep()
        }
    }

    func stopTest() {
        testTimer?.invalidate()
        testTimer = nil
        if let te = testEngine {
            if let a = te.active { notifications.remove(alertId: a.id) }
            voice.stopListening()
            voice.stopSpeaking()
            testLog.append("Oprit la km \(String(format: "%.1f", testKm))")
            log.add("[TEST] Oprit")
        }
        testEngine = nil
        testRunning = false
        testPlan = []
        active = engine.active
        status = engine.status
    }

    private func testStep() {
        guard let te = testEngine else { return }
        let dt = 0.1
        if testPauseOnAlert && te.active != nil {
            // asteptam confirmarea; timpul curge normal, ca sa vina repetarile la minut
            testSimDate += dt
            record(te.tick(now: testSimDate), engine: te)
            return
        }
        guard let seg = testPlan.first else {
            testLog.append("Gata: cursa s-a terminat")
            stopTest()
            return
        }
        let dir: Double = seg.to >= seg.from ? 1 : -1
        let stepKm = testSpeedKmPerSec * dt
        testKm += dir * stepKm
        if (seg.to - testKm) * dir <= 0 {
            testKm = seg.to
            testPlan.removeFirst()
            if !testPlan.isEmpty { testLog.append("Întoarcere la km \(String(format: "%.1f", testKm))") }
        }
        // camion simulat la 90 km/h: timpul simulat = distanta / viteza
        testSimDate += stepKm / 90 * 3600
        let p = route.point(atKm: testKm)
        record(te.update(location: p, speedKmh: 90, at: testSimDate) + te.tick(now: testSimDate), engine: te)
        status = te.status
    }

    private func record(_ events: [EngineEvent], engine te: AlertEngine) {
        let km = String(format: "km %.1f", testKm)
        for e in events {
            switch e {
            case .fire(let a): testLog.append("\(km) \(a.kind == .before ? "🔴" : "🟢") \(a.text)")
            case .repeatDue(_, let n): testLog.append("\(km) 🔁 repetarea \(n)")
            case .cancel(_, let r): testLog.append("\(km) ✖️ oprită: \(r.rawValue)")
            case .confirmed: testLog.append("\(km) ✅ confirmat")
            case .log(let s): testLog.append("\(km) · \(s)")
            }
        }
        if testLog.count > 400 { testLog.removeFirst(testLog.count - 400) }
        process(events, from: te)
    }

    /// Grupurile calculate (pentru ecranul de test).
    func groups(_ d: TravelDirection) -> [CameraGroup] { engine.groupList(d) }
}
