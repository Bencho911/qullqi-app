import Foundation
import UserNotifications

/// iOS no dice si la automatización sigue encendida, ni avisa si alguien la apaga. Por eso se prueba: Inti
/// se manda una notificación a sí misma, el latido, y la automatización la tiene que oír. Una cuando la
/// persona toca «Probar» y, desde que oyó la primera, una al día: esa la programa iOS y no necesita la app
/// abierta.
enum AlertHealth {
    static let beatId = "co.inti.app.latido"
    static let testId = "co.inti.app.latido.prueba"

    /// El atajo lo borra apenas lo oye. Si se queda es porque no lo oyó: por eso dice qué hacer.
    static let title = "Revisando los avisos de tus bancos"
    static let text = "Este mensaje se borra solo. Si lo sigues viendo, Inti dejó de leerlos: ábrela para arreglarlo."

    private static let hours = 3_600_000

    /// Un atajo armado a mano puede entregar solo una de las dos partes.
    static func isBeat(_ alert: BankAlert) -> Bool {
        let whole = [alert.title, alert.subtitle, alert.text].compactMap { $0 }.joined(separator: "\n")
        return whole.contains(title) || whole.contains(text)
    }

    // MARK: - El latido

    /// Deja programado el de cada día, si no lo está.
    static func schedule() {
        // Sin haber oído el primero sería un mensaje que nadie borra. Antes de iOS 27 no lo oye nunca.
        guard AlertMemory.provenAt.value != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { waiting in
            // El propio latido abre la app: volver a ponerlo en el minuto en que sonó podría repetirlo.
            let isThere = waiting.contains {
                $0.identifier == beatId && $0.content.title == title && $0.content.body == text
            }
            if isThere { return }
            center.add(request(beatId, UNCalendarNotificationTrigger(dateMatching: hour, repeats: true)))
        }
    }

    static func clear() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [beatId, testId])
    }

    static func stop() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [beatId, testId])
        clear()
    }

    /// Manda uno ahora y espera a que la automatización lo oiga. La primera vez, iOS pregunta si el atajo le
    /// puede compartir a Inti: la espera alcanza para contestar.
    static func test(seconds: TimeInterval = 30) async {
        guard #available(iOS 27.0, *), await canShow().ever else { return }
        let start = BankAlert.millis(Date())
        AlertMemory.testedAt.set(start)
        try? await UNUserNotificationCenter.current().add(request(testId, nil))
        let limit = Date().addingTimeInterval(seconds)
        while (AlertMemory.heardAt.value ?? 0) < start, Date() < limit {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        // Lo que haya pasado lo dice Inti; el que se queda a la vista es el de cada día.
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [testId])
    }

    /// Una falla sola no prueba nada: a esa hora el teléfono pudo estar apagado. Si antes oía, se prueba otra
    /// vez antes de decir que está sordo, sin insistir más de una vez por hora.
    static func recheck() async {
        let last = AlertMemory.testedAt.value ?? 0
        guard AlertMemory.provenAt.value != nil, BankAlert.millis(Date()) - last > hours,
              await status() == .deaf
        else { return }
        await test(seconds: AlertUploader.limit)
    }

    private static func request(_ id: String, _ trigger: UNNotificationTrigger?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        // Sin sonido y sin prender la pantalla.
        content.interruptionLevel = .passive
        // El paquete de los recordatorios lista todo lo programado y espera un número en cada uno. Sin él
        // falla, y los recordatorios de pagos dejarían de programarse.
        content.userInfo = ["NotificationId": 0]
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    /// Entre las 10 y la 1 de la tarde, siempre a la misma hora en cada teléfono: así no le llegan todos los
    /// latidos al servidor en el mismo minuto.
    private static var hour: DateComponents {
        let minute = AlertMemory.minute.value ?? Int.random(in: 0..<180)
        AlertMemory.minute.set(minute)
        return DateComponents(hour: 10 + minute / 60, minute: minute % 60)
    }

    // MARK: - Lo que se oye

    /// La automatización corrió con una notificación: sigue encendida.
    static func noteAlive(at now: Date = Date()) {
        let moment = BankAlert.millis(now)
        // Con un latido al día, más de día y medio sin oír nada es un rato en que no se leyó, y se dice.
        if AlertMemory.provenAt.value != nil, let last = AlertMemory.heardAt.value, moment - last > 36 * hours {
            addGap(from: last, to: moment, why: Status.deaf.rawValue)
        }
        AlertMemory.heardAt.set(moment)
    }

    /// Oyó el latido.
    static func noteBeat(at now: Date = Date()) {
        noteAlive(at: now)
        if AlertMemory.provenAt.value == nil { AlertMemory.provenAt.set(BankAlert.millis(now)) }
        // Que el servidor lo sepa ya.
        AlertMemory.beatAt.set(nil)
        clear()
        schedule()
    }

    /// Entró solo un aviso de un banco.
    static func noteSaved(_ alert: BankAlert) {
        AlertMemory.noticeAt.set(BankAlert.millis(Date()))
        AlertMemory.blanks.set(alert.flags.contains(.hidden) ? (AlertMemory.blanks.value ?? 0) + 1 : 0)
    }

    static func addGap(from: Int, to: Int, why: String) {
        let gap: [String: Any] = ["from": from, "to": to, "reason": why, "recovered": 0]
        AlertMemory.gaps.set((AlertMemory.gaps.value ?? []) + [gap])
    }

    // MARK: - Cómo va

    /// Los nombres son los del contrato. `no_access` no sale nunca de un iPhone: iOS no lo dice.
    enum Status: String {
        /// Se probó y oye.
        case ok
        /// No se ha podido probar: es anterior a iOS 27, Inti no puede mostrar notificaciones, o falta probar.
        case unproven
        /// Se probó y no oye.
        case deaf
    }

    static func status(now: Date = Date()) async -> Status {
        var due = 0
        if #available(iOS 27.0, *), await canShow().now {
            due = AlertMemory.testedAt.value ?? 0
            // Con quince minutos de gracia: iOS a veces se demora en correr el atajo.
            if let proven = AlertMemory.provenAt.value, let daily = Calendar.current.nextDate(
                after: now.addingTimeInterval(-15 * 60), matching: hour,
                matchingPolicy: .nextTime, direction: .backward
            ), BankAlert.millis(daily) > proven {
                due = max(due, BankAlert.millis(daily))
            }
        }
        return verdict(
            heard: AlertMemory.heardAt.value ?? 0, notice: AlertMemory.noticeAt.value ?? 0,
            due: due, now: BankAlert.millis(now)
        )
    }

    /// `due` es cuándo tocaba la última prueba; cero si no ha habido ninguna.
    static func verdict(heard: Int, notice: Int, due: Int, now: Int) -> Status {
        if due > 0 {
            if heard >= due { return .ok }
            // Apenas se mandó: todavía puede oírlo.
            return now - due < 25_000 ? .unproven : .deaf
        }
        // Sin prueba solo cuenta lo que de verdad entró hace poco.
        return now - max(heard, notice) < 48 * hours ? .ok : .unproven
    }

    /// Lo que va en `POST /v1/capture/beat`.
    static func beat(pending: Int, gaps: [[String: Any]]) async -> [String: Any] {
        var body: [String: Any] = ["pending": pending, "gaps": gaps]
        body["status"] = await status().rawValue
        body["heard"] = [AlertMemory.heardAt.value, AlertMemory.noticeAt.value].compactMap { $0 }.max()
        body["appVersion"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
        return body
    }

    /// Si iOS muestra lo que Inti manda, y si lo muestra de una vez: con el resumen programado llega horas
    /// después, y no oírlo a tiempo no quiere decir nada.
    private static func canShow() async -> (ever: Bool, now: Bool) {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let isAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        let places = [settings.notificationCenterSetting, settings.lockScreenSetting, settings.alertSetting]
        let ever = isAllowed && places.contains(.enabled)
        return (ever, ever && settings.scheduledDeliverySetting != .enabled)
    }
}
