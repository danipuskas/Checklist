# Native build 4: Apple Maps, the app icon's quick actions, Dark and Tinted icons

The page side is live (v134). It uses Apple Maps only when the app says it can (`window.NATIVE_FEATURES.maps`), so
build 3 keeps OpenStreetMap. Quick actions call `window.nativeQuick('next'|'paste'|'rest'|'timers')`.

## Files (all in the app target, Checklists/)
- `MapsBridge.swift` — the "maps" message handler: `snapshot` (MKMapSnapshotter picture + pin positions), `search`
  (MKLocalSearch by name, or MKLocalPointsOfInterestRequest by kind near the hotel), `show` (full-screen map),
  `pick` (pick a spot; names it from the nearest Apple Maps place, else reverse geocoding).
- `MapScreens.swift` — PlacesMapController (pins, place card with walking ETA, Call, Website, note, Open in Maps,
  satellite toggle, your location), PickSpotController, MapChrome (glass buttons on iOS 26).
- `QuickActions.swift` — the four Home Screen quick actions; Next flight's subtitle from the widgets' trips.
- `WebViewController.swift` — NATIVE_FEATURES maps/quick, the "maps" handler, `quickAction(_:)`, quick actions updated
  with the widgets' trips.
- `SceneDelegate.swift` — quick action at launch and while running.
- `AppIcon.appiconset/` — Contents.json with Any, Dark (transparent background) and Tinted (grey on black) 1024 px PNGs.

No new capabilities or Info.plist keys: MapKit needs none, and NSLocationWhenInUseUsageDescription is already there.
Build number 4 (CURRENT_PROJECT_VERSION in all targets).
