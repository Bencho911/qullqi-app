import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Sin esto, tocar un aviso abre la app en el Inicio en vez de llevar al
    // pago, y los avisos no se ven con la app abierta.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Abre los ajustes de Inti en el teléfono (ver phone_settings.dart).
    let phone = FlutterMethodChannel(
      name: "co.inti.app/telefono",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    phone.setMethodCallHandler { call, result in
      guard call.method == "ajustes" else {
        result(FlutterMethodNotImplemented)
        return
      }
      var address = UIApplication.openSettingsURLString
      if #available(iOS 16.0, *), call.arguments as? String == "avisos" {
        address = UIApplication.openNotificationSettingsURLString
      }
      guard let url = URL(string: address) else {
        result(false)
        return
      }
      UIApplication.shared.open(url) { opened in result(opened) }
    }
  }
}
