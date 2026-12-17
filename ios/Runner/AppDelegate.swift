import Flutter
import Photos
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let visionChannel = FlutterMethodChannel(
      name: "id.mfxnan.reclip/vision",
      binaryMessenger: messenger
    )

    visionChannel.setMethodCallHandler { call, result in
      guard call.method == "detectFaceCenterX",
            let args = call.arguments as? [String: Any],
            let path = args["path"] as? String else {
        result(nil)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let centerX = Self.detectNormalizedFaceCenterX(imagePath: path)
        DispatchQueue.main.async {
          result(centerX)
        }
      }
    }

    let mediaChannel = FlutterMethodChannel(
      name: "id.mfxnan.reclip/media",
      binaryMessenger: messenger
    )

    mediaChannel.setMethodCallHandler { call, result in
      guard call.method == "saveToGallery",
            let args = call.arguments as? [String: Any],
            let path = args["path"] as? String else {
        result(FlutterError(code: "INVALID_ARGS", message: "path is required", details: nil))
        return
      }
      let fileUrl = URL(fileURLWithPath: path)
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async {
            result(FlutterError(code: "PERMISSION_DENIED", message: "Izin Foto ditolak.", details: nil))
          }
          return
        }
        PHPhotoLibrary.shared().performChanges({
          PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileUrl)
        }) { success, error in
          DispatchQueue.main.async {
            if success {
              result("saved")
            } else {
              result(FlutterError(code: "GALLERY_ERROR", message: error?.localizedDescription, details: nil))
            }
          }
        }
      }
    }
  }

  private static func detectNormalizedFaceCenterX(imagePath: String) -> Double? {
    guard let image = UIImage(contentsOfFile: imagePath),
          let cgImage = image.cgImage else {
      return nil
    }
    let request = VNDetectFaceRectanglesRequest()
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    do {
      try handler.perform([request])
      guard let firstFace = request.results?.first else {
        return nil
      }
      return Double(min(max(firstFace.boundingBox.midX, 0.0), 1.0))
    } catch {
      return nil
    }
  }
}
