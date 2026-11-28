import CoreMotion
import Flutter
import UIKit
import simd

final class CardMotionStream: NSObject, FlutterStreamHandler {
  private let motion = CMMotionManager()
  private var sink: FlutterEventSink?
  private var reference: simd_quatd?
  private var orientation: UIInterfaceOrientation = .unknown
  private var generation = 0

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(deactivated), name: UIScene.willDeactivateNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(activated), name: UIScene.didActivateNotification, object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    motion.stopDeviceMotionUpdates()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    stop()
    sink = events
    start()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    sink = nil
    return nil
  }

  @objc private func deactivated(_ notification: Notification) { stop() }
  @objc private func activated(_ notification: Notification) { start() }

  private func stop() {
    generation += 1
    motion.stopDeviceMotionUpdates()
    reference = nil
    orientation = .unknown
  }

  private func start() {
    guard sink != nil, activeScene() != nil, motion.isDeviceMotionAvailable,
      !motion.isDeviceMotionActive else { return }
    generation += 1
    let ticket = generation
    motion.deviceMotionUpdateInterval = 1.0 / 30.0
    motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] sample, error in
      guard let self = self, self.generation == ticket else { return }
      if error != nil {
        self.stop()
        self.sink?([0.0, 0.0])
      } else if let sample = sample, let scene = self.activeScene() {
        self.send(sample.attitude, in: scene)
      }
    }
  }

  private func activeScene() -> UIWindowScene? {
    UIApplication.shared.connectedScenes.first {
      $0.activationState == .foregroundActive
    } as? UIWindowScene
  }

  private func send(_ attitude: CMAttitude, in scene: UIWindowScene) {
    let currentOrientation: UIInterfaceOrientation
    if #available(iOS 26.0, *) {
      currentOrientation = scene.effectiveGeometry.interfaceOrientation
    } else {
      currentOrientation = scene.interfaceOrientation
    }
    let q = attitude.quaternion
    let current = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)
    guard let reference = reference, orientation == currentOrientation else {
      self.reference = current
      orientation = currentOrientation
      sink?([0.0, 0.0])
      return
    }
    // Ignore rotation in the plane of the screen. Use the change in its normal.
    let normal = (reference.inverse * current).act(SIMD3<Double>(0, 0, 1))
    let screen: (Double, Double)
    switch orientation {
    case .landscapeLeft: screen = (normal.y, normal.x)
    case .landscapeRight: screen = (-normal.y, -normal.x)
    case .portraitUpsideDown: screen = (-normal.x, normal.y)
    default: screen = (normal.x, -normal.y)
    }
    sink?([screen.0 / 0.34, screen.1 / 0.34])
  }
}
