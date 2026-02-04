import CoreLocation
import MapKit
import CarPlay

// MARK: - Destination

struct Destination: Codable, Identifiable {
    let id: String
    let name: String
    let address: String
    let coordinate: CLLocationCoordinate2D

    enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude
    }

    init(id: String, name: String, address: String, coordinate: CLLocationCoordinate2D) {
        self.id = id
        self.name = name
        self.address = address
        self.coordinate = coordinate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        address = try container.decode(String.self, forKey: .address)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(address, forKey: .address)
        try container.encode(coordinate.latitude, forKey: .latitude)
        try container.encode(coordinate.longitude, forKey: .longitude)
    }
}

// MARK: - Route

struct Route {
    let id: String
    let origin: CLLocationCoordinate2D
    let destination: CLLocationCoordinate2D
    let coordinates: [CLLocationCoordinate2D]
    let distance: Double // meters
    let duration: Double // seconds
    let maneuvers: [Maneuver]

    var boundingBox: MLNCoordinateBounds {
        var minLat = coordinates[0].latitude
        var maxLat = coordinates[0].latitude
        var minLon = coordinates[0].longitude
        var maxLon = coordinates[0].longitude

        for coord in coordinates {
            minLat = min(minLat, coord.latitude)
            maxLat = max(maxLat, coord.latitude)
            minLon = min(minLon, coord.longitude)
            maxLon = max(maxLon, coord.longitude)
        }

        return MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: minLat, longitude: minLon),
            ne: CLLocationCoordinate2D(latitude: maxLat, longitude: maxLon)
        )
    }

    func toCPRouteChoice() -> CPRouteChoice {
        let formatter = MeasurementFormatter()
        formatter.unitStyle = .medium
        formatter.unitOptions = .naturalScale

        let distanceMeasurement = Measurement(value: distance, unit: UnitLength.meters)
        let distanceString = formatter.string(from: distanceMeasurement)

        let durationMinutes = Int(duration / 60)
        let durationString = durationMinutes < 60
            ? "\(durationMinutes) min"
            : "\(durationMinutes / 60) hr \(durationMinutes % 60) min"

        let routeChoice = CPRouteChoice(
            summaryVariants: ["\(distanceString) - \(durationString)"],
            additionalInformationVariants: ["Via fastest route"],
            selectionSummaryVariants: ["Route selected"]
        )
        routeChoice.userInfo = self

        return routeChoice
    }
}

// MARK: - Maneuver

struct Maneuver {
    let instruction: String
    var distanceRemaining: Double
    var timeRemaining: Double
    let type: ManeuverType
    let coordinate: CLLocationCoordinate2D
}

enum ManeuverType: String {
    case depart
    case arrive
    case turn
    case `continue`
    case roundabout
    case fork
    case merge
    case onRamp = "on ramp"
    case offRamp = "off ramp"
    case notification

    var symbolName: String {
        switch self {
        case .depart: return "arrow.up"
        case .arrive: return "flag.checkered"
        case .turn: return "arrow.turn.up.right"
        case .continue: return "arrow.up"
        case .roundabout: return "arrow.triangle.2.circlepath"
        case .fork: return "arrow.branch"
        case .merge: return "arrow.merge"
        case .onRamp: return "arrow.up.right"
        case .offRamp: return "arrow.down.right"
        case .notification: return "bell"
        }
    }
}

// MARK: - Speed Camera

struct SpeedCamera: Codable, Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let speedLimit: Double // km/h
    let type: SpeedCameraType
    let direction: Double? // heading in degrees

    enum CodingKeys: String, CodingKey {
        case id, latitude, longitude, speedLimit, type, direction
    }

    init(id: String, coordinate: CLLocationCoordinate2D, speedLimit: Double, type: SpeedCameraType, direction: Double?) {
        self.id = id
        self.coordinate = coordinate
        self.speedLimit = speedLimit
        self.type = type
        self.direction = direction
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        speedLimit = try container.decode(Double.self, forKey: .speedLimit)
        type = try container.decode(SpeedCameraType.self, forKey: .type)
        direction = try container.decodeIfPresent(Double.self, forKey: .direction)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(coordinate.latitude, forKey: .latitude)
        try container.encode(coordinate.longitude, forKey: .longitude)
        try container.encode(speedLimit, forKey: .speedLimit)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(direction, forKey: .direction)
    }
}

enum SpeedCameraType: String, Codable {
    case fixed
    case mobile
    case average
    case redLight = "red_light"
    case section
}

// MARK: - OSRM Response Models

struct OSRMResponse: Codable {
    let code: String
    let routes: [OSRMRoute]
}

struct OSRMRoute: Codable {
    let geometry: OSRMGeometry
    let legs: [OSRMLeg]
    let distance: Double
    let duration: Double
}

struct OSRMGeometry: Codable {
    let coordinates: [[Double]]
    let type: String
}

struct OSRMLeg: Codable {
    let steps: [OSRMStep]
    let distance: Double
    let duration: Double
}

struct OSRMStep: Codable {
    let maneuver: OSRMManeuver
    let name: String?
    let distance: Double
    let duration: Double
}

struct OSRMManeuver: Codable {
    let type: String
    let modifier: String?
    let location: [Double]
    let instruction: String?
}

// MARK: - Nominatim Response

struct NominatimResult: Codable {
    let lat: String
    let lon: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case lat, lon
        case displayName = "display_name"
    }
}

// MARK: - Phone Delegate Protocol

protocol PhoneNavigationDelegate: AnyObject {
    func didUpdateManeuver(_ maneuver: Maneuver)
    func didApproachSpeedCamera(_ camera: SpeedCamera)
    func didArriveAtDestination()
}

// MARK: - MapLibre Coordinate Bounds

struct MLNCoordinateBounds {
    let sw: CLLocationCoordinate2D
    let ne: CLLocationCoordinate2D
}
