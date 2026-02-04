import Foundation
import CoreLocation

class SpeedCameraManager {

    static let shared = SpeedCameraManager()

    private(set) var cameras: [SpeedCamera] = []
    private var alertedCameraIds: Set<String> = []
    private let alertCooldown: TimeInterval = 300 // 5 minutes

    private let alertDistance: Double = 500 // meters
    private let preAlertDistance: Double = 1000 // meters for early warning

    private init() {}

    // MARK: - Data Loading

    func loadCameras() {
        // Load from bundled data
        if let bundledCameras = loadBundledCameras() {
            cameras = bundledCameras
        }

        // Fetch updates from OpenStreetMap Overpass API
        fetchCamerasFromOSM()
    }

    private func loadBundledCameras() -> [SpeedCamera]? {
        guard let url = Bundle.main.url(forResource: "speed_cameras", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let cameras = try? JSONDecoder().decode([SpeedCamera].self, from: data) else {
            return nil
        }
        return cameras
    }

    private func fetchCamerasFromOSM() {
        // Overpass API query for speed cameras
        // This queries for enforcement=maxspeed nodes in a bounding box
        // You'd typically do this for the user's region

        // For now, we'll use a sample query structure
        // In production, you'd calculate the bounding box based on user location

        guard let userLocation = getCurrentUserLocation() else { return }

        let radius = 50000.0 // 50km radius
        let query = """
        [out:json][timeout:25];
        (
          node["highway"="speed_camera"](around:\(radius),\(userLocation.latitude),\(userLocation.longitude));
          node["enforcement"="maxspeed"](around:\(radius),\(userLocation.latitude),\(userLocation.longitude));
        );
        out body;
        """

        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let urlString = "https://overpass-api.de/api/interpreter?data=\(encodedQuery)"

        guard let url = URL(string: urlString) else { return }

        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard let data = data else { return }

            do {
                let response = try JSONDecoder().decode(OverpassResponse.self, from: data)
                let newCameras = response.elements.compactMap { element -> SpeedCamera? in
                    guard let lat = element.lat, let lon = element.lon else { return nil }

                    let speedLimit = element.tags?["maxspeed"].flatMap { Double($0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "km/h", with: "")) } ?? 50

                    let type: SpeedCameraType
                    if element.tags?["enforcement"] == "average_speed" {
                        type = .average
                    } else if element.tags?["traffic_signals"] == "yes" {
                        type = .redLight
                    } else {
                        type = .fixed
                    }

                    let direction = element.tags?["direction"].flatMap { Double($0) }

                    return SpeedCamera(
                        id: String(element.id),
                        coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                        speedLimit: speedLimit,
                        type: type,
                        direction: direction
                    )
                }

                DispatchQueue.main.async {
                    self?.mergeCameras(newCameras)
                }
            } catch {
                print("Failed to parse OSM camera data: \(error)")
            }
        }.resume()
    }

    private func mergeCameras(_ newCameras: [SpeedCamera]) {
        var existingIds = Set(cameras.map { $0.id })
        for camera in newCameras {
            if !existingIds.contains(camera.id) {
                cameras.append(camera)
                existingIds.insert(camera.id)
            }
        }

        // Save to cache
        saveCamerasToCache()
    }

    private func saveCamerasToCache() {
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("speed_cameras_cache.json")

        if let data = try? JSONEncoder().encode(cameras) {
            try? data.write(to: cacheURL)
        }
    }

    private func getCurrentUserLocation() -> CLLocationCoordinate2D? {
        // Get from NavigationManager
        return nil // Will be implemented with actual location
    }

    // MARK: - Proximity Checking

    func checkProximity(to location: CLLocation, completion: @escaping (SpeedCamera?) -> Void) {
        // Find cameras within alert distance
        let nearbyCameras = cameras.filter { camera in
            let cameraLocation = CLLocation(
                latitude: camera.coordinate.latitude,
                longitude: camera.coordinate.longitude
            )
            return location.distance(from: cameraLocation) < preAlertDistance
        }

        // Sort by distance
        let sortedCameras = nearbyCameras.sorted { camera1, camera2 in
            let loc1 = CLLocation(latitude: camera1.coordinate.latitude, longitude: camera1.coordinate.longitude)
            let loc2 = CLLocation(latitude: camera2.coordinate.latitude, longitude: camera2.coordinate.longitude)
            return location.distance(from: loc1) < location.distance(from: loc2)
        }

        // Check if we should alert for the nearest camera
        if let nearestCamera = sortedCameras.first {
            let cameraLocation = CLLocation(
                latitude: nearestCamera.coordinate.latitude,
                longitude: nearestCamera.coordinate.longitude
            )
            let distance = location.distance(from: cameraLocation)

            // Check direction if available
            var isApproaching = true
            if let cameraDirection = nearestCamera.direction, let userHeading = location.course, userHeading >= 0 {
                let headingDiff = abs(cameraDirection - userHeading)
                isApproaching = headingDiff < 45 || headingDiff > 315
            }

            if distance < alertDistance && isApproaching && !alertedCameraIds.contains(nearestCamera.id) {
                alertedCameraIds.insert(nearestCamera.id)

                // Remove from alerted after cooldown
                DispatchQueue.main.asyncAfter(deadline: .now() + alertCooldown) { [weak self] in
                    self?.alertedCameraIds.remove(nearestCamera.id)
                }

                completion(nearestCamera)
                return
            }
        }

        completion(nil)
    }

    // MARK: - Camera Reporting

    func reportCamera(at coordinate: CLLocationCoordinate2D, speedLimit: Double, type: SpeedCameraType) {
        // For community reporting, you'd send this to your backend
        // For now, just add locally

        let camera = SpeedCamera(
            id: UUID().uuidString,
            coordinate: coordinate,
            speedLimit: speedLimit,
            type: type,
            direction: nil
        )

        cameras.append(camera)
        saveCamerasToCache()
    }

    func confirmCamera(id: String) {
        // Mark camera as confirmed (for community validation)
        // Would be sent to backend in production
    }

    func reportFalsePositive(id: String) {
        // Report that camera no longer exists
        // Would be sent to backend in production
        cameras.removeAll { $0.id == id }
        saveCamerasToCache()
    }
}

// MARK: - Overpass API Response

struct OverpassResponse: Codable {
    let elements: [OverpassElement]
}

struct OverpassElement: Codable {
    let type: String
    let id: Int
    let lat: Double?
    let lon: Double?
    let tags: [String: String]?
}
