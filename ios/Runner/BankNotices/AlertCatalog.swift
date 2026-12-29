import Foundation

/// Qué apps y qué remitentes son de bancos. Baja del servidor, para que un banco nuevo no espere a que la
/// gente actualice la app; aquí va la copia con que se empieza.
enum AlertCatalog {
    private static var file: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("bank_catalog.json")
    }

    /// Los dos se suman: si a una lista le falta un identificador, el banco se sigue leyendo.
    static var gate: AlertGate {
        let downloaded = saved()
        func list(_ key: String) -> [String] { downloaded[key] as? [String] ?? [] }
        return AlertGate(
            packages: apps.union(list("packages")),
            senders: senders.union(list("senders")),
            names: Set((names + list("senderNames")).map(AlertGate.fold))
        )
    }

    static var version: Int { saved()["version"] as? Int ?? 0 }

    /// Guarda uno más nuevo. `false` si no lo es, o si vino dañado: se sigue con el que había.
    @discardableResult
    static func offer(_ data: Data) -> Bool {
        guard let new = read(data), let number = new["version"] as? Int, number > version,
              new["packages"] is [String], new["senders"] is [String], new["senderNames"] is [String],
              let file
        else { return false }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(
            to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// El enlace del atajo ya armado, si el servidor lo manda. Así se corrige sin publicar otra versión.
    static var shortcut: URL? {
        guard let link = (saved()["iphoneShortcut"] as? String).flatMap(URL.init(string:)),
              link.scheme == "https", link.host == "www.icloud.com", link.path.hasPrefix("/shortcuts/")
        else { return nil }
        return link
    }

    private static func saved() -> [String: Any] {
        guard let file, let data = try? Data(contentsOf: file) else { return [:] }
        return read(data) ?? [:]
    }

    private static func read(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Identificadores de la App Store de Colombia, revisados el 28 de diciembre de 2026.
    private static let apps: Set<String> = [
        "co.com.bancolombia.personas.superapp", "co.com.bancolombia.canalesmoviles.apppyme",
        "co.nequi.app", "com.nu.iphone", "com.bbva.BBVAMovilCO.iphoneos",
        "com.davivienda.daviviendaapp", "com.davivienda.daviplata", "colpatria.live.com",
        "com.bancodebogota.bancamovil", "com.grupoavaloc.bancamovil", "com.grupoavalav.bancamovil",
        "com.grupoavalpo.bancamovil", "com.bancocajasocial.BP", "co.com.bancofalabella.mobile.omc",
        "co.com.lulobank.production", "co.com.bancoagrario.icbanking.v7", "co.com.movii.movii",
        "co.pibank.customers", "com.global66.cards", "com.grability.rappi",
    ]

    /// Los mismos de Android (`assets/capture_catalog.json`).
    private static let senders: Set<String> = [
        "85784", "87400", "85540", "85630", "891333", "891602", "87554", // Bancolombia
        "890270", "890706", "890806", "85954", // Nequi
        "87188", // Davivienda
        "85888", "87718", "898999", // Daviplata
        "85264", "899090", "87850", "899950", // Banco de Bogotá
        "85388", "891069", // AV Villas
        "87227", // Caja Social
        "87884", "890404", // Falabella
        "85676", "87678", "87770", "890038", // Popular
    ]

    private static let names = [
        "Bancolombia", "Mi Bancolombia", "Nequi", "Nu", "Nu Colombia", "BBVA", "BBVA Colombia",
        "Davivienda", "Daviplata", "Banco de Bogotá", "Itaú", "AV Villas", "Banco AV Villas", "AVVillas",
        "Banco Caja Social", "Caja Social", "Lulo bank", "Banco Falabella", "Banco Popular", "Banco de Occidente",
        "DAVIbank", "Scotiabank Colpatria", "Banco Finandina", "Pibank", "MOVii", "dale!", "RappiCard", "RappiPay",
        "Banco Agrario", "Global66",
    ]
}
