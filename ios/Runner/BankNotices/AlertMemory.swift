import Foundation

/// Algo que la lectura recuerda aparte de los avisos.
struct Remembered<Value> {
    fileprivate static var prefix: String { "bank_alerts." }
    let name: String

    var value: Value? { UserDefaults.standard.object(forKey: Self.prefix + name) as? Value }
    func set(_ value: Value?) { UserDefaults.standard.set(value, forKey: Self.prefix + name) }
}

/// Las horas van en milisegundos, como en el contrato.
enum AlertMemory {
    /// De quién es lo que hay en este teléfono, aunque la lectura esté apagada.
    static let owner = Remembered<String>(name: "owner")
    /// Cuándo se apagó, si se apagó.
    static let stoppedAt = Remembered<Int>(name: "stoppedAt")
    /// La última vez que la automatización oyó una notificación, de la app que fuera.
    static let heardAt = Remembered<Int>(name: "heardAt")
    /// La primera vez que oyó el latido: desde ahí se manda uno cada día.
    static let provenAt = Remembered<Int>(name: "provenAt")
    /// El último aviso de un banco que entró solo, por notificación o por mensaje.
    static let noticeAt = Remembered<Int>(name: "noticeAt")
    /// La última vez que la persona tocó «Probar».
    static let testedAt = Remembered<Int>(name: "testedAt")
    /// Cuántos avisos seguidos han llegado sin texto.
    static let blanks = Remembered<Int>(name: "blanks")
    /// En qué minuto, desde las 10 de la mañana, le toca el latido a este teléfono.
    static let minute = Remembered<Int>(name: "minute")
    /// Ratos sin leer que el servidor todavía no sabe, como van en el latido.
    static let gaps = Remembered<[[String: Any]]>(name: "gaps")
    /// El último latido que recibió el servidor.
    static let beatAt = Remembered<Int>(name: "beatAt")
    /// El último `resendSince` que se atendió.
    static let resent = Remembered<Int>(name: "resent")
    /// Por qué el servidor ya no recibe la credencial. La app pide otra cuando la persona la abra.
    static let rejected = Remembered<String>(name: "rejected")

    /// Entró otra persona, o esta eliminó su cuenta.
    static func forget() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Remembered<Any>.prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
