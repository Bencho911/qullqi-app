import Flutter
import UIKit
import UserNotifications

/// Lo que la app le pide a la lectura (lib/features/bank_notices/data/bank_notice_reader.dart). El atajo no
/// necesita nada de esto: guarda y entrega con Inti cerrada.
///
/// AppDelegate la busca por su nombre: si cambia, cambia allá.
@objc(BankNoticesPlugin)
final class BankNoticesPlugin: NSObject, LaunchedPlugin {
    private let channel: FlutterMethodChannel

    private init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
    }

    // MARK: - Al abrir la app

    /// También corre cuando iOS la abre en segundo plano para el atajo.
    static func appDidLaunch() {
        AlertRefresh.register()
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil
        ) { _ in
            guard AlertSettings.isOn else { return }
            // Ya abrió Inti, que era lo que pedía el latido que nadie oyó.
            AlertHealth.clear()
            // Alguien pudo dar el permiso de mostrar notificaciones: antes de eso, iOS no programa nada.
            AlertHealth.schedule()
            Task {
                await AlertHealth.recheck()
                await AlertUploader.shared.drainAll()
            }
        }
        guard AlertSettings.isOn else { return }
        AlertHealth.schedule()
        DispatchQueue.global(qos: .utility).async { AlertRefresh.schedule() }
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "co.inti.app/avisos", binaryMessenger: registrar.messenger())
        let plugin = BankNoticesPlugin(channel: channel)
        registrar.addMethodCallDelegate(plugin, channel: channel)
        registrar.addApplicationDelegate(plugin)
        registrar.register(PasteButtonFactory(messenger: registrar.messenger()), withId: PasteButton.viewType)
        NotificationCenter.default.addObserver(
            plugin, selector: #selector(delivered(_:)), name: .bankAlertsDelivered, object: nil)
    }

    @objc private func delivered(_ note: Notification) {
        let count = note.object as? Int ?? 0
        DispatchQueue.main.async { self.channel.invokeMethod("entregado", arguments: count) }
    }

    /// El latido con Inti a la vista. Sin esto iOS no lo muestra, y la automatización no lo oye.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Las demás las atiende el paquete de los recordatorios.
        guard [AlertHealth.beatId, AlertHealth.testId].contains(notification.request.identifier) else { return }
        completionHandler(.list)
    }

    /// Tocó el latido porque no se borró: abre Inti, que dice cómo arreglarlo.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = response.notification.request.identifier
        guard [AlertHealth.beatId, AlertHealth.testId].contains(id) else { return }
        completionHandler()
    }

    // MARK: - Lo que pide la app

    private enum Failure: Error { case missingArgument, keychain, notSaved }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        Task { @MainActor in
            do {
                result(try await self.answer(call))
            } catch {
                result(FlutterError(code: "lector", message: "\(error)", details: nil))
            }
        }
    }

    @MainActor
    private func answer(_ call: FlutterMethodCall) async throws -> Any? {
        let arguments = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "estado":
            return await state()
        case "permiso":
            return await openShortcuts()
        case "vincular":
            try link(arguments)
            return nil
        case "desvincular":
            return await stop(erase: arguments["erase"] as? Bool ?? false)
        case "probar":
            await AlertHealth.test()
            return await state()
        case "catalogo":
            if let json = call.arguments as? String { AlertCatalog.offer(Data(json.utf8)) }
            return AlertCatalog.version
        case "pegar":
            return try keep(call.arguments as? String ?? "")
        default:
            return FlutterMethodNotImplemented
        }
    }

    /// Empieza a leer para esa persona. Si lo que hay es de otra, primero se borra.
    private func link(_ arguments: [String: Any]) throws {
        guard let server = arguments["server"] as? String, let device = arguments["device"] as? String,
              let secret = arguments["secret"] as? String, let owner = arguments["owner"] as? String
        else { throw Failure.missingArgument }
        if AlertMemory.owner.value != owner { forget() }

        let address = server.hasSuffix("/") ? String(server.dropLast()) : server
        guard CaptureLink(server: address, device: device, secret: secret).save() else { throw Failure.keychain }
        // El servidor no reconoció la credencial de antes: pudo perder lo último. Lo repetido no hace daño.
        if AlertMemory.rejected.value != nil { AlertStore.shared.resend(since: .distantPast) }
        AlertMemory.rejected.set(nil)
        AlertMemory.owner.set(owner)
        // El servidor todavía no sabe cómo va este teléfono.
        AlertMemory.beatAt.set(nil)
        if !AlertSettings.isOn {
            let now = BankAlert.millis(Date())
            if let stopped = AlertMemory.stoppedAt.value, AlertMemory.noticeAt.value != nil {
                AlertHealth.addGap(from: stopped, to: now, why: "off")
            }
            AlertMemory.stoppedAt.set(nil)
            AlertSettings.isOn = true
            // Vuelve alguien que ya la tenía andando: pudo apagarla entre tanto, así que se prueba otra vez.
            if AlertMemory.provenAt.value != nil { Task { await AlertHealth.test() } }
        }
        AlertHealth.schedule()
        AlertRefresh.schedule()
        Task { await AlertUploader.shared.drainAll() }
    }

    /// Deja de guardar de una vez, aunque la persona cierre la app a la mitad. Después intenta entregar lo que
    /// falte y, si no sale, se queda en el teléfono a su nombre: devuelve cuántos son.
    private func stop(erase: Bool) async -> Int {
        let wasOn = AlertSettings.isOn
        AlertSettings.isOn = false
        AlertHealth.stop()
        AlertRefresh.cancel()
        if erase {
            forget()
            return 0
        }
        if wasOn {
            AlertMemory.stoppedAt.set(BankAlert.millis(Date()))
            await AlertUploader.shared.drain(seconds: 5)
        }
        CaptureLink.erase()
        return AlertStore.shared.pendingCount
    }

    /// Primero se suelta la credencial: desde ahí no sale nada, aunque borrar falle.
    private func forget() {
        AlertSettings.isOn = false
        CaptureLink.erase()
        AlertStore.shared.eraseAll()
        AlertMemory.forget()
    }

    private func state() async -> [String: Any] {
        let isOn = AlertSettings.isOn
        var state: [String: Any] = [
            "support": Self.support,
            "pending": isOn ? AlertStore.shared.pendingCount : 0,
            "gaps": AlertMemory.gaps.value?.count ?? 0,
            "covered": AlertMemory.blanks.value ?? 0,
            "catalogVersion": AlertCatalog.version,
        ]
        state["status"] = await AlertHealth.status().rawValue
        state["owner"] = isOn ? AlertMemory.owner.value : nil
        state["rejected"] = AlertMemory.rejected.value
        state["checkedAt"] = [AlertMemory.heardAt.value, AlertMemory.testedAt.value].compactMap { $0 }.max()
        state["noticeAt"] = AlertMemory.noticeAt.value
        return state
    }

    /// Qué deja leer este iPhone. Las notificaciones de otras apps, desde iOS 27. Los mensajes de texto, desde
    /// iOS 17: en iOS 16 Atajos pide confirmar cada uno, y antes no se puede.
    private static var support: String {
        if #available(iOS 27.0, *) { return "yes" }
        if #available(iOS 17.0, *) { return "messages_only" }
        return "by_hand"
    }

    /// La automatización se enciende en Atajos: Inti no puede crearla ni encenderla. Abre el atajo ya armado
    /// si el servidor mandó su enlace; si no, la app Atajos.
    @MainActor
    private func openShortcuts() async -> Bool {
        var links = [URL(string: "shortcuts://")].compactMap { $0 }
        // En iOS 26 y anteriores la automatización no viaja en el enlace: se arma a mano.
        if #available(iOS 27.0, *), let shortcut = AlertCatalog.shortcut { links.insert(shortcut, at: 0) }
        for link in links {
            if await UIApplication.shared.open(link) { return true }
        }
        return false
    }

    /// Un aviso que faltó y la persona pegó. `false` si no hay nada que guardar: está vacío o es solo una clave.
    private func keep(_ text: String) throws -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AlertSettings.isOn, let safe = AlertCatalog.gate.keep(BankAlert(source: .paste, text: text))
        else { return false }
        do { try AlertStore.shared.append(safe) } catch { throw Failure.notSaved }
        Task { await AlertUploader.shared.drainAll() }
        return true
    }
}
