import XCTest
@testable import Runner

/// El atajo, corrido como lo corre Atajos. Sin credencial no sale nada a la red: se mira qué quedó en el disco.
@available(iOS 16.0, *)
final class SaveBankAlertIntentTests: XCTestCase {
    override func setUp() {
        AlertMemory.forget()
        CaptureLink.erase()
        AlertStore.shared.eraseAll()
        AlertSettings.isOn = true
    }

    override func tearDown() {
        AlertSettings.isOn = false
        AlertStore.shared.eraseAll()
        AlertMemory.forget()
    }

    func testGuardaConLosNombresDelContrato() async throws {
        var intent = SaveBankAlertIntent()
        intent.appId = "co.nequi.app"
        intent.appName = "Nequi"
        intent.alertTitle = "Envío"
        intent.body = "  ANA LOPEZ te envió 1000, ¡lo mejor!  "
        intent.receivedAt = Date(timeIntervalSinceNow: -30)
        _ = try await intent.perform()

        let saved = try XCTUnwrap(savedJson().first)
        XCTAssertEqual(Set(saved.keys), ["id", "source", "app", "appName", "title", "text", "eventAt", "postedAt", "flags"])
        XCTAssertEqual(saved["source"] as? String, "ios_notification")
        XCTAssertEqual(saved["text"] as? String, "ANA LOPEZ te envió 1000, ¡lo mejor!")
        let event = try XCTUnwrap(saved["eventAt"] as? Int)
        XCTAssertLessThan(abs(event - BankAlert.millis(Date()) + 30_000), 5_000)
        // Sin credencial, la app tiene que pedir otra. (Un simulador sin llavero no sabe si falta.)
        if CaptureLink.isMissing { XCTAssertEqual(AlertMemory.rejected.value, "secret_lost") }
    }

    func testApagadaNoGuardaNada() async throws {
        AlertSettings.isOn = false
        var intent = SaveBankAlertIntent()
        intent.body = "Bancolombia: Compraste $50.000,00 en RAPPI con tu T.Deb *1234"
        _ = try await intent.perform()
        XCTAssertEqual(savedJson().count, 0)
    }

    func testCorridoAManoSinNadaNoGuardaNiPregunta() async throws {
        _ = try await SaveBankAlertIntent().perform()
        XCTAssertEqual(savedJson().count, 0)
    }

    func testUnMensajeVistoComoNotificacionTraeQuienLoMando() async throws {
        var intent = SaveBankAlertIntent()
        intent.appId = "com.apple.MobileSMS"
        intent.alertTitle = "85540"
        intent.body = "Bancolombia: Retiraste $90.000,00 en MXYCOLORES2 de tu T.Deb **1234"
        _ = try await intent.perform()
        let saved = try XCTUnwrap(savedJson().first)
        XCTAssertEqual(saved["source"] as? String, "ios_message")
        XCTAssertEqual(saved["sender"] as? String, "85540")
        XCTAssertNil(saved["title"])
    }

    func testElMismoAvisoDosVecesEsUnoYDosIgualesSonDos() async throws {
        var intent = SaveBankAlertIntent()
        intent.appId = "com.nu.iphone"
        intent.body = "Tu compra en METRO por $2.950"
        // Con la hora exacta: dos atajos con la misma app.
        intent.receivedAt = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 10 + 0.123)
        _ = try await intent.perform()
        _ = try await intent.perform()
        XCTAssertEqual(savedJson().count, 1)
        // Sin las milésimas no se sabe: se guardan los dos, y pregunta el servidor.
        intent.receivedAt = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 60)
        _ = try await intent.perform()
        _ = try await intent.perform()
        XCTAssertEqual(savedJson().count, 3)
    }

    func testElLatidoYLosRecordatoriosDeIntiNoSeGuardan() async throws {
        var intent = SaveBankAlertIntent()
        intent.appId = Bundle.main.bundleIdentifier
        intent.alertTitle = "Paga tu tarjeta Visa"
        intent.body = "$1.320.000, mínimo $180.000"
        _ = try await intent.perform()
        XCTAssertNil(AlertMemory.heardAt.value)

        intent.alertTitle = AlertHealth.title
        intent.body = AlertHealth.text
        _ = try await intent.perform()
        XCTAssertNotNil(AlertMemory.heardAt.value)
        XCTAssertEqual(savedJson().count, 0)
    }

    func testSinTextoSeGuardaQueLlego() async throws {
        var intent = SaveBankAlertIntent()
        intent.appId = "co.nequi.app"
        _ = try await intent.perform()
        XCTAssertEqual(savedJson().first?["flags"] as? [String], ["hidden"])
        XCTAssertEqual(AlertMemory.blanks.value, 1)
    }

    // MARK: - Lo que no se ve hasta que falta

    func testAppDelegateEncuentraLaLectura() {
        XCTAssertNotNil(NSClassFromString("BankNoticesPlugin") as? LaunchedPlugin.Type)
    }

    func testLaCredencialVaYVuelveDelLlavero() throws {
        let link = CaptureLink(server: "https://api.prueba", device: "d1", secret: "s1")
        // Una app de prueba sin firmar puede no tener llavero: eso no dice nada del teléfono.
        try XCTSkipUnless(link.save(), "Este simulador no deja usar el llavero")
        XCTAssertEqual(CaptureLink.load(), link)
        XCTAssertEqual(link.authorization, "Inti-Capture d1.s1")
        CaptureLink.erase()
        XCTAssertNil(CaptureLink.load())
    }

    private func savedJson() -> [[String: Any]] {
        AlertStore.shared.pending().compactMap {
            (try? JSONSerialization.jsonObject(with: Data(contentsOf: $0))) as? [String: Any]
        }
    }
}
