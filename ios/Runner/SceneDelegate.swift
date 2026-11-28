import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var shield: UIView?
  private var observers: [NSObjectProtocol] = []
  override init() {
    super.init()
    observers.append(NotificationCenter.default.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { [weak self] note in
      guard let self = self, let scene = note.object as? UIScene, scene === self.window?.windowScene else { return }
      self.cover()
    })
    observers.append(NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { [weak self] note in
      guard let self = self, let scene = note.object as? UIScene, scene === self.window?.windowScene else { return }
      self.shield?.removeFromSuperview(); self.shield = nil
    })
  }
  deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
  private func cover() {
    shield?.removeFromSuperview()
    if let window = window {
      let view = UIView(frame: window.bounds)
      view.backgroundColor = .systemGroupedBackground
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.addSubview(view); shield = view
    }
  }
}
