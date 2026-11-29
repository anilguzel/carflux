import UIKit
import CarPlay

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var carVC: CarViewController?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        let vc = CarViewController()
        window.rootViewController = vc
        carVC = vc

        let map = CPMapTemplate()
        interfaceController.setRootTemplate(map, animated: false, completion: { _, _ in })
        CarSession.shared.attach(scene: templateApplicationScene, interfaceController: interfaceController,
                                 carVC: vc, mapTemplate: map)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        CarSession.shared.detach()
        carVC = nil
    }
}
