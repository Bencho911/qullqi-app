import XCTest
@testable import Runner

/// Los mismos ejemplos que corre `test/features/native/bank_alerts_test.dart`: allá se prueban las
/// expresiones, y aquí el filtro completo, con el motor de iOS.
final class AlertGateTests: XCTestCase {
    func testCadaEjemploQuedaComoSeEspera() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "avisos_ejemplos", withExtension: "json"))
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
        let catalog = try XCTUnwrap(file["catalogo"] as? [String: [String]])
        let gate = AlertGate(
            packages: Set(catalog["packages"] ?? []),
            senders: Set(catalog["senders"] ?? []),
            names: Set((catalog["senderNames"] ?? []).map(AlertGate.fold))
        )
        let cases = try XCTUnwrap(file["casos"] as? [[String: Any]])
        XCTAssertGreaterThan(cases.count, 80)
        for example in cases {
            let fields = try XCTUnwrap(example["aviso"] as? [String: Any])
            let given = try alert(fields)
            var expected: BankAlert?
            if let changes = example["queda"] as? [String: Any] {
                expected = try alert(fields.merging(changes) { $1 })
            }
            XCTAssertEqual(gate.keep(given), expected, example["caso"] as? String ?? "")
        }
    }

    func testTaparNoCambiaNadaMas() {
        let text = "👩‍👧 Tu código es 482913 para pagar $45.900 en Café Ñapa"
        let masked = AlertGate.maskSecrets(text)
        XCTAssertEqual(masked, "👩‍👧 Tu código es •••••• para pagar $45.900 en Café Ñapa")
        XCTAssertEqual(AlertGate.plain(text).utf16.count, text.utf16.count)
        XCTAssertEqual(AlertGate.plain("CÓDIGO Ñ\u{00A0}ü"), "codigo n u")
    }

    func testElCatalogoDeLaAppReconoceLosBancos() {
        let gate = AlertCatalog.gate
        XCTAssertNotNil(gate.keep(BankAlert(source: .notification, app: "co.nequi.app", text: "ANA te envió 1000")))
        XCTAssertNotNil(gate.keep(BankAlert(source: .message, sender: "85540", text: "Bancolombia: Encendiste tu tarjeta")))
        XCTAssertNil(gate.keep(BankAlert(source: .message, sender: "3105550142", text: "Te transferí $50.000")))
    }

    private func alert(_ fields: [String: Any]) throws -> BankAlert {
        let blank: [String: Any] = ["id": "a", "postedAt": 1, "flags": [String]()]
        let whole = blank.merging(fields) { $1 }.filter { !($0.value is NSNull) }
        return try JSONDecoder().decode(BankAlert.self, from: JSONSerialization.data(withJSONObject: whole))
    }
}
