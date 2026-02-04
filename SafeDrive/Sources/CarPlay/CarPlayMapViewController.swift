import UIKit
import MapLibre
import CarPlay

class CarPlayMapViewController: UIViewController {

    private var mapView: MLNMapView!
    private var isAutoCentering = true
    private var routeLineSource: MLNShapeSource?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupMapView()
    }

    private func setupMapView() {
        let styleURL = URL(string: "https://demotiles.maplibre.org/style.json")!

        mapView = MLNMapView(frame: view.bounds, styleURL: styleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .followWithHeading
        mapView.delegate = self

        mapView.compassView.isHidden = true
        mapView.logoView.isHidden = true
        mapView.attributionButton.isHidden = true

        view.addSubview(mapView)
    }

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
        case .up: center.y -= offset
        case .down: center.y += offset
        case .left: center.x -= offset
        case .right: center.x += offset
        @unknown default: break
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

        if let existingSource = routeLineSource {
            if let layer = style.layer(withIdentifier: "route-layer") {
                style.removeLayer(layer)
            }
            style.removeSource(existingSource)
        }

        var coords = route.coordinates
        let routeLine = MLNPolyline(coordinates: &coords, count: UInt(coords.count))
        let source = MLNShapeSource(identifier: "route-source", shape: routeLine, options: nil)
        style.addSource(source)
        routeLineSource = source

        let routeLayer = MLNLineStyleLayer(identifier: "route-layer", source: source)
        routeLayer.lineColor = NSExpression(forConstantValue: UIColor.systemBlue)
        routeLayer.lineWidth = NSExpression(forConstantValue: 8)
        routeLayer.lineCap = NSExpression(forConstantValue: "round")
        routeLayer.lineJoin = NSExpression(forConstantValue: "round")

        style.addLayer(routeLayer)

        let camera = mapView.cameraThatFitsCoordinateBounds(route.boundingBox, edgePadding: UIEdgeInsets(top: 50, left: 50, bottom: 50, right: 50))
        mapView.setCamera(camera, animated: true)
    }

    func previewRoute(_ route: Route) {
        showRoute(route)
    }

    func highlightSpeedCamera(_ camera: SpeedCamera) {
        let point = MLNPointAnnotation()
        point.coordinate = camera.coordinate
        point.title = "Speed Camera"
        point.subtitle = "\(Int(camera.speedLimit)) km/h"
        mapView.addAnnotation(point)

        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.mapView.removeAnnotation(point)
        }
    }
}

extension CarPlayMapViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didUpdate userLocation: MLNUserLocation?) {
        guard let location = userLocation?.location else { return }
        SpeedCameraManager.shared.checkProximity(to: location) { camera in
            if let camera = camera {
                NavigationManager.shared.carPlayDelegate?.didApproachSpeedCamera(camera)
            }
        }
    }
}
