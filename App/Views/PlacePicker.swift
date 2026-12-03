import CoreLocation
import MapKit
import SwiftUI

/// Picks a place block's place: search, or tap the map, then set how big the circle is. Searching uses Apple Maps;
/// nothing about it is stored except the chosen spot.
struct PlacePicker: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watcher = PlaceWatcher.shared
    let initial: PlaceSpot?
    let onDone: (PlaceSpot) -> Void

    @State private var center: CLLocationCoordinate2D?
    @State private var radius = Limits.defaultPlaceRadius
    @State private var name = ""
    @State private var camera: MapCameraPosition = .automatic
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var noResults = false
    /// What the map shows now: searches look there first.
    @State private var visible: MKCoordinateRegion?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $camera) {
                    UserAnnotation()
                    if let center {
                        MapCircle(center: center, radius: radius)
                            .foregroundStyle(Palette.kind(.place).opacity(0.22))
                            .stroke(Palette.kind(.place), lineWidth: 2)
                        Marker(name.isEmpty ? String(localized: "Place") : name, systemImage: "lock.fill", coordinate: center)
                            .tint(Palette.kind(.place))
                    }
                }
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                }
                .onMapCameraChange(frequency: .onEnd) { context in visible = context.region }
                .onTapGesture { point in
                    guard let c = proxy.convert(point, from: .local) else { return }
                    center = c
                    results = []
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .top) { searchBar }
            .safeAreaInset(edge: .bottom) { bottomPanel }
            .navigationTitle("Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { done() }.fontWeight(.semibold).disabled(center == nil)
                }
            }
        }
        .onAppear(perform: load)
    }

    private var searchBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search for a place", text: $query)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(search)
                if searching { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .mapPanel(cornerRadius: 14)
            if noResults {
                Text("No places found. Try another name, or tap the map.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .mapPanel(cornerRadius: 14)
                    .padding(.top, 6)
            }
            if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(results, id: \.self) { item in
                        Button { pick(item) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name ?? String(localized: "Place")).foregroundStyle(Palette.ink)
                                if let line = address(item) {
                                    Text(line).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if item != results.last { Divider().padding(.leading, 14) }
                    }
                }
                .mapPanel(cornerRadius: 14)
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if center == nil {
                Text("Search, or tap the map where the block should start.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if watcher.access == .always || watcher.access == .whileUsing {
                    Button { useMyLocation() } label: { Label("Use my location", systemImage: "location.fill") }
                        .disabled(freshLocation == nil)
                }
            } else {
                TextField("Name (Library, School…)", text: $name)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(Palette.wash(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack {
                    Text("Size").foregroundStyle(Palette.ink)
                    Spacer()
                    Text(distanceText(radius)).monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: $radius, in: Limits.placeRadius, step: 50)
                Text("iOS notices arriving and leaving within a few minutes. A bigger circle works more reliably.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .mapPanel(cornerRadius: 22)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        watcher.locate()
        if let spot = initial {
            let c = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
            center = c
            radius = spot.radius
            name = spot.name
            camera = .region(MKCoordinateRegion(center: c, latitudinalMeters: spot.radius * 5, longitudinalMeters: spot.radius * 5))
        } else {
            camera = .userLocation(fallback: .automatic)
        }
    }

    /// Where you are now: a fix from the last two minutes, good to about 200 m (an old one could pin another place).
    private var freshLocation: CLLocation? {
        guard let l = watcher.location, l.timestamp.timeIntervalSinceNow > -120, l.horizontalAccuracy >= 0,
              l.horizontalAccuracy <= 200 else { return nil }
        return l
    }

    private func useMyLocation() {
        guard let here = freshLocation?.coordinate else { return }
        center = here
        camera = .region(MKCoordinateRegion(center: here, latitudinalMeters: radius * 5, longitudinalMeters: radius * 5))
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let visible {
            request.region = visible
        } else if let here = watcher.location?.coordinate {
            request.region = MKCoordinateRegion(center: here, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        searching = true
        noResults = false
        MKLocalSearch(request: request).start { response, error in
            #if DEBUG
            NSLog("place search: \(response?.mapItems.count ?? -1) results, error: \(String(describing: error))")
            #endif
            searching = false
            results = Array((response?.mapItems ?? []).prefix(5))
            noResults = results.isEmpty
        }
    }

    private func pick(_ item: MKMapItem) {
        let c = item.placemark.coordinate
        center = c
        name = item.name ?? name
        results = []
        query = ""
        camera = .region(MKCoordinateRegion(center: c, latitudinalMeters: radius * 5, longitudinalMeters: radius * 5))
    }

    private func address(_ item: MKMapItem) -> String? {
        let p = item.placemark
        let parts = [p.thoroughfare, p.locality].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Done went through: a second tap while the sheet closes must not add the place twice.
    @State private var finished = false

    private func done() {
        guard !finished, let center else { return }
        finished = true
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        onDone(PlaceSpot(latitude: center.latitude, longitude: center.longitude, radius: radius,
                         name: label.isEmpty ? String(localized: "Pinned place") : label))
        dismiss()
    }
}

/// "150 m" or "1 km" in the user's units.
func distanceText(_ meters: Double) -> String {
    let f = MeasurementFormatter()
    f.unitOptions = .naturalScale
    f.numberFormatter.maximumFractionDigits = meters >= 1000 ? 1 : 0
    return f.string(from: Measurement(value: meters, unit: UnitLength.meters))
}

/// A small, still map of a place block's circles (in the editor).
struct PlacesPreview: View {
    let spots: [PlaceSpot]

    var body: some View {
        Map(initialPosition: .region(Self.region(around: spots)), interactionModes: []) {
            ForEach(Array(spots.enumerated()), id: \.offset) { _, spot in
                let c = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
                MapCircle(center: c, radius: spot.radius)
                    .foregroundStyle(Palette.kind(.place).opacity(0.22))
                    .stroke(Palette.kind(.place), lineWidth: 2)
                Marker(spot.name, systemImage: "lock.fill", coordinate: c)
                    .tint(Palette.kind(.place))
            }
        }
        .id(spots)            // other places redraw the map around them
        .accessibilityLabel(Text(spots.map(\.name).joined(separator: ", ")))
    }

    /// Every circle in view, with some room around them.
    static func region(around spots: [PlaceSpot]) -> MKCoordinateRegion {
        guard let first = spots.first else { return MKCoordinateRegion() }
        let lats = spots.map(\.latitude), lons = spots.map(\.longitude)
        let margin = (spots.map(\.radius).max() ?? first.radius) * 4
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        // far-apart places (another city, across the date line) just zoom out: MapKit rejects spans past the globe
        let latSpan = min((lats.max()! - lats.min()!) * 111_000 * 1.3 + margin, 15_000_000)
        let lonSpan = min((lons.max()! - lons.min()!) * 111_000 * max(cos(center.latitude * .pi / 180), 0.1) * 1.3 + margin, 15_000_000)
        return MKCoordinateRegion(center: center, latitudinalMeters: latSpan, longitudinalMeters: lonSpan)
    }
}

/// A place block's map in the editor (1.3): its circles, the chosen one with a knob on its edge. Drag the knob to make
/// the circle bigger or smaller (100 to 1000 m, in steps of 10 m); when you let go the map zooms to fit it again. The
/// map itself doesn't move under a finger, so the screen still scrolls over it.
struct PlaceRadiusMap: View {
    let spots: [PlaceSpot]
    let selected: Int
    @Binding var radius: Double
    var color: Color = Palette.kind(.place)
    var readOnly = false

    @State private var camera: MapCameraPosition = .automatic
    /// Where the pin and the knob sit on the map, worked out whenever the map moves or the size changes. (Worked out
    /// while the overlay was being built, they came back nil, and the knob never appeared: 2026-12-03.)
    @State private var points: (pin: CGPoint, edge: CGPoint)?
    /// While the edge is dragged (the map holds still meanwhile): meters per point, the size and the finger's distance
    /// from the pin when it came down, and whether the drag counts yet (`Dial.movedEnough`, half a step of 10 m). The
    /// size follows the finger's movement, not where it touched, so a touch keeps the size.
    @State private var drag: (scale: Double, radius: Double, from: CGFloat, counts: Bool)?
    private let space = "placeRadiusMap"

    private var spot: PlaceSpot { spots[min(max(selected, 0), spots.count - 1)] }
    private var center: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude) }

    var body: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: []) {
                ForEach(Array(spots.enumerated()), id: \.offset) { i, s in
                    let c = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
                    let on = i == min(max(selected, 0), spots.count - 1)
                    // Sky: the chosen circle's edge is drawn as light over the map (PlaceGlow)
                    MapCircle(center: c, radius: on ? radius : s.radius)
                        .foregroundStyle(color.opacity(on ? (Palette.isSky ? 0.14 : 0.2) : 0.1))
                        .stroke(color.opacity(on ? (Palette.isSky ? 0.35 : 1) : 0.5), lineWidth: on ? 2 : 1)
                    Marker(s.name, systemImage: "lock.fill", coordinate: c).tint(color)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .coordinateSpace(.named(space))
            .onMapCameraChange(frequency: .continuous) { _ in place(proxy) }
            .onChange(of: radius) { _, _ in place(proxy) }
            .onAppear { place(proxy) }
            .overlay {
                if Palette.isSky, let p = points { PlaceGlow(pin: p.pin, edge: p.edge, color: color) }
            }
            .overlay {
                if !readOnly, let p = points {
                    DialKnob(color: color)
                        .position(p.edge)
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                                .onChanged { v in
                                    if drag == nil {
                                        let pts = max(hypot(p.edge.x - p.pin.x, p.edge.y - p.pin.y), 1)
                                        drag = (radius / Double(pts), radius,
                                                hypot(v.startLocation.x - p.pin.x, v.startLocation.y - p.pin.y), false)
                                    }
                                    guard var d = drag else { return }
                                    let moved = Double(hypot(v.location.x - p.pin.x, v.location.y - p.pin.y) - d.from) * d.scale
                                    if !d.counts {
                                        guard Dial.movedEnough(v), abs(moved) >= 5 else { return }
                                        d.counts = true
                                        drag = d
                                    }
                                    let meters = d.radius + moved
                                    let r = min(max((meters / 10).rounded() * 10, Limits.placeRadius.lowerBound), Limits.placeRadius.upperBound)
                                    if r != radius { radius = r }
                                }
                                .onEnded { _ in
                                    drag = nil
                                    withAnimation(.easeInOut(duration: 0.35)) { fit() }
                                }
                        )
                        .accessibilityElement()
                        .accessibilityLabel(Text("Area size"))
                        .accessibilityValue(Text(verbatim: distanceText(radius)))
                        .accessibilityAdjustableAction { dir in
                            radius = min(max(radius + (dir == .increment ? 50 : -50), Limits.placeRadius.lowerBound), Limits.placeRadius.upperBound)
                            fit()
                        }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
        .onAppear(perform: fit)
        .onChange(of: selected) { _, _ in withAnimation { fit() } }
        .onChange(of: radius) { _, _ in if drag == nil { withAnimation(.easeInOut(duration: 0.25)) { fit() } } }
        .onChange(of: spots) { _, _ in if drag == nil { fit() } }
    }

    /// The pin and the knob in the map's coordinates (nil until the map can say).
    private func place(_ proxy: MapProxy) {
        guard let pin = proxy.convert(center, to: .named(space)), let edge = edgePoint(proxy) else { return }
        points = (pin, edge)
    }

    /// The circle's edge, straight out to the lower right of the pin (where the prototype's knob sits).
    private func edgePoint(_ proxy: MapProxy) -> CGPoint? {
        let r = radius * 0.7071
        let dLat = -r / 111_320
        let dLon = r / (111_320 * max(cos(spot.latitude * .pi / 180), 0.01))
        return proxy.convert(CLLocationCoordinate2D(latitude: spot.latitude + dLat, longitude: spot.longitude + dLon),
                             to: .named(space))
    }

    private func fit() {
        camera = .region(MKCoordinateRegion(center: center, latitudinalMeters: radius * 3.4, longitudinalMeters: radius * 3.4))
    }
}
