import AppIntents
import CryptoKit
import Foundation

// CUIDADO: el nombre del tipo, su identificador y los nombres de los parámetros quedan grabados en los
// atajos que la gente ya instaló. Cambiar uno los daña sin avisar. Se puede agregar otro parámetro, opcional.
//
// No devuelve nada, ni valor ni diálogo: iOS preguntaría «¿Permitir que genere…?», y con el teléfono
// bloqueado nadie puede contestar. Ese aviso se perdería.

/// Recibe de la app Atajos lo que avisó un banco y lo deja en la cola. No abre Inti ni interpreta nada.
@available(iOS 16.0, *)
struct SaveBankAlertIntent: AppIntent {
    static let persistentIdentifier = "SaveBankAlertIntent"
    static let title: LocalizedStringResource = "Guardar aviso del banco"
    static let description = IntentDescription(
        "Le pasa a Inti lo que te avisa tu banco para anotar el movimiento. No abre la app."
    )

    // Con el teléfono bloqueado y sin abrir Inti. Son los valores de fábrica: se escriben para que nadie
    // los cambie sin querer.
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    // Todos son opcionales: si uno obligatorio llega vacío, Atajos lo pide en la pantalla y se queda esperando.
    @Parameter(title: "Texto", inputConnectionBehavior: .connectToPreviousIntentResult)
    var body: String?
    @Parameter(title: "Título")
    var alertTitle: String?
    @Parameter(title: "Subtítulo")
    var alertSubtitle: String?
    @Parameter(title: "App")
    var appName: String?
    @Parameter(title: "Identificador de la app")
    var appId: String?
    @Parameter(title: "Remitente")
    var sender: String?
    @Parameter(title: "Fecha")
    var receivedAt: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Guardar en Inti el aviso \(\.$body)") {
            \.$alertTitle
            \.$alertSubtitle
            \.$appName
            \.$appId
            \.$sender
            \.$receivedAt
        }
    }

    func perform() async throws -> some IntentResult {
        // La persona cerró la sesión o apagó la lectura. El atajo sigue corriendo, pero no se guarda nada.
        guard AlertSettings.isOn else { return .result() }

        let alert = received()
        // La que sea, hasta un recordatorio de Inti: prueba que la automatización sigue encendida.
        if alert.app != nil || alert.appName != nil { AlertHealth.noteAlive() }

        if AlertHealth.isBeat(alert) {
            AlertHealth.noteBeat()
        } else if alert.app == Bundle.main.bundleIdentifier || alert.appName == "Inti" {
            // Un recordatorio de Inti: guardarlo sería anotarse a sí misma. Pero la oyó.
            AlertHealth.clear()
            return .result()
        } else if let safe = AlertCatalog.gate.keep(alert) {
            // Primero el disco, después la red. Si no se puede guardar, el atajo falla a la vista.
            do { try AlertStore.shared.append(safe) } catch { throw SaveAlertError.notSaved }
            AlertHealth.noteSaved(safe)
        } else {
            return .result() // No es de un banco, o es solo una clave.
        }
        await AlertUploader.shared.drain()
        AlertRefresh.schedule()
        return .result()
    }

    /// Lo que entregó Atajos, con los nombres del contrato.
    private func received(now: Date = Date()) -> BankAlert {
        // A mano se puede conectar cualquier fecha: solo sirve si es la de un aviso que acaba de llegar.
        let shown = receivedAt.flatMap { (-86_400...300).contains($0.timeIntervalSince(now)) ? $0 : nil }
        var alert = BankAlert(
            source: .notification,
            app: Self.clean(appId),
            appName: Self.clean(appName),
            sender: Self.clean(sender),
            title: Self.clean(alertTitle),
            subtitle: Self.clean(alertSubtitle),
            text: Self.clean(body),
            eventAt: BankAlert.millis(shown ?? now),
            postedAt: BankAlert.millis(shown ?? now)
        )
        if alert.app == "com.apple.MobileSMS" {
            // Un mensaje de texto visto como notificación: el título es quien lo mandó.
            alert.source = .message
            alert.sender = alert.sender ?? alert.title
            alert.title = nil
        } else if alert.app == nil && alert.appName == nil {
            alert.source = .message
        }
        // Dos atajos con la misma app entregan el mismo aviso dos veces: con la hora exacta dan el mismo
        // `id` y el servidor lo cuenta una vez. Sin milésimas no: dos pasajes iguales en un minuto son dos.
        if shown != nil, alert.postedAt % 1000 != 0 { alert.id = Self.mark(alert) }
        return alert
    }

    /// Sin espacios a los lados, con las tildes escritas de una sola forma, y sin lo que podría trabar la cola:
    /// nulos y textos sin fin.
    private static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let clean = String(text.precomposedStringWithCanonicalMapping.prefix(4_000))
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func mark(_ alert: BankAlert) -> String {
        let parts = [alert.source.rawValue, alert.app, alert.sender, alert.title, alert.subtitle, alert.text]
        let whole = parts.map { $0 ?? "" }.joined(separator: "\u{1F}") + "\u{1F}\(alert.postedAt)"
        return SHA256.hash(data: Data(whole.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

@available(iOS 16.0, *)
enum SaveAlertError: Error, CustomLocalizedStringResourceConvertible {
    case notSaved

    var localizedStringResource: LocalizedStringResource {
        "Inti no pudo guardar este aviso de tu banco. Ábrela y registra el movimiento a mano."
    }
}
