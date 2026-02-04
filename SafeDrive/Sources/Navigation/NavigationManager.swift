import CoreLocation
import MapKit
import MapLibreNavigation

protocol CarPlayNavigationDelegate: AnyObject {
    func didUpdateManeuver(_ maneuver: Maneuver)
    func didApproachSpeedCamera(_ camera: SpeedCamera)
    func didArriveAtDestination()
}

class NavigationManager: NSObject {

    static let shared = NavigationManager()

    weak var carPlayDelegate: CarPlayNavigationDelegate?
    weak var phoneDelegate: PhoneNavigationDelegate?

    var activeRoute: Route?
    var recentDestinations: [Destination] = []

    private let locationManager = CLLocationManager()
    private var currentLocation: CLLocation?

    // OSRM routing server (self-hostable, or use public demo)
    private let routingBaseURL = "https://router.project-osrm.org"

    // Nominatim for geocoding (OpenStreetMap)
    private let geocodingBaseURL = "https://nominatim.openstreetmap.org"

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
        loadRecentDestinations()
    }

    // MARK: - Location

    func requestLocationPermissions() {
        locationManager.requestAlwaysAuthorization()
    }

    func startUpdatingLocation() {
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()
    }

    func stopUpdatingLocation() {
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
    }

    // MARK: - Search

    func search(query: String, completion: @escaping ([Destination]) -> Void) {
        guard !query.isEmpty else {
            completion([])
            return
        }

        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let urlString = "\(geocodingBaseURL)/search?q=\(encodedQuery)&format=json&limit=10"

        guard let url = URL(string: urlString) else {
            completion([])
            return
        }

        var request = URLRequest(url: url)
        request.setValue("SafeDrive/1.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            do {
                let results = try JSONDecoder().decode([NominatimResult].self, from: data)
                let destinations = results.map { result -> Destination in
                    Destination(
                        id: UUID().uuidString,
                        name: result.displayName.components(separatedBy: ",").first ?? result.displayName,
                        address: result.displayName,
                        coordinate: CLLocationCoordinate2D(
                            latitude: Double(result.lat) ?? 0,
                            longitude: Double(result.lon) ?? 0
                        )
                    )
                }
                DispatchQueue.main.async { completion(destinations) }
            } catch {
                DispatchQueue.main.async { completion([]) }
            }
        }.resume()
    }

    // MARK: - Routing

    func startNavigation(
        to destination: Destination,
        completion: @escaping (Result<Route, Error>) -> Void
    ) {
        guard let currentLocation = currentLocation else {
            completion(.failure(NavigationError.noLocation))
            return
        }

        calculateRoute(
            from: currentLocation.coordinate,
            to: destination.coordinate
        ) { [weak self] result in
            switch result {
            case .success(let route):
                self?.activeRoute = route
                self?.addToRecents(destination)
                completion(.success(route))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    func calculateRoute(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        completion: @escaping (Result<Route, Error>) -> Void
    ) {
        // OSRM API format: /route/v1/{profile}/{coordinates}
        let coordinates = "\(origin.longitude),\(origin.latitude);\(destination.longitude),\(destination.latitude)"
        let urlString = "\(routingBaseURL)/route/v1/driving/\(coordinates)?overview=full&geometries=geojson&steps=true"

        guard let url = URL(string: urlString) else {
            completion(.failure(NavigationError.invalidURL))
            return
        }

        URLSession.shared.dataTask(with: url) { data, response, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }

            guard let data = data else {
                DispatchQueue.main.async { completion(.failure(NavigationError.noData)) }
                return
            }

            do {
                let osrmResponse = try JSONDecoder().decode(OSRMResponse.self, from: data)
                guard let osrmRoute = osrmResponse.routes.first else {
                    DispatchQueue.main.async { completion(.failure(NavigationError.noRoute)) }
                    return
                }

                let coordinates = osrmRoute.geometry.coordinates.map { coord in
                    CLLocationCoordinate2D(latitude: coord[1], longitude: coord[0])
                }

                let maneuvers = osrmRoute.legs.flatMap { leg in
                    leg.steps.map { step -> Maneuver in
                        Maneuver(
                            instruction: step.maneuver.instruction ?? self.generateInstruction(for: step),
                            distanceRemaining: step.distance,
                            timeRemaining: step.duration,
                            type: ManeuverType(rawValue: step.maneuver.type) ?? .turn,
                            coordinate: CLLocationCoordinate2D(
                                latitude: step.maneuver.location[1],
                                longitude: step.maneuver.location[0]
                            )
                        )
                    }
                }

                let route = Route(
                    id: UUID().uuidString,
                    origin: origin,
                    destination: destination,
                    coordinates: coordinates,
                    distance: osrmRoute.distance,
                    duration: osrmRoute.duration,
                    maneuvers: maneuvers
                )

                DispatchQueue.main.async { completion(.success(route)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }.resume()
    }

    private func generateInstruction(for step: OSRMStep) -> String {
        let type = step.maneuver.type
        let modifier = step.maneuver.modifier ?? ""
        let name = step.name ?? "the road"

        switch type {
        case "depart":
            return "Head towards \(name)"
        case "arrive":
            return "You have arrived at your destination"
        case "turn":
            return "Turn \(modifier) onto \(name)"
        case "continue":
            return "Continue on \(name)"
        case "roundabout":
            return "Enter the roundabout and take the exit onto \(name)"
        case "fork":
            return "Take the \(modifier) fork onto \(name)"
        case "merge":
            return "Merge onto \(name)"
        default:
            return "Continue on \(name)"
        }
    }

    func stopNavigation() {
        activeRoute = nil
        carPlayDelegate?.didArriveAtDestination()
        phoneDelegate?.didArriveAtDestination()
    }

    // MARK: - Recent Destinations

    private func addToRecents(_ destination: Destination) {
        recentDestinations.removeAll { $0.id == destination.id }
        recentDestinations.insert(destination, at: 0)
        if recentDestinations.count > 20 {
            recentDestinations = Array(recentDestinations.prefix(20))
        }
        saveRecentDestinations()
    }

    private func saveRecentDestinations() {
        if let data = try? JSONEncoder().encode(recentDestinations) {
            UserDefaults.standard.set(data, forKey: "recentDestinations")
        }
    }

    private func loadRecentDestinations() {
        if let data = UserDefaults.standard.data(forKey: "recentDestinations"),
           let destinations = try? JSONDecoder().decode([Destination].self, from: data) {
            recentDestinations = destinations
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension NavigationManager: CLLocationManagerDelegate {

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        currentLocation = location

        // Check if we've arrived
        if let route = activeRoute {
            let destinationLocation = CLLocation(
                latitude: route.destination.latitude,
                longitude: route.destination.longitude
            )
            if location.distance(from: destinationLocation) < 30 {
                stopNavigation()
            }

            // Update maneuver progress
            updateManeuverProgress(location: location, route: route)
        }
    }

    private func updateManeuverProgress(location: CLLocation, route: Route) {
        // Find next maneuver
        for (index, maneuver) in route.maneuvers.enumerated() {
            let maneuverLocation = CLLocation(
                latitude: maneuver.coordinate.latitude,
                longitude: maneuver.coordinate.longitude
            )
            let distance = location.distance(from: maneuverLocation)

            if distance < 500 {
                var updatedManeuver = maneuver
                updatedManeuver.distanceRemaining = distance
                carPlayDelegate?.didUpdateManeuver(updatedManeuver)
                phoneDelegate?.didUpdateManeuver(updatedManeuver)
                break
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Location error: \(error.localizedDescription)")
    }
}

// MARK: - Error Types

enum NavigationError: LocalizedError {
    case noLocation
    case noRoute
    case invalidURL
    case noData

    var errorDescription: String? {
        switch self {
        case .noLocation: return "Unable to determine current location"
        case .noRoute: return "No route found"
        case .invalidURL: return "Invalid request"
        case .noData: return "No data received"
        }
    }
}
