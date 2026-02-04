import Foundation
import CoreLocation

class SpeedCameraManager {

    static let shared = SpeedCameraManager()

    private(set) var cameras: [SpeedCamera] = []
    private var alertedCameraIds: Set<String> = []
    private let alertCooldown: TimeInterval = 300
    private let alertDistance: Double = 500

    private init() {}

    func loadCameras() {
        if let bundled = loadBundledCameras() {
            cameras = bundled
        }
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
        let query = """
        [out:json][timeout:25];
        (
          node["highway"="speed_camera"];
          node["enforcement"="maxspeed"];
        );
        out body;
        """

        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "https://overpass-api.de/api/interpreter?data=\(encodedQuery)") else { return }

        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data else { return }

            do {
                let response = try JSONDecoder().decode(OverpassResponse.self, from: data)
                let newCameras = response.elements.compactMap { element -> SpeedCamera? in
                    guard let lat = element.lat, let lon = element.lon else { return nil }

                    let speedLimit = element.tags?["maxspeed"]
                        .flatMap { Double($0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "km/h", with: "")) } ?? 50

                    let type: SpeedCameraType = element.tags?["enforcement"] == "average_speed" ? .average : .fixed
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
                print("Failed to parse OSM data: \(error)")
            }
        }.resume()
    }

    private func mergeCameras(_ newCameras: [SpeedCamera]) {
        var existingIds = Set(cameras.map { $0.id })
        for camera in newCameras where !existingIds.contains(camera.id) {
            cameras.append(camera)
            existingIds.insert(camera.id)
        }
    }

    func checkProximity(to location: CLLocation, completion: @escaping (SpeedCamera?) -> Void) {
        let nearby = cameras.filter { camera in
            let cameraLoc = CLLocation(latitude: camera.coordinate.latitude, longitude: camera.coordinate.longitude)
            return location.distance(from: cameraLoc) < alertDistance
        }.sorted { c1, c2 in
            let loc1 = CLLocation(latitude: c1.coordinate.latitude, longitude: c1.coordinate.longitude)
            let loc2 = CLLocation(latitude: c2.coordinate.latitude, longitude: c2.coordinate.longitude)
            return location.distance(from: loc1) < location.distance(from: loc2)
        }

        if let nearest = nearby.first, !alertedCameraIds.contains(nearest.id) {
            alertedCameraIds.insert(nearest.id)
            DispatchQueue.main.asyncAfter(deadline: .now() + alertCooldown) { [weak self] in
                self?.alertedCameraIds.remove(nearest.id)
            }
            completion(nearest)
        } else {
            completion(nil)
        }
    }
}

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
