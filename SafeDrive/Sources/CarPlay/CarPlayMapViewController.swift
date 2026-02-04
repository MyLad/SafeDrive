import UIKit
import MapLibre
import CarPlay

class CarPlayMapViewController: UIViewController {

    private var mapView: MLNMapView!
    private var isAutoCentering = true
    private var routeLineSource: MLNShapeSource?
    private var speedCameraSource: MLNShapeSource?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupMapView()
        setupSpeedCameraLayer()
    }

    private func setupMapView() {
        // Using OpenStreetMap-based style
        let styleURL = URL(string: "https://demotiles.maplibre.org/style.json")!

        mapView = MLNMapView(frame: view.bounds, styleURL: styleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .followWithHeading
        mapView.delegate = self

        // CarPlay-optimized settings
        mapView.compassView.isHidden = true
        mapView.logoView.isHidden = true
        mapView.attributionButton.isHidden = true

        view.addSubview(mapView)
    }

    private func setupSpeedCameraLayer() {
        // Will be configured when style loads
    }

    // MARK: - Public Methods

    func zoomIn() {
        mapView.setZoomLevel(mapView.zoomLevel + 1, animated: true)
    }

    func zoomOut() {
        mapView.setZoomLevel(mapView.zoomLevel - 1, animated: true)
    }

    func centerOnUser() {
        guard let location = mapView.userLocation?.coordinate else { return }
        mapView.setCenter(location, zoomLevel: 16, animated: true)
        isAutoCentering = true
        mapView.userTrackingMode = .followWithHeading
    }

    func pan(direction: CPMapTemplate.PanDirection) {
        isAutoCentering = false
        mapView.userTrackingMode = .none

        let offset: CGFloat = 50
        var center = mapView.center

        switch direction {
        case .up:
            center.y -= offset
        case .down:
            center.y += offset
        case .left:
            center.x -= offset
        case .right:
            center.x += offset
        @unknown default:
            break
        }

        let coordinate = mapView.convert(center, toCoordinateFrom: mapView)
        mapView.setCenter(coordinate, animated: true)
    }

    func userDidInteract() {
        isAutoCentering = false
        mapView.userTrackingMode = .none
    }

    func resumeAutoCenter() {
        isAutoCentering = true
        mapView.userTrackingMode = .followWithHeading
    }

    func showRoute(_ route: Route) {
        guard let style = mapView.style else { return }

        // Remove existing route if any
        if let existingSource = routeLineSource {
            style.removeSource(existingSource)
        }

        // Create route line
        let routeLine = MLNPolyline(coordinates: route.coordinates, count: UInt(route.coordinates.count))
        let source = MLNShapeSource(identifier: "route-source", shape: routeLine, options: nil)
        style.addSource(source)
        routeLineSource = source

        // Style the route line
        let routeLayer = MLNLineStyleLayer(identifier: "route-layer", source: source)
        routeLayer.lineColor = NSExpression(forConstantValue: UIColor.systemBlue)
        routeLayer.lineWidth = NSExpression(forConstantValue: 8)
        routeLayer.lineCap = NSExpression(forConstantValue: "round")
        routeLayer.lineJoin = NSExpression(forConstantValue: "round")

        style.addLayer(routeLayer)

        // Fit map to route
        let bounds = route.boundingBox
        let camera = mapView.cameraThatFitsCoordinateBounds(bounds, edgePadding: UIEdgeInsets(top: 50, left: 50, bottom: 50, right: 50))
        mapView.setCamera(camera, animated: true)
    }

    func previewRoute(_ route: Route) {
        showRoute(route)
    }

    func highlightSpeedCamera(_ camera: SpeedCamera) {
        guard let style = mapView.style else { return }

        // Add pulsing annotation for speed camera
        let point = MLNPointAnnotation()
        point.coordinate = camera.coordinate
        point.title = "Speed Camera"
        point.subtitle = "\(Int(camera.speedLimit)) km/h"

        mapView.addAnnotation(point)

        // Remove highlight after 10 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.mapView.removeAnnotation(point)
        }
    }

    func updateSpeedCameras(_ cameras: [SpeedCamera]) {
        guard let style = mapView.style else { return }

        // Remove existing camera layer
        if let existingSource = speedCameraSource {
            style.removeSource(existingSource)
        }

        // Create features for cameras
        var features: [MLNPointFeature] = []
        for camera in cameras {
            let feature = MLNPointFeature()
            feature.coordinate = camera.coordinate
            feature.attributes = [
                "speedLimit": camera.speedLimit,
                "type": camera.type.rawValue
            ]
            features.append(feature)
        }

        let source = MLNShapeSource(
            identifier: "speed-cameras",
            features: features,
            options: nil
        )
        style.addSource(source)
        speedCameraSource = source

        // Add camera icons
        let cameraLayer = MLNSymbolStyleLayer(identifier: "camera-layer", source: source)
        cameraLayer.iconImageName = NSExpression(forConstantValue: "camera-icon")
        cameraLayer.iconScale = NSExpression(forConstantValue: 0.5)

        style.addLayer(cameraLayer)
    }
}

// MARK: - MLNMapViewDelegate

extension CarPlayMapViewController: MLNMapViewDelegate {

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        // Load speed cameras after style loads
        let cameras = SpeedCameraManager.shared.cameras
        updateSpeedCameras(cameras)
    }

    func mapView(_ mapView: MLNMapView, didUpdate userLocation: MLNUserLocation?) {
        guard let location = userLocation?.location else { return }

        // Check for nearby speed cameras
        SpeedCameraManager.shared.checkProximity(to: location) { [weak self] camera in
            if let camera = camera {
                NavigationManager.shared.carPlayDelegate?.didApproachSpeedCamera(camera)
            }
        }
    }
}
