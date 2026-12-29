import Foundation

extension Notification.Name {
    /// El servidor recibió avisos: con Inti abierta, la app pide lo que cambió. `object`: cuántos.
    static let bankAlertsDelivered = Notification.Name("co.inti.app.avisos.entregados")
}

/// Lleva la cola al servidor, de lo más viejo a lo más nuevo. Repetir un envío no hace daño: el servidor
/// reconoce el `id`. De la cola sale solo lo que él nombra en `received`: una respuesta perdida, cortada o
/// de otro no confirma nada.
actor AlertUploader {
    static let shared = AlertUploader()

    /// iOS da unos 30 segundos en segundo plano, y el aviso ya está en el disco: no vale la pena arriesgar.
    static let limit: TimeInterval = 8
    private static let batch = 50
    /// Lo que el servidor contesta por culpa de lo que se le mandó, o de un aviso que lo hace fallar.
    private static let damaged: Set<Int> = [400, 413, 422, 500]
    private static let day: TimeInterval = 24 * 3600

    private let store: AlertStore
    private let credential: @Sendable () -> CaptureLink?
    private let protocols: [AnyClass]
    private var last: Task<Void, Never>?

    /// El servidor pidió otra vez lo que ya tenía.
    private var again = false
    /// El catálogo más nuevo del que ha hablado el servidor.
    private var newest = 0

    /// `protocols` responde en lugar del servidor, en las pruebas.
    init(
        store: AlertStore = .shared,
        credential: @escaping @Sendable () -> CaptureLink? = { CaptureLink.load() },
        protocols: [AnyClass] = []
    ) {
        self.store = store
        self.credential = credential
        self.protocols = protocols
    }

    /// Cuando vuelve, se mandó lo que se pudo o se acabó el tiempo: lo demás queda en la cola.
    func drain(seconds: TimeInterval = AlertUploader.limit) async {
        let deadline = Date().addingTimeInterval(seconds)
        // De a uno: dos a la vez mandarían lo mismo dos veces.
        let before = last
        let mine = Task {
            _ = await before?.value
            await self.round(until: deadline)
        }
        last = mine
        await withTaskCancellationHandler {
            await mine.value
        } onCancel: {
            mine.cancel()
        }
    }

    /// Con la app abierta o en la tarea de iOS hay más tiempo. Va en vueltas cortas, para que un aviso que
    /// llegue entre tanto no tenga que esperar a que acaben todas.
    func drainAll() async {
        store.retryAside()
        for _ in 0..<2 {
            await drain()
            if store.pending().isEmpty || Task.isCancelled { return }
        }
    }

    private func round(until deadline: Date) async {
        guard deadline.timeIntervalSinceNow > 1 else { return }
        guard let link = credential() else {
            // Teléfono nuevo: los ajustes llegaron con la copia y la credencial se quedó en el anterior. Se
            // sigue guardando, y la app pide otra.
            if AlertSettings.isOn, CaptureLink.isMissing { AlertMemory.rejected.set("secret_lost") }
            return
        }
        let trip = Trip(link: link, deadline: deadline, protocols: protocols)
        defer { trip.end() }

        again = false
        store.forgetSent(before: Date().addingTimeInterval(-7 * Self.day))
        guard await deliver(trip) else { return }
        await beat(trip)
        if again { _ = await deliver(trip) }
        if newest > AlertCatalog.version, let reply = await trip.call("catalog"), reply.isGood {
            AlertCatalog.offer(reply.data)
        }
    }

    /// `false` si no hay con quién seguir: sin red, saturado, o ya no recibe la credencial.
    private func deliver(_ trip: Trip) async -> Bool {
        // Lo de una persona nunca sale con la credencial de otra: pudo cambiar mientras tanto.
        guard credential() == trip.link else { return false }
        var queue: [(file: URL, notice: Any)] = []
        for file in store.pending() {
            if let data = try? Data(contentsOf: file), let notice = try? JSONSerialization.jsonObject(with: data) {
                queue.append((file: file, notice: notice))
            } else {
                store.setAside(file)
            }
        }

        var size = Self.batch
        var delivered = 0
        var failures = 0
        defer {
            if delivered > 0 { NotificationCenter.default.post(name: .bankAlertsDelivered, object: delivered) }
        }
        while !queue.isEmpty {
            let batch = Array(queue.prefix(size))
            guard let reply = await trip.call("notices", body: ["notices": batch.map { $0.notice }]) else { return false }
            if reply.isGood, let received = reply.json["received"] as? [String] {
                AlertMemory.rejected.set(nil)
                note(reply.json)
                let named = Set(received.map { $0.lowercased() })
                let done = batch.filter { named.contains(AlertStore.id(of: $0.file)) }
                for item in done { store.markSent(item.file) }
                delivered += done.count
                failures = done.isEmpty ? failures + 1 : 0
                // Lo que no nombró sigue en la cola y va en la próxima vuelta.
                queue.removeFirst(batch.count)
                size = min(Self.batch, size * 2)
            } else if reply.status == 401 || reply.status == 403 {
                // La cola no se toca. La app pide otra credencial cuando la persona la abra.
                if credential() == trip.link {
                    AlertMemory.rejected.set(reply.json["code"] as? String ?? "http_\(reply.status)")
                }
                return false
            } else if !Self.damaged.contains(reply.status) {
                return false
            } else if batch.count > 1 {
                // Un aviso que lo daña no frena a los demás: se parte hasta dar con él.
                size = batch.count / 2
            } else {
                store.setAside(batch[0].file)
                queue.removeFirst()
                failures += 1
            }
            // Tres seguidas sin que pase ninguno: el dañado es el servidor.
            if failures >= 3 { return false }
        }
        return true
    }

    /// Le dice al servidor cómo va la lectura: apenas se oye el latido y, si no, cada seis horas.
    private func beat(_ trip: Trip) async {
        let now = BankAlert.millis(Date())
        if let last = AlertMemory.beatAt.value, now - last < 6 * 3_600_000 { return }
        let gaps = AlertMemory.gaps.value ?? []
        let body = await AlertHealth.beat(pending: store.pendingCount, gaps: gaps)
        guard let reply = await trip.call("beat", body: body), reply.isGood else { return }
        AlertMemory.beatAt.set(now)
        // Los que hayan aparecido entre tanto van en el próximo.
        AlertMemory.gaps.set(Array((AlertMemory.gaps.value ?? []).dropFirst(gaps.count)))
        note(reply.json)
    }

    /// Lo que el servidor puede agregar en cualquier respuesta.
    private func note(_ said: [String: Any]) {
        newest = max(newest, said["catalogVersion"] as? Int ?? 0)
        // Restauró una copia y perdió lo último: lo pide otra vez. Cada petición se atiende una sola vez.
        guard let since = said["resendSince"] as? Int, since != AlertMemory.resent.value else { return }
        // Un día de más, por si el reloj del teléfono no va con el del servidor: repetir no hace daño.
        store.resend(since: Date(timeIntervalSince1970: Double(since) / 1000 - Self.day))
        AlertMemory.resent.set(since)
        again = true
    }
}

/// Un viaje al servidor: con qué se presenta y hasta cuándo.
private struct Trip {
    struct Reply {
        let status: Int
        let data: Data
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:] }
        var isGood: Bool { (200..<300).contains(status) }
    }

    let link: CaptureLink
    private let deadline: Date
    private let session: URLSession

    init(link: CaptureLink, deadline: Date, protocols: [AnyClass]) {
        self.link = link
        self.deadline = deadline
        let settings = URLSessionConfiguration.ephemeral
        // El tope es de toda la petición, no de cada silencio.
        settings.timeoutIntervalForResource = max(1, deadline.timeIntervalSinceNow)
        if !protocols.isEmpty { settings.protocolClasses = protocols }
        session = URLSession(configuration: settings)
    }

    func end() { session.invalidateAndCancel() }

    /// `nil` si no hubo respuesta: no hay red, o se acabó el tiempo.
    func call(_ path: String, body: [String: Any]? = nil) async -> Reply? {
        let left = deadline.timeIntervalSinceNow
        guard left > 0.5, let url = link.url(path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: left)
        request.setValue(link.authorization, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse
        else { return nil }
        return Reply(status: http.statusCode, data: data)
    }
}
