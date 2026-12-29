import Foundation

/// Si la persona tiene la lectura encendida. Apagada, o con la sesión cerrada, no se guarda nada: la
/// automatización sigue corriendo en Atajos y Inti no la puede apagar.
enum AlertSettings {
    private static let key = "bank_alerts.on"

    /// Manda la app; la extensión de compartir solo ve la copia que se le deja en el grupo.
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            UserDefaults(suiteName: AlertStore.group)?.set(newValue, forKey: key)
        }
    }

    static var isOnForShare: Bool {
        UserDefaults(suiteName: AlertStore.group)?.bool(forKey: key) ?? false
    }
}
