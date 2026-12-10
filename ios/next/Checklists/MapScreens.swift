import CoreLocation
import MapKit
import UIKit

/// One of the page's pins: the hotel ("H") or one of your places (numbered as in the list).
final class MapPin: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let index: Int
    let info: [String: Any]
    var title: String? { info["name"] as? String }
    var label: String { info["lbl"] as? String ?? "" }
    var color: UIColor { UIColor(hex: info["color"] as? String ?? "") ?? .systemTeal }
    var isHotel: Bool { info["hotel"] as? Bool ?? false }
    func text(_ key: String) -> String { info[key] as? String ?? "" }

    init(_ coordinate: CLLocationCoordinate2D, index: Int, info: [String: Any]) {
        self.coordinate = coordinate
        self.index = index
        self.info = info
    }
}

/// Small helpers for the round see-through buttons over the map (Liquid Glass on iOS 26).
@MainActor
enum MapChrome {
    static func button(title: String? = nil, symbol: String? = nil, action: @escaping () -> Void) -> UIButton {
        var c: UIButton.Configuration
        if #available(iOS 26.0, *) {
            c = .glass()
        } else {
            c = .filled()
            c.baseBackgroundColor = UIColor.systemBackground.withAlphaComponent(0.92)
            c.baseForegroundColor = .label
        }
        c.cornerStyle = .capsule
        if let s = symbol { c.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)) }
        if let t = title {
            c.title = t
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                var a = a
                a.font = .systemFont(ofSize: 17, weight: .semibold)
                return a
            }
        }
        c.contentInsets = NSDirectionalEdgeInsets(top: 11, leading: title == nil ? 11 : 18, bottom: 11, trailing: title == nil ? 11 : 18)
        let b = UIButton(configuration: c, primaryAction: UIAction { _ in action() })
        b.translatesAutoresizingMaskIntoConstraints = false
        b.layer.shadowColor = UIColor.black.cgColor
        b.layer.shadowOpacity = 0.12
        b.layer.shadowRadius = 8
        b.layer.shadowOffset = CGSize(width: 0, height: 3)
        return b
    }

    /// A capsule with a line of text, e.g. "Sydney · 4 places"
    static func caption(_ text: String, secondary: String) -> UIView {
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = 22
        blur.clipsToBounds = true
        let label = UILabel()
        let s = NSMutableAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.label])
        if !secondary.isEmpty {
            s.append(NSAttributedString(string: " · " + secondary, attributes: [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.secondaryLabel]))
        }
        label.attributedText = s
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -16),
            label.centerYAnchor.constraint(equalTo: blur.contentView.centerYAnchor),
            blur.heightAnchor.constraint(equalToConstant: 44),
        ])
        return blur
    }

    static func open(_ link: String) {
        guard !link.isEmpty, let url = URL(string: link) else { return }
        UIApplication.shared.open(url)
    }

    /// Your location on the map, once you've allowed it (asked the first time you tap the button)
    static func locate(_ map: MKMapView, _ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            map.showsUserLocation = true
            map.setUserTrackingMode(map.userTrackingMode == .follow ? .none : .follow, animated: true)
        default:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
    }
}

// MARK: - The full-screen map of the hotel and your places

final class PlacesMapController: UIViewController, MKMapViewDelegate, CLLocationManagerDelegate {

    private let payload: [String: Any]
    private let map = MKMapView()
    private var pins: [MapPin] = []
    private let card = PlaceCard()
    private let locator = CLLocationManager()
    private var from: CLLocationCoordinate2D?
    private var placed = false
    private var satellite = false
    private var askedForLocation = false

    init(payload: [String: Any]) {
        self.payload = payload
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = (payload["dark"] as? Bool ?? false) ? .dark : .light
        view.backgroundColor = .systemBackground
        if let f = payload["from"] as? [String: Any], let la = MapsBridge.number(f["lat"]), let lo = MapsBridge.number(f["lon"]) {
            from = CLLocationCoordinate2D(latitude: la, longitude: lo)
        }

        map.translatesAutoresizingMaskIntoConstraints = false
        map.delegate = self
        map.showsCompass = true
        map.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: "pin")
        view.addSubview(map)
        for (i, p) in (payload["pins"] as? [[String: Any]] ?? []).enumerated() {
            guard let la = MapsBridge.number(p["lat"]), let lo = MapsBridge.number(p["lon"]) else { continue }
            pins.append(MapPin(CLLocationCoordinate2D(latitude: la, longitude: lo), index: i, info: p))
        }
        map.addAnnotations(pins)

        locator.delegate = self
        if [.authorizedWhenInUse, .authorizedAlways].contains(locator.authorizationStatus) { map.showsUserLocation = true }

        let done = MapChrome.button(title: "Done") { [weak self] in self?.dismiss(animated: true) }
        let caption = MapChrome.caption(payload["title"] as? String ?? "Your places", secondary: payload["sub"] as? String ?? "")
        let style = MapChrome.button(symbol: "map") { [weak self] in self?.toggleLook() }
        let locate = MapChrome.button(symbol: "location") { [weak self] in
            guard let self = self else { return }
            if self.locator.authorizationStatus == .notDetermined { self.askedForLocation = true }
            MapChrome.locate(self.map, self.locator)
        }
        let side = UIStackView(arrangedSubviews: [style, locate])
        side.axis = .vertical
        side.spacing = 10
        side.translatesAutoresizingMaskIntoConstraints = false
        [done, caption, side].forEach { view.addSubview($0) }

        card.translatesAutoresizingMaskIntoConstraints = false
        card.isHidden = true
        card.onClose = { [weak self] in
            guard let self = self else { return }
            self.map.selectedAnnotations.forEach { self.map.deselectAnnotation($0, animated: true) }
        }
        view.addSubview(card)

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            map.topAnchor.constraint(equalTo: view.topAnchor),
            map.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            map.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            map.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            done.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            done.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            caption.centerYAnchor.constraint(equalTo: done.centerYAnchor),
            caption.centerXAnchor.constraint(equalTo: g.centerXAnchor),
            caption.leadingAnchor.constraint(greaterThanOrEqualTo: done.trailingAnchor, constant: 8),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: side.leadingAnchor, constant: -8),
            side.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            side.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        map.layoutMargins = UIEdgeInsets(top: 0, left: 8, bottom: 8, right: 66) // the compass, left of the buttons
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !placed, map.bounds.width > 0 else { return }
        placed = true
        let sel = MapsBridge.number(payload["sel"]).map { Int($0) } ?? -1
        showAll(roomForCard: sel >= 0 && sel < pins.count)
        if sel >= 0 && sel < pins.count {
            DispatchQueue.main.async { self.map.selectAnnotation(self.pins[sel], animated: true) }
        }
    }

    private func showAll(roomForCard: Bool) {
        guard !pins.isEmpty else { return }
        let rect = MapsBridge.fit(pins.map { $0.coordinate }, size: CGSize(width: 300, height: 300), top: 0, bottom: 0, side: 0)
        let pad = UIEdgeInsets(top: 130, left: 44, bottom: roomForCard ? 330 : 70, right: 44)
        map.setVisibleMapRect(rect, edgePadding: pad, animated: false)
    }

    private func toggleLook() {
        satellite.toggle()
        map.preferredConfiguration = satellite ? MKHybridMapConfiguration() : MKStandardMapConfiguration()
    }

    // iOS calls this when the map opens too: follow your location only right after you allowed it
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) {
            map.showsUserLocation = true
            if askedForLocation {
                askedForLocation = false
                map.setUserTrackingMode(.follow, animated: true)
            }
        }
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard let p = annotation as? MapPin else { return nil } // your location: the blue dot
        let v = mapView.dequeueReusableAnnotationView(withIdentifier: "pin", for: p)
        if let m = v as? MKMarkerAnnotationView {
            m.markerTintColor = p.color
            m.glyphText = p.label
            m.titleVisibility = .adaptive
            m.displayPriority = .required
            m.canShowCallout = false
        }
        return v
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        guard let p = view.annotation as? MapPin else { return }
        card.show(p, from: p.isHotel ? nil : from, openIn: payload["openIn"] as? String ?? "Open in Maps")
        if card.isHidden {
            card.isHidden = false
            card.transform = CGAffineTransform(translationX: 0, y: 340)
            UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0) { self.card.transform = .identity }
        }
    }

    func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
        DispatchQueue.main.async {
            guard self.map.selectedAnnotations.isEmpty, !self.card.isHidden else { return }
            UIView.animate(withDuration: 0.22, animations: { self.card.transform = CGAffineTransform(translationX: 0, y: 340) },
                           completion: { _ in
                               if self.map.selectedAnnotations.isEmpty { self.card.isHidden = true }
                               self.card.transform = .identity
                           })
        }
    }
}

// MARK: - The card for the pin you tap: walking time, call, website, your note, open in Maps

final class PlaceCard: UIView {

    var onClose: (() -> Void)?

    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let badge = UILabel()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let buttons = UIStackView()
    private let noteBox = UIStackView()
    private let noteLabel = UILabel()
    private let openButton = UIButton(type: .system)
    private var current = -1
    private var etas: [Int: TimeInterval] = [:]
    private var lookedUp: [Int: (phone: String, web: String)] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: -4)
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = 28
        blur.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        blur.clipsToBounds = true
        addSubview(blur)

        let grabber = UIView()
        grabber.backgroundColor = .tertiaryLabel
        grabber.layer.cornerRadius = 2.5
        grabber.translatesAutoresizingMaskIntoConstraints = false

        badge.textAlignment = .center
        badge.textColor = .white
        badge.font = .systemFont(ofSize: 17, weight: .heavy)
        badge.layer.cornerRadius = 20
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
        titleLabel.numberOfLines = 2
        subLabel.font = .systemFont(ofSize: 14)
        subLabel.textColor = .secondaryLabel
        subLabel.numberOfLines = 2
        let texts = UIStackView(arrangedSubviews: [titleLabel, subLabel])
        texts.axis = .vertical
        texts.spacing = 2
        var xc = UIButton.Configuration.plain()
        xc.image = UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26))
        xc.baseForegroundColor = .tertiaryLabel
        xc.contentInsets = .zero
        let close = UIButton(configuration: xc, primaryAction: UIAction { [weak self] _ in self?.onClose?() })
        close.setContentHuggingPriority(.required, for: .horizontal)
        let head = UIStackView(arrangedSubviews: [badge, texts, close])
        head.alignment = .top
        head.spacing = 12

        buttons.axis = .horizontal
        buttons.spacing = 8
        buttons.distribution = .fillEqually

        let noteTitle = UILabel()
        noteTitle.text = "Your note"
        noteTitle.font = .systemFont(ofSize: 13)
        noteTitle.textColor = .secondaryLabel
        noteLabel.font = .systemFont(ofSize: 15)
        noteLabel.numberOfLines = 3
        noteBox.axis = .vertical
        noteBox.spacing = 2
        noteBox.addArrangedSubview(noteTitle)
        noteBox.addArrangedSubview(noteLabel)
        noteBox.isLayoutMarginsRelativeArrangement = true
        noteBox.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        noteBox.backgroundColor = .secondarySystemGroupedBackground
        noteBox.layer.cornerRadius = 14

        var oc = UIButton.Configuration.gray()
        oc.cornerStyle = .large
        oc.image = UIImage(systemName: "arrow.up.right.square")
        oc.imagePlacement = .trailing
        oc.imagePadding = 8
        openButton.configuration = oc
        openButton.contentHorizontalAlignment = .fill

        let stack = UIStackView(arrangedSubviews: [head, buttons, noteBox, openButton])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(grabber)
        blur.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            grabber.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 8),
            grabber.centerXAnchor.constraint(equalTo: blur.contentView.centerXAnchor),
            grabber.widthAnchor.constraint(equalToConstant: 38),
            grabber.heightAnchor.constraint(equalToConstant: 5),
            badge.widthAnchor.constraint(equalToConstant: 40),
            badge.heightAnchor.constraint(equalToConstant: 40),
            stack.topAnchor.constraint(equalTo: grabber.bottomAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -18),
            stack.bottomAnchor.constraint(equalTo: blur.contentView.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            buttons.heightAnchor.constraint(equalToConstant: 58),
            openButton.heightAnchor.constraint(equalToConstant: 46),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ p: MapPin, from: CLLocationCoordinate2D?, openIn: String) {
        current = p.index
        badge.text = p.label
        badge.backgroundColor = p.color
        titleLabel.text = p.title
        let parts = p.isHotel ? [p.text("kind"), p.text("sub")] : [p.text("kind"), p.text("dist"), p.text("addr")]
        subLabel.text = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        let note = p.text("note")
        noteLabel.text = note
        noteBox.isHidden = note.isEmpty
        let go = p.text("go")
        openButton.configuration?.title = openIn
        openButton.isHidden = go.isEmpty
        openButton.addAction(UIAction(identifier: UIAction.Identifier("open")) { _ in MapChrome.open(go) }, for: .touchUpInside) // replaces the last one
        fillButtons(p, from: from)
        // the walking time from the hotel, and the phone and website when the page doesn't have them
        if let f = from, !p.text("dirW").isEmpty, etas[p.index] == nil {
            Task { @MainActor in
                let req = MKDirections.Request()
                req.source = MKMapItem(placemark: MKPlacemark(coordinate: f))
                req.destination = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
                req.transportType = .walking
                if let eta = try? await MKDirections(request: req).calculateETA() {
                    self.etas[p.index] = eta.expectedTravelTime
                    if self.current == p.index { self.fillButtons(p, from: f) }
                }
            }
        }
        if !p.isHotel && p.text("ph").isEmpty && p.text("web").isEmpty && lookedUp[p.index] == nil, let name = p.title, !name.isEmpty {
            lookedUp[p.index] = ("", "")
            Task { @MainActor in
                let req = MKLocalSearch.Request()
                req.naturalLanguageQuery = name
                req.resultTypes = .pointOfInterest
                req.region = MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 600, longitudinalMeters: 600)
                let here = CLLocation(latitude: p.coordinate.latitude, longitude: p.coordinate.longitude)
                let items = (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
                let close = items.first { m in
                    let c = m.placemark.coordinate
                    return here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) < 200
                }
                if let m = close {
                    self.lookedUp[p.index] = (m.phoneNumber ?? "", m.url?.absoluteString ?? "")
                    if self.current == p.index { self.fillButtons(p, from: from) }
                }
            }
        }
    }

    private func fillButtons(_ p: MapPin, from: CLLocationCoordinate2D?) {
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let phone = p.text("ph").isEmpty ? (lookedUp[p.index]?.phone ?? "") : p.text("ph")
        let web = p.text("web").isEmpty ? (lookedUp[p.index]?.web ?? "") : p.text("web")
        if !p.isHotel, from != nil, !p.text("dirW").isEmpty {
            var title = "Directions", link = p.text("dirT").isEmpty ? p.text("dirW") : p.text("dirT"), symbol = "arrow.triangle.turn.up.right.diamond.fill"
            if let t = etas[p.index], t <= 45 * 60 {
                title = "\(max(1, Int((t / 60).rounded()))) min walk"
                link = p.text("dirW")
                symbol = "figure.walk"
            }
            buttons.addArrangedSubview(action(title, symbol, prominent: true) { MapChrome.open(link) })
        }
        if !phone.isEmpty {
            let digits = phone.filter { "+0123456789".contains($0) }
            buttons.addArrangedSubview(action("Call", "phone.fill") { MapChrome.open("tel:" + digits) })
        }
        if !web.isEmpty { buttons.addArrangedSubview(action("Website", "safari.fill") { MapChrome.open(web) }) }
        buttons.isHidden = buttons.arrangedSubviews.isEmpty
    }

    private func action(_ title: String, _ symbol: String, prominent: Bool = false, _ run: @escaping () -> Void) -> UIButton {
        var c: UIButton.Configuration = prominent ? .filled() : .gray()
        c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        c.imagePlacement = .top
        c.imagePadding = 4
        c.title = title
        c.cornerStyle = .large
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = .systemFont(ofSize: 13, weight: .semibold)
            return a
        }
        if prominent { c.baseBackgroundColor = .systemBlue }
        return UIButton(configuration: c, primaryAction: UIAction { _ in run() })
    }
}

// MARK: - Picking a spot: move the map under the pin, then "Use this spot"

final class PickSpotController: UIViewController, CLLocationManagerDelegate {

    private let payload: [String: Any]
    private let start: CLLocationCoordinate2D
    private var done: ((CLLocationCoordinate2D?) -> Void)?
    private let map = MKMapView()
    private let locator = CLLocationManager()

    init(payload: [String: Any], start: CLLocationCoordinate2D, done: @escaping (CLLocationCoordinate2D?) -> Void) {
        self.payload = payload
        self.start = start
        self.done = done
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = (payload["dark"] as? Bool ?? false) ? .dark : .light
        view.backgroundColor = .systemBackground
        map.translatesAutoresizingMaskIntoConstraints = false
        map.showsCompass = false
        let close = payload["close"] as? Bool ?? false
        map.setRegion(MKCoordinateRegion(center: start, latitudinalMeters: close ? 400 : 2500, longitudinalMeters: close ? 400 : 2500), animated: false)
        view.addSubview(map)
        if let f = payload["from"] as? [String: Any], let la = MapsBridge.number(f["lat"]), let lo = MapsBridge.number(f["lon"]) {
            var info = f
            info["hotel"] = true
            map.addAnnotation(MapPin(CLLocationCoordinate2D(latitude: la, longitude: lo), index: 0, info: info))
        }
        map.delegate = self
        locator.delegate = self
        if [.authorizedWhenInUse, .authorizedAlways].contains(locator.authorizationStatus) { map.showsUserLocation = true }

        // the pin in the middle: its tip is the spot
        let pin = UIImageView(image: UIImage(systemName: "mappin", withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .bold)))
        pin.tintColor = .systemRed
        pin.translatesAutoresizingMaskIntoConstraints = false
        pin.layer.shadowColor = UIColor.black.cgColor
        pin.layer.shadowOpacity = 0.3
        pin.layer.shadowRadius = 3
        pin.layer.shadowOffset = CGSize(width: 0, height: 2)
        view.addSubview(pin)

        let cancel = MapChrome.button(title: "Cancel") { [weak self] in self?.finish(nil) }
        let caption = MapChrome.caption(payload["title"] as? String ?? "Move the map to the place", secondary: "")
        let locate = MapChrome.button(symbol: "location") { [weak self] in
            guard let self = self else { return }
            MapChrome.locate(self.map, self.locator)
        }
        var uc = UIButton.Configuration.filled()
        uc.title = "Use this spot"
        uc.cornerStyle = .capsule
        uc.baseBackgroundColor = .systemBlue
        uc.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = .systemFont(ofSize: 17, weight: .semibold)
            return a
        }
        let use = UIButton(configuration: uc, primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            self.finish(self.map.centerCoordinate)
        })
        use.translatesAutoresizingMaskIntoConstraints = false
        [cancel, caption, locate, use].forEach { view.addSubview($0) }

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            map.topAnchor.constraint(equalTo: view.topAnchor),
            map.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            map.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            map.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pin.centerXAnchor.constraint(equalTo: map.centerXAnchor),
            pin.bottomAnchor.constraint(equalTo: map.centerYAnchor),
            cancel.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            cancel.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            caption.centerYAnchor.constraint(equalTo: cancel.centerYAnchor),
            caption.centerXAnchor.constraint(equalTo: g.centerXAnchor),
            caption.leadingAnchor.constraint(greaterThanOrEqualTo: cancel.trailingAnchor, constant: 8),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: locate.leadingAnchor, constant: -8),
            locate.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            locate.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            use.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 24),
            use.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -24),
            use.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -16),
            use.heightAnchor.constraint(equalToConstant: 52),
        ])
    }

    private func finish(_ spot: CLLocationCoordinate2D?) {
        let callback = done
        done = nil // answer the page once
        dismiss(animated: true) { callback?(spot) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) { map.showsUserLocation = true }
    }
}

extension PickSpotController: MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard let p = annotation as? MapPin else { return nil }
        let v = MKMarkerAnnotationView(annotation: p, reuseIdentifier: nil)
        v.markerTintColor = p.color
        v.glyphText = p.label
        v.displayPriority = .required
        v.canShowCallout = false
        return v
    }
}
