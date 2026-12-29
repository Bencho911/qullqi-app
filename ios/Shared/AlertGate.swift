import Foundation

/// El filtro. Corre antes de guardar: lo que no es de un banco no toca el disco, y las claves van
/// tapadas. Ante la duda se guarda, y el servidor decide.
///
/// Las reglas y las expresiones son las de Android (`capture/Catalog.kt`), para que un mensaje se trate
/// igual en los dos. Los casos están en `ios/RunnerTests/avisos_ejemplos.json`.
struct AlertGate {
    var packages: Set<String>
    var senders: Set<String>
    /// Como los deja `fold`: «bancolombia».
    var names: Set<String>

    /// Conversaciones con personas. No se guardan aunque hablen de plata y alguien las elija en Atajos.
    private static let chats: Set<String> = [
        "net.whatsapp.WhatsApp", "net.whatsapp.WhatsAppSMB", "ph.telegra.Telegraph",
        "com.facebook.Messenger", "com.burbn.instagram", "org.whispersystems.signal",
    ]

    /// Lo que se puede guardar de este aviso, con las claves tapadas; `nil` si no es de un banco o es
    /// solo una clave.
    func keep(_ alert: BankAlert) -> BankAlert? {
        let parts = [alert.title, alert.subtitle, alert.text].map { $0 ?? "" }
        if isBlank(parts, appName: alert.appName) {
            // Llegó, y el iPhone escondió qué decía: se guarda la hora, para preguntarle a la persona.
            guard isKnown(alert) else { return nil }
            var hidden = alert
            hidden.title = nil
            hidden.subtitle = nil
            hidden.text = nil
            hidden.flags = [.hidden]
            return hidden
        }

        let whole = parts.joined(separator: "\n")
        let seen = Self.plain(whole)
        let money = Self.money.matches(seen)
        let moves = Self.moves.matches(seen)
        guard isFromBank(alert, looksLikeOne: moves && (money || namesBank(seen))) else { return nil }

        let safe = Self.maskSecrets(whole)
        guard safe != whole else { return alert }
        // Con plata o con un movimiento nunca se bota: la clave va tapada y el servidor decide qué es.
        guard money || moves else { return nil }

        // Tapar no cambia los largos: cada parte sale de donde estaba.
        let units = Array(safe.utf16)
        var at = 0
        let clean = parts.map { part -> String? in
            let end = at + part.utf16.count
            defer { at = end + 1 }
            return part.isEmpty ? nil : String(decoding: units[at..<end], as: UTF16.self)
        }
        var masked = alert
        masked.title = clean[0]
        masked.subtitle = clean[1]
        masked.text = clean[2]
        masked.flags = [.masked]
        return masked
    }

    private func isFromBank(_ alert: BankAlert, looksLikeOne: Bool) -> Bool {
        switch alert.source {
        case .share, .paste:
            return true // Lo escogió la persona.
        case .notification:
            // Las apps se eligen en Atajos: una que no está en la lista puede ser un banco nuevo.
            return isKnown(alert) || looksLikeOne && !Self.chats.contains(alert.app ?? "")
        case .message:
            return isKnown(alert) || looksLikeOne && couldBeBank(alert.sender)
        }
    }

    private func isKnown(_ alert: BankAlert) -> Bool {
        if alert.source == .message { return senders.contains(Self.digits(alert.sender)) }
        return packages.contains(alert.app ?? "") || names.contains(Self.fold(alert.appName ?? ""))
    }

    /// Un número corto que no está en la lista, o un contacto que se llama como un banco. Un celular o un
    /// contacto cualquiera es una persona, y no se guarda. Vacío: Atajos no dijo quién lo mandó.
    private func couldBeBank(_ sender: String?) -> Bool {
        let digits = Self.digits(sender)
        if digits.isEmpty || names.contains(Self.fold(sender ?? "")) { return true }
        return (5...6).contains(digits.count) && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// «Nu» también es el comienzo de muchas palabras: en un texto solo se buscan los nombres más largos.
    private func namesBank(_ seen: String) -> Bool {
        let long = names.filter { $0.count > 3 }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return !long.isEmpty && Pattern("\\b(?:\(long))\\b").matches(seen)
    }

    /// Con «Previsualizar: Nunca» no llega nada, o llega solo «Notificación» o el nombre de la app.
    private func isBlank(_ parts: [String], appName: String?) -> Bool {
        let empty = ["", "notificacion", "notification", Self.fold(appName ?? "")]
        return parts.map(Self.fold).allSatisfy { empty.contains($0) || names.contains($0) }
    }

    private static func digits(_ sender: String?) -> String {
        (sender ?? "").filter { $0.isLetter || $0.isNumber }
    }
}

// MARK: - Las expresiones

extension AlertGate {
    /// Una expresión fija. Se aplica sobre `plain(…)`: sin tildes ni mayúsculas.
    struct Pattern {
        private let regex: NSRegularExpression

        init(_ pattern: String) {
            // Todas tienen prueba: una mal escrita no llega a un teléfono.
            regex = try! NSRegularExpression(pattern: pattern)
        }

        func ranges(in text: String) -> [NSRange] {
            regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { $0.range }
        }

        func matches(_ text: String) -> Bool { !ranges(in: text).isEmpty }
    }

    private static let amount = [
        #"(?:\$|\b(?:cop|usd|eur))\s?\d[\d.,]*"#,
        #"\d[\d.,]*\s?(?:cop|usd|eur|pesos|dolares)\b"#,
        #"(?<![\d.,])\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?(?![\d.,]*\d)"#,
        #"(?<![\d.,:/-])\d+[.,]\d{2}(?![\d.,:/-])"#,
    ].joined(separator: "|")

    static let money = Pattern(amount)

    static let moves = Pattern([
        #"compra|\bpag(?:o|os|ue|a|aste|aron|amos)\b|retir|transfer|recib|consign|abon|avance|debit|cobr"#,
        #"envi(?:o|a|aste|aron|ado)\b|recarg|deposit|devol|revers|anul|llego|pasaste|paso plata|nomina"#,
    ].joined(separator: "|"))

    static let secret = Pattern(
        #"\b(?:claves?|codigos?(?!\s+(?:qr|de barras))|otp|token|contrasenas?|pin)\b"#
    )

    static let code = Pattern(#"(?<![\da-z*•])(?:\d{4,8}|\d{3}[ -]\d{3})(?![\da-z])"#)

    /// Lo que nunca se tapa: la plata, una fecha, una hora y las cifras de una cuenta o tarjeta.
    static let safe = Pattern([
        amount,
        #"\b(?:por|valor|monto|saldo|pagaste|recibiste|enviaste|envio|retiraste|recargaste|compraste|transferiste)\s+\d[\d.,]*"#,
        #"\b\d{1,4}([/.-])\d{1,2}\1\d{1,4}\b|\b\d{1,2}:\d{2}(?::\d{2})?\b"#,
        #"\b(?:(?:tarjeta|tarj|cuenta|cta|producto)(?:\s+(?:de\s+)?(?:credito|debito|ahorros|corriente|aho|cte))?"#
            + #"(?:\s+(?:no|numero))?|terminad[ao]\s+en|t\.\s?(?:cred|deb))\W{0,3}\d+"#,
    ].joined(separator: "|"))

    static let isYour = Pattern(#"^\W+(?:es|sera|como)\s+(?:(?:tu|su|el|la|un|una|nuev[ao])\s+)*$"#)

    /// Tapa los números de 4 a 8 cifras que siguen a «clave», «código»…, o que van justo antes de «es tu
    /// clave». El comercio puede quedar en medio, y ser largo.
    static func maskSecrets(_ text: String) -> String {
        let seen = plain(text)
        let words = secret.ranges(in: seen)
        guard !words.isEmpty else { return text }
        let kept = safe.ranges(in: seen)
        var units = Array(text.utf16)
        for number in code.ranges(in: seen) {
            if kept.contains(where: { NSIntersectionRange($0, number).length > 0 }) { continue }
            let end = NSMaxRange(number)
            let follows = words.contains { (0..<120).contains(number.location - NSMaxRange($0)) }
            let precedes = words.contains { word in
                guard word.location > end else { return false }
                let between = NSRange(location: end, length: word.location - end)
                return isYour.matches((seen as NSString).substring(with: between))
            }
            guard follows || precedes else { continue }
            for i in number.location..<end where (0x30...0x39).contains(units[i]) {
                units[i] = 0x2022 // «•»
            }
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// Sin tildes ni mayúsculas, letra por letra: cada posición es la misma del original.
    static func plain(_ text: String) -> String {
        let units = text.utf16.map { unit -> UInt16 in
            if (0x41...0x5A).contains(unit) { return unit + 0x20 }
            // Hasta 0x7F no hay nada más que cambiar; lo que no es una letra completa es medio emoji.
            guard unit > 0x7F, let letter = Unicode.Scalar(unit) else { return unit }
            if letter.properties.isWhitespace { return 0x20 }
            let folded = String(Character(letter))
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return folded.utf16.first ?? unit
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// Para comparar: además, sin marcas invisibles ni espacios de más.
    static func fold(_ text: String) -> String {
        plain(text)
            .replacingOccurrences(of: #"[\p{Cf}\p{Mn}]"#, with: "", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}
