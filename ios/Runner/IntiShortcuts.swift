import AppIntents
import Foundation

// Atajos de Inti para la app Atajos, Siri y Spotlight.
//
// Cómo hablan con la app de Flutter:
//  - Los que abren la app dejan la pantalla pedida en la clave
//    `flutter.pending_route` (el prefijo `flutter.` es el que usa el paquete
//    shared_preferences). Al abrirse, la app la lee, navega y la borra.
//  - "¿Cuánto puedo gastar?" no abre la app: lee la foto que la app dejó en
//    `flutter.widget_snapshot` y dice en voz alta lo que trae en `spoken`. La
//    respuesta se arma en la app (lib/features/widgets/domain), donde se prueba.
//
// Nada de esto toca tus cuentas ni sale del teléfono.

private enum IntiPrefs {
    static let pendingRoute = "flutter.pending_route"
    static let snapshotKey = "flutter.widget_snapshot"

    static func setRoute(_ id: String) {
        UserDefaults.standard.set(id, forKey: pendingRoute)
    }

    static func loadSnapshot() -> [String: Any]? {
        guard
            let json = UserDefaults.standard.string(forKey: snapshotKey),
            let data = json.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data)
        else { return nil }
        return object as? [String: Any]
    }

    /// Si la foto es de hoy. `updatedAt` empieza por el día: "2026-10-24T14:45".
    static func isFromToday(_ snapshot: [String: Any]) -> Bool {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        guard let updatedAt = snapshot["updatedAt"] as? String else { return false }
        return updatedAt.hasPrefix(today)
    }
}

@available(iOS 16.0, *)
struct RegistrarGastoIntent: AppIntent {
    static var title: LocalizedStringResource = "Registrar un gasto"
    static var description = IntentDescription("Abre Inti para anotar un gasto.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        IntiPrefs.setRoute("registrar-gasto")
        return .result()
    }
}

@available(iOS 16.0, *)
struct MoverPlataIntent: AppIntent {
    static var title: LocalizedStringResource = "Mover plata"
    static var description = IntentDescription("Abre Inti para mover plata entre tus cuentas.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        IntiPrefs.setRoute("mover-plata")
        return .result()
    }
}

@available(iOS 16.0, *)
struct EscanearFacturaIntent: AppIntent {
    static var title: LocalizedStringResource = "Escanear una factura"
    static var description = IntentDescription("Abre Inti para escanear una factura.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        IntiPrefs.setRoute("escanear-factura")
        return .result()
    }
}

@available(iOS 16.0, *)
struct ProximosPagosIntent: AppIntent {
    static var title: LocalizedStringResource = "Ver próximos pagos"
    static var description = IntentDescription("Abre Inti en lo que vence pronto.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        IntiPrefs.setRoute("pagos")
        return .result()
    }
}

@available(iOS 16.0, *)
struct CuantoPuedoGastarIntent: AppIntent {
    static var title: LocalizedStringResource = "¿Cuánto puedo gastar?"
    static var description = IntentDescription(
        "Te dice lo que tienes disponible para gastar, sin abrir la app."
    )
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let snap = IntiPrefs.loadSnapshot(), let answer = snap["spoken"] as? String else {
            return .result(dialog: "Abre Inti y te digo cuánto puedes gastar.")
        }
        var text = answer
        // Una cifra de otro día nunca se dice como si fuera de hoy.
        if snap["available"] is Int, !IntiPrefs.isFromToday(snap),
           let day = snap["updatedOn"] as? String {
            text += " Es lo que Inti sabía el \(day). Ábrela para ponerte al día."
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

@available(iOS 16.0, *)
struct IntiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CuantoPuedoGastarIntent(),
            phrases: [
                "Cuánto puedo gastar en \(.applicationName)",
                "Ver lo disponible para gastar en \(.applicationName)",
                "Dime lo disponible para gastar en \(.applicationName)",
            ],
            shortTitle: "Ver lo disponible para gastar",
            systemImageName: "sun.horizon.fill"
        )
        AppShortcut(
            intent: RegistrarGastoIntent(),
            phrases: [
                "Registrar un gasto en \(.applicationName)",
                "Anotar un gasto en \(.applicationName)",
            ],
            shortTitle: "Registrar gasto",
            systemImageName: "minus.circle.fill"
        )
        AppShortcut(
            intent: MoverPlataIntent(),
            phrases: [
                "Mover plata en \(.applicationName)",
                "Pasar plata en \(.applicationName)",
            ],
            shortTitle: "Mover plata",
            systemImageName: "arrow.left.arrow.right.circle.fill"
        )
        AppShortcut(
            intent: EscanearFacturaIntent(),
            phrases: [
                "Escanear una factura en \(.applicationName)",
            ],
            shortTitle: "Escanear factura",
            systemImageName: "doc.viewfinder"
        )
        AppShortcut(
            intent: ProximosPagosIntent(),
            phrases: [
                "Mis próximos pagos en \(.applicationName)",
                "Qué vence en \(.applicationName)",
            ],
            shortTitle: "Próximos pagos",
            systemImageName: "calendar"
        )
    }
}
