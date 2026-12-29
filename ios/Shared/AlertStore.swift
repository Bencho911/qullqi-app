import Foundation

/// Un aviso como lo entregó el iPhone. Se guarda y se manda tal cual: los nombres son los del
/// contrato con el servidor (docs/CONTRATO.md, sección 8) y aquí no se interpreta nada.
struct BankAlert: Codable, Equatable {
    enum Source: String, Codable {
        case notification = "ios_notification"
        case message = "ios_message"
        case share = "ios_share"
        case paste
    }

    enum Flag: String, Codable {
        /// El iPhone escondió el texto: se sabe que llegó, no qué decía.
        case hidden
        /// Traía una clave y se tapó antes de guardar.
        case masked
    }

    /// Con este nombre confirma el servidor que ya lo tiene.
    var id = UUID().uuidString.lowercased()
    var source: Source
    /// «co.nequi.app».
    var app: String?
    /// Por si el identificador llega vacío.
    var appName: String?
    var sender: String?
    var title: String?
    var subtitle: String?
    var text: String?
    /// Cuándo pasó, si se sabe, y cuándo lo mostró el teléfono. En milisegundos enteros.
    var eventAt: Int?
    var postedAt = BankAlert.millis(Date())
    var flags: [Flag] = []

    static func millis(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }
}

/// La cola: un archivo por aviso, para que dos a la vez no se pisen. Cada uno queda cifrado hasta
/// que la persona desbloquea el teléfono por primera vez después de prenderlo.
struct AlertStore {
    static let group = "group.co.inti.app"

    /// La que usa la app. La carpeta del grupo la ve también la extensión de compartir; si falta (con
    /// firma gratuita puede pasar), se guarda en la de la app. Se leen las dos.
    static let shared = AlertStore(roots: [groupRoot, ownRoot].compactMap { $0 })

    static var groupRoot: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("alerts", isDirectory: true)
    }

    private static var ownRoot: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("alerts", isDirectory: true)
    }

    enum Failure: Error { case noFolder }

    private enum Place: String {
        /// Por entregar.
        case pending
        /// Ya los tiene el servidor. Se conservan una semana: si allá se restaura una copia, los pide.
        case sent
        /// El servidor no los aceptó. Salen de la fila para no frenar a los demás y se vuelven a
        /// intentar al abrir Inti.
        case aside
    }

    let roots: [URL]
    private var files: FileManager { FileManager.default }

    /// Primero el disco. Si lanza un error, el aviso NO quedó guardado.
    func append(_ alert: BankAlert) throws {
        let data = try JSONEncoder().encode(alert)
        var failure: Error = Failure.noFolder
        for root in roots {
            do {
                let file = try folder(.pending, in: root)
                    .appendingPathComponent("\(alert.postedAt)-\(alert.id).json")
                try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                return
            } catch {
                failure = error
            }
        }
        throw failure
    }

    /// Lo que falta por entregar, del más viejo al más nuevo.
    func pending() -> [URL] { all(.pending) }

    /// Cuántos faltan, contando los que el servidor no aceptó.
    var pendingCount: Int { all(.pending).count + all(.aside).count }

    /// Solo cuando el servidor lo nombró en su respuesta.
    func markSent(_ file: URL, at now: Date = Date()) {
        move(file, to: .sent, named: "\(BankAlert.millis(now))-\(Self.id(of: file)).json")
    }

    func setAside(_ file: URL) { move(file, to: .aside, named: file.lastPathComponent) }

    func retryAside() {
        for file in all(.aside) { move(file, to: .pending, named: file.lastPathComponent) }
    }

    /// Vuelve a la cola lo que se mandó desde esa hora. Repetirlo no hace daño: el servidor reconoce el `id`.
    func resend(since: Date) {
        for file in all(.sent) where Self.millis(of: file) >= BankAlert.millis(since) {
            move(file, to: .pending, named: file.lastPathComponent)
        }
    }

    func forgetSent(before limit: Date) {
        for file in all(.sent) where Self.millis(of: file) < BankAlert.millis(limit) {
            try? files.removeItem(at: file)
        }
    }

    func eraseAll() {
        for root in roots { try? files.removeItem(at: root) }
    }

    /// El `id` va en el nombre, después de la hora.
    static func id(of file: URL) -> String {
        String(file.deletingPathExtension().lastPathComponent.drop(while: { $0 != "-" }).dropFirst())
    }

    private static func millis(of file: URL) -> Int {
        Int(file.lastPathComponent.prefix(while: { $0 != "-" })) ?? 0
    }

    private func all(_ place: Place) -> [URL] {
        var found: [URL] = []
        for root in roots {
            let folder = root.appendingPathComponent(place.rawValue, isDirectory: true)
            found += (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        return found
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func move(_ file: URL, to place: Place, named name: String) {
        // Cada aviso sigue en la carpeta donde se guardó: la del grupo o la de la app.
        let root = file.deletingLastPathComponent().deletingLastPathComponent()
        guard let folder = try? folder(place, in: root) else { return }
        let target = folder.appendingPathComponent(name)
        // El mismo aviso pudo quedar allí de un envío anterior.
        try? files.removeItem(at: target)
        try? files.moveItem(at: file, to: target)
    }

    private func folder(_ place: Place, in root: URL) throws -> URL {
        let folder = root.appendingPathComponent(place.rawValue, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Los textos del banco no van a la copia de iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var top = root
        try? top.setResourceValues(values)
        return folder
    }
}
