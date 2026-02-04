import UIKit
import MapLibre
import CoreLocation

class MainViewController: UIViewController {

    private var mapView: MLNMapView!
    private var searchBar: UISearchBar!
    private var navigationBanner: NavigationBannerView!
    private var speedLimitView: SpeedLimitView!

    private var routeLineSource: MLNShapeSource?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "SafeDrive"
        view.backgroundColor = .systemBackground

        setupMapView()
        setupSearchBar()
        setupNavigationBanner()
        setupSpeedLimitView()

        NavigationManager.shared.phoneDelegate = self
    }

    private func setupMapView() {
        let styleURL = URL(string: "https://demotiles.maplibre.org/style.json")!

        mapView = MLNMapView(frame: view.bounds, styleURL: styleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .follow
        mapView.delegate = self

        view.addSubview(mapView)
    }

    private func setupSearchBar() {
        searchBar = UISearchBar()
        searchBar.placeholder = "Search destination"
        searchBar.delegate = self
        searchBar.searchBarStyle = .minimal
        searchBar.backgroundColor = .systemBackground
        searchBar.layer.cornerRadius = 10
        searchBar.clipsToBounds = true

        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16)
        ])
    }

    private func setupNavigationBanner() {
        navigationBanner = NavigationBannerView()
        navigationBanner.isHidden = true
        navigationBanner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navigationBanner)

        NSLayoutConstraint.activate([
            navigationBanner.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 8),
            navigationBanner.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            navigationBanner.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            navigationBanner.heightAnchor.constraint(equalToConstant: 100)
        ])
    }

    private func setupSpeedLimitView() {
        speedLimitView = SpeedLimitView()
        speedLimitView.isHidden = true
        speedLimitView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(speedLimitView)

        NSLayoutConstraint.activate([
            speedLimitView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            speedLimitView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            speedLimitView.widthAnchor.constraint(equalToConstant: 60),
            speedLimitView.heightAnchor.constraint(equalToConstant: 60)
        ])
    }

    private func showRoute(_ route: Route) {
        guard let style = mapView.style else { return }

        if let existingSource = routeLineSource {
            style.removeSource(existingSource)
        }

        let routeLine = MLNPolyline(coordinates: route.coordinates, count: UInt(route.coordinates.count))
        let source = MLNShapeSource(identifier: "route-source", shape: routeLine, options: nil)
        style.addSource(source)
        routeLineSource = source

        let routeLayer = MLNLineStyleLayer(identifier: "route-layer", source: source)
        routeLayer.lineColor = NSExpression(forConstantValue: UIColor.systemBlue)
        routeLayer.lineWidth = NSExpression(forConstantValue: 6)
        routeLayer.lineCap = NSExpression(forConstantValue: "round")

        style.addLayer(routeLayer)

        navigationBanner.isHidden = false
        mapView.userTrackingMode = .followWithHeading
    }

    private func showSearchResults(_ results: [Destination]) {
        let resultsVC = SearchResultsViewController(results: results) { [weak self] destination in
            self?.dismiss(animated: true)
            self?.startNavigation(to: destination)
        }

        let navController = UINavigationController(rootViewController: resultsVC)
        present(navController, animated: true)
    }

    private func startNavigation(to destination: Destination) {
        NavigationManager.shared.startNavigation(to: destination) { [weak self] result in
            switch result {
            case .success(let route):
                self?.showRoute(route)
            case .failure(let error):
                self?.showError(error)
            }
        }
    }

    private func showError(_ error: Error) {
        let alert = UIAlertController(
            title: "Error",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - UISearchBarDelegate

extension MainViewController: UISearchBarDelegate {

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        guard let query = searchBar.text, !query.isEmpty else { return }

        searchBar.resignFirstResponder()

        NavigationManager.shared.search(query: query) { [weak self] results in
            if results.isEmpty {
                self?.showError(NavigationError.noRoute)
            } else {
                self?.showSearchResults(results)
            }
        }
    }
}

// MARK: - MLNMapViewDelegate

extension MainViewController: MLNMapViewDelegate {

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        // Add speed camera markers
        let cameras = SpeedCameraManager.shared.cameras
        for camera in cameras {
            let annotation = MLNPointAnnotation()
            annotation.coordinate = camera.coordinate
            annotation.title = "Speed Camera"
            annotation.subtitle = "\(Int(camera.speedLimit)) km/h"
            mapView.addAnnotation(annotation)
        }
    }

    func mapView(_ mapView: MLNMapView, didUpdate userLocation: MLNUserLocation?) {
        guard let location = userLocation?.location else { return }

        SpeedCameraManager.shared.checkProximity(to: location) { [weak self] camera in
            if let camera = camera {
                self?.showSpeedCameraAlert(camera)
            }
        }
    }

    private func showSpeedCameraAlert(_ camera: SpeedCamera) {
        speedLimitView.setSpeedLimit(Int(camera.speedLimit))
        speedLimitView.isHidden = false

        // Hide after 10 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.speedLimitView.isHidden = true
        }
    }
}

// MARK: - PhoneNavigationDelegate

extension MainViewController: PhoneNavigationDelegate {

    func didUpdateManeuver(_ maneuver: Maneuver) {
        navigationBanner.update(with: maneuver)
    }

    func didApproachSpeedCamera(_ camera: SpeedCamera) {
        showSpeedCameraAlert(camera)
    }

    func didArriveAtDestination() {
        navigationBanner.isHidden = true

        let alert = UIAlertController(
            title: "Arrived",
            message: "You have reached your destination",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - Navigation Banner View

class NavigationBannerView: UIView {

    private let iconImageView = UIImageView()
    private let instructionLabel = UILabel()
    private let distanceLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        backgroundColor = .systemBlue
        layer.cornerRadius = 12

        iconImageView.tintColor = .white
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.translatesAutoresizingMaskIntoConstraints = false

        instructionLabel.textColor = .white
        instructionLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        instructionLabel.numberOfLines = 2
        instructionLabel.translatesAutoresizingMaskIntoConstraints = false

        distanceLabel.textColor = .white
        distanceLabel.font = .systemFont(ofSize: 24, weight: .bold)
        distanceLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconImageView)
        addSubview(instructionLabel)
        addSubview(distanceLabel)

        NSLayoutConstraint.activate([
            iconImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 40),
            iconImageView.heightAnchor.constraint(equalToConstant: 40),

            instructionLabel.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 12),
            instructionLabel.trailingAnchor.constraint(equalTo: distanceLabel.leadingAnchor, constant: -12),
            instructionLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            distanceLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            distanceLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func update(with maneuver: Maneuver) {
        iconImageView.image = UIImage(systemName: maneuver.type.symbolName)
        instructionLabel.text = maneuver.instruction

        let distanceKm = maneuver.distanceRemaining / 1000
        if distanceKm < 1 {
            distanceLabel.text = "\(Int(maneuver.distanceRemaining)) m"
        } else {
            distanceLabel.text = String(format: "%.1f km", distanceKm)
        }
    }
}

// MARK: - Speed Limit View

class SpeedLimitView: UIView {

    private let speedLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        backgroundColor = .white
        layer.cornerRadius = 30
        layer.borderWidth = 4
        layer.borderColor = UIColor.red.cgColor

        speedLabel.textAlignment = .center
        speedLabel.font = .systemFont(ofSize: 20, weight: .bold)
        speedLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(speedLabel)

        NSLayoutConstraint.activate([
            speedLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            speedLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func setSpeedLimit(_ limit: Int) {
        speedLabel.text = "\(limit)"
    }
}

// MARK: - Search Results View Controller

class SearchResultsViewController: UITableViewController {

    private let results: [Destination]
    private let onSelect: (Destination) -> Void

    init(results: [Destination], onSelect: @escaping (Destination) -> Void) {
        self.results = results
        self.onSelect = onSelect
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Search Results"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(dismissResults)
        )
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
    }

    @objc private func dismissResults() {
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return results.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let destination = results[indexPath.row]

        var config = cell.defaultContentConfiguration()
        config.text = destination.name
        config.secondaryText = destination.address
        cell.contentConfiguration = config

        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        onSelect(results[indexPath.row])
    }
}
