import Foundation
import CoreLocation

/// Localizarea in fundal. Foloseste trei surse, ca sa nu moara pe drum:
/// CLLocationManager (clasic), CLLocationUpdate.liveUpdates (iOS 17) si
/// schimbarile semnificative de locatie (plasa de siguranta, poate trezi aplicatia).
final class LocationService: NSObject, CLLocationManagerDelegate {
    var onLocation: ((CLLocation, String) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var log: (String) -> Void = { _ in }

    private let manager = CLLocationManager()
    private var backgroundSession: CLBackgroundActivitySession?
    private var liveTask: Task<Void, Never>?
    private var oneShot: ((CLLocation?) -> Void)?
    private(set) var running = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }
    var lastKnown: CLLocation? { manager.location }

    /// Cere „Când folosesc aplicația”, apoi „Întotdeauna”.
    func requestPermission() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: manager.requestAlwaysAuthorization()
        default: break
        }
    }

    func start() {
        guard !running else { return }
        running = true
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        if CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
        backgroundSession = CLBackgroundActivitySession()
        liveTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.automotiveNavigation) {
                    if Task.isCancelled { break }
                    if let loc = update.location {
                        DispatchQueue.main.async { self?.onLocation?(loc, "live") }
                    }
                }
            } catch {
                DispatchQueue.main.async { self?.log("liveUpdates s-a oprit: \(error.localizedDescription)") }
            }
        }
        log("Localizarea a pornit (fundal: da, sesiune de fundal iOS 17: da)")
    }

    func stop() {
        guard running else { return }
        running = false
        liveTask?.cancel()
        liveTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.allowsBackgroundLocationUpdates = false
        log("Localizarea s-a oprit")
    }

    /// O singura pozitie (pentru „Am vazut o camera” cand alertele sunt oprite).
    func requestOneShot(_ done: @escaping (CLLocation?) -> Void) {
        if let l = manager.location, -l.timestamp.timeIntervalSinceNow < 10 {
            done(l)
            return
        }
        oneShot = done
        manager.requestLocation()
    }

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let cb = oneShot, let l = locations.last {
            oneShot = nil
            cb(l)
        }
        guard running else { return }
        for l in locations { onLocation?(l, "manager") }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let cb = oneShot {
            oneShot = nil
            cb(nil)
        }
        if (error as? CLError)?.code != .locationUnknown {
            log("Eroare localizare: \(error.localizedDescription)")
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        onAuthorizationChange?(s)
        if s == .authorizedWhenInUse {
            // a doua treapta: „Întotdeauna”
            manager.requestAlwaysAuthorization()
        }
    }

    func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        log("⚠️ iOS a pus localizarea pe pauză")
    }

    func locationManagerDidResumeLocationUpdates(_ manager: CLLocationManager) {
        log("Localizarea a reluat")
    }
}

extension CLAuthorizationStatus {
    var text: String {
        switch self {
        case .notDetermined: return "neîntrebat"
        case .restricted: return "restricționat"
        case .denied: return "refuzat"
        case .authorizedAlways: return "Întotdeauna"
        case .authorizedWhenInUse: return "Doar când folosesc aplicația"
        @unknown default: return "necunoscut"
        }
    }
}
