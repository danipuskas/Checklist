import MapKit
import UIKit

/// Apple Maps for the page: a picture of the map for Your places, the full-screen map, search, and picking a spot.
/// The page calls it through the "maps" message handler; each call is answered with a dictionary.
@MainActor
final class MapsBridge {

    static let shared = MapsBridge()
    /// The app's page, to show the full-screen maps over it
    weak var host: UIViewController?

    func handle(_ body: [String: Any]) async -> [String: Any] {
        switch body["op"] as? String ?? "" {
        case "snapshot": return await snapshot(body)
        case "search": return await search(body)
        case "show": return show(body)
        case "pick": return await pick(body)
        default: return ["error": "Unknown"]
        }
    }

    // MARK: - The picture of the map in Your places

    private func snapshot(_ b: [String: Any]) async -> [String: Any] {
        let w = Self.number(b["w"]) ?? 0, h = Self.number(b["h"]) ?? 0
        let pts = Self.coordinates(b["pts"])
        guard w > 10, h > 10, !pts.isEmpty else { return ["error": "Nothing to show"] }
        let size = CGSize(width: w, height: h)
        let dark = b["dark"] as? Bool ?? false
        let scale = host?.view.window?.windowScene?.screen.scale ?? 3
        let options = MKMapSnapshotter.Options()
        options.mapRect = Self.fit(pts, size: size, top: 44, bottom: 16, side: 22)
        options.size = size
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = dark ? .dark : .light
            traits.displayScale = scale
        }
        let snapshotter = MKMapSnapshotter(options: options)
        do {
            let shot = try await snapshotter.start()
            guard let jpeg = shot.image.jpegData(compressionQuality: 0.82) else { return ["error": "No picture"] }
            let pos = pts.map { c -> [Double] in
                let p = shot.point(for: c)
                return [Double(p.x), Double(p.y)]
            }
            return ["img": "data:image/jpeg;base64," + jpeg.base64EncodedString(), "pos": pos]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// The area that shows every pin, with room above them for the pins themselves (at least ~700 m across).
    static func fit(_ pts: [CLLocationCoordinate2D], size: CGSize, top: Double, bottom: Double, side: Double) -> MKMapRect {
        var r = MKMapRect.null
        for c in pts {
            let p = MKMapPoint(c)
            r = r.union(MKMapRect(x: p.x, y: p.y, width: 0.1, height: 0.1))
        }
        let least = MKMapPointsPerMeterAtLatitude(pts[0].latitude) * 700
        if r.size.width < least { r = r.insetBy(dx: -(least - r.size.width) / 2, dy: 0) }
        if r.size.height < least { r = r.insetBy(dx: 0, dy: -(least - r.size.height) / 2) }
        let w = Double(size.width), h = Double(size.height)
        let perPoint = max(r.size.width / max(w - 2 * side, 1), r.size.height / max(h - top - bottom, 1))
        let middle = top + (h - top - bottom) / 2
        return MKMapRect(x: r.midX - w / 2 * perPoint, y: r.midY - middle * perPoint, width: w * perPoint, height: h * perPoint)
    }

    // MARK: - Search: by name or address, or a kind of place near the hotel

    private static let kinds: [String: MKPointOfInterestCategory] = [
        "cafe": .cafe, "restaurant": .restaurant, "market": .foodMarket, "pharmacy": .pharmacy,
        "atm": .atm, "gym": .fitnessCenter, "laundry": .laundry,
    ]

    private func search(_ b: [String: Any]) async -> [String: Any] {
        let q = (b["q"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = b["cat"] as? String ?? ""
        var near: CLLocationCoordinate2D?
        if let la = Self.number(b["lat"]), let lo = Self.number(b["lon"]) { near = CLLocationCoordinate2D(latitude: la, longitude: lo) }
        var found: [MKMapItem] = []
        if let c = near, let category = Self.kinds[kind] {
            for radius in [1500.0, 5000.0] where found.isEmpty {
                let req = MKLocalPointsOfInterestRequest(center: c, radius: radius)
                req.pointOfInterestFilter = MKPointOfInterestFilter(including: [category])
                found = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
            }
        } else if !q.isEmpty {
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = q
            req.resultTypes = [.pointOfInterest, .address]
            if let c = near { req.region = MKCoordinateRegion(center: c, latitudinalMeters: 30000, longitudinalMeters: 30000) }
            found = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
            if found.isEmpty && near != nil { // nothing nearby: anywhere
                let wide = MKLocalSearch.Request()
                wide.naturalLanguageQuery = q
                wide.resultTypes = [.pointOfInterest, .address]
                found = (try? await MKLocalSearch(request: wide).start())?.mapItems ?? []
            }
        }
        return ["items": found.prefix(25).map { Self.describe($0) }]
    }

    static func describe(_ m: MKMapItem) -> [String: Any] {
        let pm = m.placemark
        var d: [String: Any] = ["n": m.name ?? pm.name ?? "", "a": address(pm),
                                "lat": pm.coordinate.latitude, "lon": pm.coordinate.longitude]
        if let cat = m.pointOfInterestCategory {
            d["k"] = kind(of: cat)
            d["cat"] = label(of: cat)
        }
        if let phone = m.phoneNumber, !phone.isEmpty { d["ph"] = phone }
        if let url = m.url?.absoluteString { d["web"] = url }
        return d
    }

    /// "12 George St, The Rocks, Sydney"
    static func address(_ pm: CLPlacemark) -> String {
        let street = [pm.subThoroughfare, pm.thoroughfare].compactMap { $0 }.joined(separator: " ")
        var parts: [String] = []
        for p in [street, pm.subLocality ?? "", pm.locality ?? ""] where !p.isEmpty && !parts.contains(p) { parts.append(p) }
        return parts.joined(separator: ", ")
    }

    /// The page's kinds of places: eat, drink, coffee, walk, run, shop, see, other
    static func kind(of c: MKPointOfInterestCategory) -> String {
        switch c {
        case .restaurant, .bakery: return "eat"
        case .cafe: return "coffee"
        case .brewery, .winery, .nightlife: return "drink"
        case .park, .beach, .nationalPark: return "walk"
        case .store, .foodMarket: return "shop"
        case .museum, .theater, .movieTheater, .zoo, .aquarium, .amusementPark, .stadium: return "see"
        default: return "other"
        }
    }

    /// "Food Market" → "Supermarket", "Fitness Center" → "Gym", and the rest from Apple's name for it
    static func label(of c: MKPointOfInterestCategory) -> String {
        switch c {
        case .foodMarket: return "Supermarket"
        case .fitnessCenter: return "Gym"
        case .atm: return "ATM"
        case .evCharger: return "EV charger"
        default: break
        }
        let raw = c.rawValue.replacingOccurrences(of: "MKPOICategory", with: "")
        var out = ""
        for ch in raw {
            if ch.isUppercase && !out.isEmpty { out += " " + ch.lowercased() } else { out.append(ch) }
        }
        return out
    }

    // MARK: - The full-screen map and picking a spot

    private func show(_ b: [String: Any]) -> [String: Any] {
        guard let host = host else { return ["error": "No window"] }
        let vc = PlacesMapController(payload: b)
        vc.modalPresentationStyle = .fullScreen
        (host.presentedViewController ?? host).present(vc, animated: true)
        return ["ok": true]
    }

    private func pick(_ b: [String: Any]) async -> [String: Any] {
        guard let host = host, let la = Self.number(b["lat"]), let lo = Self.number(b["lon"]) else { return ["cancel": true] }
        let spot: CLLocationCoordinate2D? = await withCheckedContinuation { cont in
            let vc = PickSpotController(payload: b, start: CLLocationCoordinate2D(latitude: la, longitude: lo)) { cont.resume(returning: $0) }
            vc.modalPresentationStyle = .fullScreen
            (host.presentedViewController ?? host).present(vc, animated: true)
        }
        guard let c = spot else { return ["cancel": true] }
        var out: [String: Any] = ["lat": c.latitude, "lon": c.longitude]
        // what is there: the nearest place Apple Maps knows within ~40 m, else the street
        let req = MKLocalPointsOfInterestRequest(center: c, radius: 40)
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        func away(_ m: MKMapItem) -> CLLocationDistance {
            here.distance(from: CLLocation(latitude: m.placemark.coordinate.latitude, longitude: m.placemark.coordinate.longitude))
        }
        let items = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
        if let best = items.min(by: { away($0) < away($1) }) {
            let d = Self.describe(best)
            for key in ["n", "a", "k", "ph", "web"] { if let v = d[key] { out[key] = v } }
        } else if let pm = (try? await CLGeocoder().reverseGeocodeLocation(here))?.first {
            if let n = pm.name { out["n"] = n }
            out["a"] = Self.address(pm)
        }
        return out
    }

    // MARK: - Reading the page's values

    static func number(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }

    static func coordinates(_ v: Any?) -> [CLLocationCoordinate2D] {
        (v as? [[String: Any]] ?? []).compactMap { p in
            guard let la = number(p["lat"]), let lo = number(p["lon"]) else { return nil }
            let c = CLLocationCoordinate2D(latitude: la, longitude: lo)
            return CLLocationCoordinate2DIsValid(c) ? c : nil
        }
    }
}
