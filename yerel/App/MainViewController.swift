// Capacitor'ın varsayılan görünüm denetleyicisi + Kumandam'a özel eklentinin kaydı.
// SceneDelegate / Main.storyboard bu sınıfa kurulum.sh tarafından çevrilir.
import Capacitor
import UIKit

class MainViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(TVSoketPlugin())
    }
}
