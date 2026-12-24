import CoreGraphics
import CoreImage
import Flutter
import UIKit
import Vision

public class SecureIdentityFlutterPlugin: NSObject, FlutterPlugin {
  private let visionQueue = DispatchQueue(label: "com.veyra.secure_identity_flutter.vision", qos: .userInitiated)
  private var protectionEnabled = false
  private var blurView: UIVisualEffectView?
  private var secureField: UITextField?
  private weak var protectedWindow: UIWindow?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let visionChannel = FlutterMethodChannel(
      name: "com.veyra.secure_identity_flutter/vision",
      binaryMessenger: registrar.messenger()
    )
    let protectionChannel = FlutterMethodChannel(
      name: "com.veyra.secure_identity_flutter/capture_protection",
      binaryMessenger: registrar.messenger()
    )
    let instance = SecureIdentityFlutterPlugin()
    registrar.addMethodCallDelegate(instance, channel: visionChannel)
    registrar.addMethodCallDelegate(instance, channel: protectionChannel)
  }

  private func activeKeyWindow() -> UIWindow? {
    if #available(iOS 13.0, *) {
      return UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }
    }
    return UIApplication.shared.keyWindow
  }

  private func enableCaptureProtection() {
    guard !protectionEnabled else { return }
    protectionEnabled = true
    if let window = activeKeyWindow() {
      protectedWindow = window
      let field = UITextField()
      field.isSecureTextEntry = true
      field.isUserInteractionEnabled = false
      window.addSubview(field)
      field.centerYAnchor.constraint(equalTo: window.centerYAnchor).isActive = true
      field.centerXAnchor.constraint(equalTo: window.centerXAnchor).isActive = true
      window.layer.superlayer?.addSublayer(field.layer)
      field.layer.sublayers?.last?.addSublayer(window.layer)
      secureField = field
    }
    let nc = NotificationCenter.default
    nc.addObserver(self, selector: #selector(handleWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
    nc.addObserver(self, selector: #selector(handleDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    nc.addObserver(self, selector: #selector(handleScreenCaptureChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
    if UIScreen.main.isCaptured {
      showBlurShield()
    }
  }

  private func disableCaptureProtection() {
    guard protectionEnabled else { return }
    protectionEnabled = false
    NotificationCenter.default.removeObserver(self)
    hideBlurShield()
    secureField?.isSecureTextEntry = false
    secureField?.removeFromSuperview()
    secureField = nil
    protectedWindow = nil
  }

  @objc private func handleWillResignActive() {
    if protectionEnabled { showBlurShield() }
  }

  @objc private func handleDidBecomeActive() {
    if !UIScreen.main.isCaptured { hideBlurShield() }
  }

  @objc private func handleScreenCaptureChanged() {
    if protectionEnabled && UIScreen.main.isCaptured {
      showBlurShield()
    } else {
      hideBlurShield()
    }
  }

  private func showBlurShield() {
    guard blurView == nil, let window = protectedWindow ?? activeKeyWindow() else { return }
    let view = UIVisualEffectView(effect: UIBlurEffect(style: .regular))
    view.frame = window.bounds
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(view)
    blurView = view
  }

  private func hideBlurShield() {
    blurView?.removeFromSuperview()
    blurView = nil
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "enable":
      DispatchQueue.main.async {
        self.enableCaptureProtection()
        result(true)
      }
    case "disable":
      DispatchQueue.main.async {
        self.disableCaptureProtection()
        result(true)
      }
    case "deviceInfo":
      var system = utsname()
      uname(&system)
      let model = withUnsafeBytes(of: &system.machine) { bytes in
        String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
      }
      result([
        "make": "Apple",
        "model": model,
        "osName": "iOS",
        "osVersion": UIDevice.current.systemVersion,
        "appVersion": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
      ])
    case "isRecording":
      DispatchQueue.main.async {
        result(UIScreen.main.isCaptured)
      }
    case "detectFaces":
      guard let args = call.arguments as? [String: Any],
            let frame = Self.parseFrame(args) else {
        result([])
        return
      }
      visionQueue.async {
        let faces = Self.runFaceDetection(frame: frame)
        DispatchQueue.main.async { result(faces) }
      }
    case "recognizeText":
      guard let args = call.arguments as? [String: Any],
            let frame = Self.parseFrame(args) else {
        result(["text": "", "blocks": []])
        return
      }
      visionQueue.async {
        let recognized = Self.runTextRecognition(frame: frame)
        DispatchQueue.main.async { result(recognized) }
      }
    case "closeFaceDetector", "closeTextRecognizer":
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private struct ParsedFrame {
    let cgImage: CGImage
    let orientation: CGImagePropertyOrientation
    let uprightWidth: CGFloat
    let uprightHeight: CGFloat
  }

  private static func parseFrame(_ args: [String: Any]) -> ParsedFrame? {
    guard let typedData = args["bytes"] as? FlutterStandardTypedData,
          let width = args["width"] as? Int,
          let height = args["height"] as? Int,
          let bytesPerRow = args["bytesPerRow"] as? Int,
          width > 0, height > 0, bytesPerRow >= width * 4 else {
      return nil
    }
    let rotationDegrees = (args["rotationDegrees"] as? Int) ?? 0
    let data = typedData.data
    guard data.count >= bytesPerRow * height else { return nil }

    guard let provider = CGDataProvider(data: data as CFData) else { return nil }
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    guard let cgImage = CGImage(
      width: width,
      height: height,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: bytesPerRow,
      space: colorSpace,
      bitmapInfo: bitmapInfo,
      provider: provider,
      decode: nil,
      shouldInterpolate: false,
      intent: .defaultIntent
    ) else {
      return nil
    }

    let orientation: CGImagePropertyOrientation
    let rotated: Bool
    switch rotationDegrees {
    case 90:
      orientation = .right
      rotated = true
    case 180:
      orientation = .down
      rotated = false
    case 270:
      orientation = .left
      rotated = true
    default:
      orientation = .up
      rotated = false
    }

    let uprightW = CGFloat(rotated ? height : width)
    let uprightH = CGFloat(rotated ? width : height)
    return ParsedFrame(
      cgImage: cgImage,
      orientation: orientation,
      uprightWidth: uprightW,
      uprightHeight: uprightH
    )
  }

  private static func runFaceDetection(frame: ParsedFrame) -> [[String: Any]] {
    let request = VNDetectFaceLandmarksRequest()
    let handler = VNImageRequestHandler(
      cgImage: frame.cgImage,
      orientation: frame.orientation,
      options: [:]
    )
    do {
      try handler.perform([request])
    } catch {
      return []
    }
    guard let observations = request.results else { return [] }

    return observations.map { obs in
      let box = obs.boundingBox
      let left = box.origin.x * frame.uprightWidth
      let right = (box.origin.x + box.size.width) * frame.uprightWidth
      let top = (1.0 - box.origin.y - box.size.height) * frame.uprightHeight
      let bottom = (1.0 - box.origin.y) * frame.uprightHeight

      var entry: [String: Any] = [
        "left": Double(left),
        "top": Double(top),
        "right": Double(right),
        "bottom": Double(bottom),
      ]
      // Vision's own yaw is missing or moves in coarse 45-degree jumps with
      // this request, so measure the turn from the nose and eye landmarks, the
      // same way the server does. Positive: nose towards the image's right.
      if let yaw = landmarkYaw(obs, width: frame.uprightWidth, height: frame.uprightHeight) {
        entry["headEulerAngleY"] = yaw
      }
      if let leftEye = obs.landmarks?.leftEye {
        entry["leftEyeOpenProbability"] = eyeOpenProbability(region: leftEye)
      }
      if let rightEye = obs.landmarks?.rightEye {
        entry["rightEyeOpenProbability"] = eyeOpenProbability(region: rightEye)
      }
      return entry
    }
  }

  private static func landmarkYaw(_ obs: VNFaceObservation, width: CGFloat, height: CGFloat) -> Double? {
    let size = CGSize(width: width, height: height)
    guard let landmarks = obs.landmarks,
          let nose = landmarks.nose?.pointsInImage(imageSize: size),
          let leftEye = landmarks.leftEye?.pointsInImage(imageSize: size),
          let rightEye = landmarks.rightEye?.pointsInImage(imageSize: size),
          !nose.isEmpty else { return nil }
    let eyeXs = (leftEye + rightEye).map { $0.x }
    guard let minX = eyeXs.min(), let maxX = eyeXs.max(), maxX - minX > 1 else { return nil }
    let noseX = nose.map { $0.x }.reduce(0, +) / CGFloat(nose.count)
    // 0.085 of the eye span is treated as about 15 degrees.
    return Double((noseX - (minX + maxX) / 2) / (maxX - minX)) * 180.0
  }

  /// Estimates eye-open probability in [0, 1] from Apple Vision's eye contour
  /// bounding aspect ratio (height / width). Open eyes typically measure ~0.26–0.42;
  /// closed/blinking eyes drop below ~0.16.
  private static func eyeOpenProbability(region: VNFaceLandmarkRegion2D) -> Double {
    let pts = region.normalizedPoints
    guard pts.count >= 4 else { return 0.85 }
    var minX = pts[0].x
    var maxX = pts[0].x
    var minY = pts[0].y
    var maxY = pts[0].y
    for p in pts {
      if p.x < minX { minX = p.x }
      if p.x > maxX { maxX = p.x }
      if p.y < minY { minY = p.y }
      if p.y > maxY { maxY = p.y }
    }
    let width = maxX - minX
    guard width > 0.0001 else { return 0.85 }
    let ratio = Double((maxY - minY) / width)
    // Map ratio [0.10 .. 0.30] linearly to [0.0 .. 1.0]
    let normalized = (ratio - 0.10) / 0.20
    return min(1.0, max(0.0, normalized))
  }

  private static func runTextRecognition(frame: ParsedFrame) -> [String: Any] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .fast
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]

    let handler = VNImageRequestHandler(
      cgImage: frame.cgImage,
      orientation: frame.orientation,
      options: [:]
    )
    do {
      try handler.perform([request])
    } catch {
      return ["text": "", "blocks": []]
    }
    guard let observations = request.results else {
      return ["text": "", "blocks": []]
    }

    var allLines: [String] = []
    var blocks: [[String: Any]] = []
    for obs in observations {
      guard let topCandidate = obs.topCandidates(1).first else { continue }
      let line = topCandidate.string
      if line.isEmpty { continue }
      allLines.append(line)
      let box = obs.boundingBox
      blocks.append([
        "text": line,
        "left": Double(box.origin.x * frame.uprightWidth),
        "top": Double((1.0 - box.origin.y - box.size.height) * frame.uprightHeight),
        "right": Double((box.origin.x + box.size.width) * frame.uprightWidth),
        "bottom": Double((1.0 - box.origin.y) * frame.uprightHeight),
      ])
    }
    return [
      "text": allLines.joined(separator: "\n"),
      "blocks": blocks,
    ]
  }
}
