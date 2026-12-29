import Flutter
import UIKit
import UserNotifications

/// Un paquete que también hace algo al abrir la app, antes de que exista Flutter.
protocol LaunchedPlugin: FlutterPlugin {
  static func appDidLaunch()
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// La lectura de los avisos del banco. Sus archivos entran al proyecto con
  /// ios/scripts/add_bank_notices.rb. Se busca por su nombre para que la app
  /// compile y abra igual sin ellos.
  private let bankNotices =
    NSClassFromString("BankNoticesPlugin") as? LaunchedPlugin.Type

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Sin esto, tocar un aviso abre la app en el Inicio en vez de llevar al
    // pago, y los avisos no se ven con la app abierta.
    UNUserNotificationCenter.current().delegate = self
    bankNotices?.appDidLaunch()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let bankNotices, let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BankNoticesPlugin") {
      bankNotices.register(with: registrar)
    }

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
