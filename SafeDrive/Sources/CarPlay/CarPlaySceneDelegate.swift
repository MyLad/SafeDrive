import CarPlay
import MapLibre
import MapLibreNavigation

class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {

    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var mapTemplate: CPMapTemplate?
    private var carPlayMapViewController: CarPlayMapViewController?

    // MARK: - CPTemplateApplicationSceneDelegate

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        self.interfaceController = interfaceController
        self.carWindow = window

        // Create the map view controller for CarPlay
        let mapVC = CarPlayMapViewController()
        self.carPlayMapViewController = mapVC
        window.rootViewController = mapVC

        // Create and configure the map template
        let mapTemplate = createMapTemplate()
        self.mapTemplate = mapTemplate

        interfaceController.setRootTemplate(mapTemplate, animated: true, completion: nil)

        // Start receiving navigation updates
        NavigationManager.shared.carPlayDelegate = self
        NavigationManager.shared.startUpdatingLocation()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController,
        from window: CPWindow
    ) {
        self.interfaceController = nil
        self.carWindow = nil
        self.mapTemplate = nil
        self.carPlayMapViewController = nil

        NavigationManager.shared.carPlayDelegate = nil
    }

    // MARK: - Template Creation

    private func createMapTemplate() -> CPMapTemplate {
        let mapTemplate = CPMapTemplate()
        mapTemplate.mapDelegate = self

        // Add navigation bar buttons
        let searchButton = CPBarButton(title: "Search") { [weak self] _ in
            self?.showSearchTemplate()
        }

        let recentsButton = CPBarButton(title: "Recents") { [weak self] _ in
            self?.showRecentsTemplate()
        }

        mapTemplate.leadingNavigationBarButtons = [searchButton]
        mapTemplate.trailingNavigationBarButtons = [recentsButton]

        // Add map buttons
        let zoomInButton = CPMapButton { [weak self] _ in
            self?.carPlayMapViewController?.zoomIn()
        }
        zoomInButton.image = UIImage(systemName: "plus.magnifyingglass")

        let zoomOutButton = CPMapButton { [weak self] _ in
            self?.carPlayMapViewController?.zoomOut()
        }
        zoomOutButton.image = UIImage(systemName: "minus.magnifyingglass")

        let centerButton = CPMapButton { [weak self] _ in
            self?.carPlayMapViewController?.centerOnUser()
        }
        centerButton.image = UIImage(systemName: "location.fill")

        mapTemplate.mapButtons = [zoomInButton, zoomOutButton, centerButton]

        return mapTemplate
    }

    private func showSearchTemplate() {
        let searchTemplate = CPSearchTemplate()
        searchTemplate.delegate = self
        interfaceController?.pushTemplate(searchTemplate, animated: true, completion: nil)
    }

    private func showRecentsTemplate() {
        let recents = NavigationManager.shared.recentDestinations

        let items = recents.map { destination -> CPListItem in
            let item = CPListItem(
                text: destination.name,
                detailText: destination.address
            )
            item.handler = { [weak self] _, completion in
                self?.startNavigation(to: destination)
                completion()
            }
            return item
        }

        let section = CPListSection(items: items)
        let listTemplate = CPListTemplate(title: "Recent Destinations", sections: [section])

        interfaceController?.pushTemplate(listTemplate, animated: true, completion: nil)
    }

    private func startNavigation(to destination: Destination) {
        interfaceController?.popToRootTemplate(animated: true, completion: nil)

        NavigationManager.shared.startNavigation(to: destination) { [weak self] result in
            switch result {
            case .success(let route):
                self?.beginRouteGuidance(route: route)
            case .failure(let error):
                self?.showError(error)
            }
        }
    }

    private func beginRouteGuidance(route: Route) {
        guard let mapTemplate = mapTemplate else { return }

        let trip = CPTrip(
            origin: MKMapItem(placemark: MKPlacemark(coordinate: route.origin)),
            destination: MKMapItem(placemark: MKPlacemark(coordinate: route.destination)),
            routeChoices: [route.toCPRouteChoice()]
        )

        mapTemplate.startNavigationSession(for: trip)
        carPlayMapViewController?.showRoute(route)
    }

    private func showError(_ error: Error) {
        let alert = CPAlertTemplate(
            titleVariants: ["Navigation Error"],
            actions: [
                CPAlertAction(title: "OK", style: .default) { [weak self] _ in
                    self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                }
            ]
        )
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }
}

// MARK: - CPMapTemplateDelegate

extension CarPlaySceneDelegate: CPMapTemplateDelegate {

    func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        carPlayMapViewController?.pan(direction: direction)
    }

    func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        carPlayMapViewController?.userDidInteract()
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didEndPanGestureWithVelocity velocity: CGPoint) {
        // Resume auto-centering after delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.carPlayMapViewController?.resumeAutoCenter()
        }
    }

    func mapTemplate(
        _ mapTemplate: CPMapTemplate,
        selectedPreviewFor trip: CPTrip,
        using routeChoice: CPRouteChoice
    ) {
        // Preview selected route
        if let route = routeChoice.userInfo as? Route {
            carPlayMapViewController?.previewRoute(route)
        }
    }

    func mapTemplate(
        _ mapTemplate: CPMapTemplate,
        startedTrip trip: CPTrip,
        using routeChoice: CPRouteChoice
    ) {
        if let route = routeChoice.userInfo as? Route {
            NavigationManager.shared.activeRoute = route
            carPlayMapViewController?.showRoute(route)
        }
    }
}

// MARK: - CPSearchTemplateDelegate

extension CarPlaySceneDelegate: CPSearchTemplateDelegate {

    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        updatedSearchText searchText: String,
        completionHandler: @escaping ([CPListItem]) -> Void
    ) {
        NavigationManager.shared.search(query: searchText) { results in
            let items = results.map { result -> CPListItem in
                let item = CPListItem(
                    text: result.name,
                    detailText: result.address
                )
                item.userInfo = result
                return item
            }
            completionHandler(items)
        }
    }

    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        selectedResult item: CPListItem,
        completionHandler: @escaping () -> Void
    ) {
        if let destination = item.userInfo as? Destination {
            startNavigation(to: destination)
        }
        completionHandler()
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
        // Handle search button press
    }
}

// MARK: - CarPlayNavigationDelegate

extension CarPlaySceneDelegate: CarPlayNavigationDelegate {

    func didUpdateManeuver(_ maneuver: Maneuver) {
        guard let mapTemplate = mapTemplate,
              let session = mapTemplate.currentNavigationSession else { return }

        let estimates = CPTravelEstimates(
            distanceRemaining: Measurement(value: maneuver.distanceRemaining, unit: .meters),
            timeRemaining: maneuver.timeRemaining
        )

        session.updateEstimates(estimates, for: mapTemplate.tripEstimateStyle)
    }

    func didApproachSpeedCamera(_ camera: SpeedCamera) {
        let alert = CPNavigationAlert(
            titleVariants: ["Speed Camera Ahead"],
            subtitleVariants: ["\(Int(camera.speedLimit)) km/h limit"],
            image: UIImage(systemName: "camera.fill"),
            primaryAction: CPAlertAction(title: "OK", style: .default) { _ in },
            secondaryAction: nil,
            duration: 5
        )

        mapTemplate?.present(navigationAlert: alert, animated: true)
        carPlayMapViewController?.highlightSpeedCamera(camera)
    }

    func didArriveAtDestination() {
        mapTemplate?.currentNavigationSession?.finishTrip()
    }
}
