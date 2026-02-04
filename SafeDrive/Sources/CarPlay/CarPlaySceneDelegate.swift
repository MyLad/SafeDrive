import CarPlay
import MapLibre
import UIKit

class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {

    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var mapTemplate: CPMapTemplate?
    private var carPlayMapViewController: CarPlayMapViewController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        self.interfaceController = interfaceController
        self.carWindow = window

        let mapVC = CarPlayMapViewController()
        self.carPlayMapViewController = mapVC
        window.rootViewController = mapVC

        let mapTemplate = createMapTemplate()
        self.mapTemplate = mapTemplate

        interfaceController.setRootTemplate(mapTemplate, animated: true, completion: nil)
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

    private func createMapTemplate() -> CPMapTemplate {
        let mapTemplate = CPMapTemplate()
        mapTemplate.mapDelegate = self

        let searchButton = CPBarButton(title: "Search") { [weak self] _ in
            self?.showSearchTemplate()
        }

        let recentsButton = CPBarButton(title: "Recents") { [weak self] _ in
            self?.showRecentsTemplate()
        }

        mapTemplate.leadingNavigationBarButtons = [searchButton]
        mapTemplate.trailingNavigationBarButtons = [recentsButton]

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
            let item = CPListItem(text: destination.name, detailText: destination.address)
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
            case .failure:
                self?.showError()
            }
        }
    }

    private func beginRouteGuidance(route: Route) {
        carPlayMapViewController?.showRoute(route)
    }

    private func showError() {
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

extension CarPlaySceneDelegate: CPMapTemplateDelegate {
    func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        carPlayMapViewController?.pan(direction: direction)
    }

    func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        carPlayMapViewController?.userDidInteract()
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didEndPanGestureWithVelocity velocity: CGPoint) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.carPlayMapViewController?.resumeAutoCenter()
        }
    }
}

extension CarPlaySceneDelegate: CPSearchTemplateDelegate {
    func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText searchText: String, completionHandler: @escaping ([CPListItem]) -> Void) {
        NavigationManager.shared.search(query: searchText) { results in
            let items = results.map { result -> CPListItem in
                let item = CPListItem(text: result.name, detailText: result.address)
                item.userInfo = result
                return item
            }
            completionHandler(items)
        }
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem, completionHandler: @escaping () -> Void) {
        if let destination = item.userInfo as? Destination {
            startNavigation(to: destination)
        }
        completionHandler()
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {}
}

extension CarPlaySceneDelegate: CarPlayNavigationDelegate {
    func didUpdateManeuver(_ maneuver: Maneuver) {}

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

    func didArriveAtDestination() {}
}
