import XCTest
@testable import Runner

/// La cola y la entrega, contra un servidor de mentira.
final class AlertQueueTests: XCTestCase {
    private var store: AlertStore!
    private var uploader: AlertUploader!

    override func setUp() {
        AlertMemory.forget()
        FakeServer.reset()
        store = AlertStore(roots: [
            FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
        ])
        uploader = AlertUploader(
            store: store,
            credential: { CaptureLink(server: "https://api.prueba", device: "d1", secret: "s1") },
            protocols: [FakeServer.self]
        )
    }

    override func tearDown() {
        store.eraseAll()
        AlertMemory.forget()
    }

    // MARK: - El disco

    func testGuardaUnArchivoPorAvisoFueraDeLaCopia() throws {
        try add("b", at: 2_000)
        try add("a", at: 1_000)
        XCTAssertEqual(store.pending().map(AlertStore.id(of:)), ["a", "b"], "del más viejo al más nuevo")
        let saved = try JSONDecoder().decode(BankAlert.self, from: Data(contentsOf: store.pending()[0]))
        XCTAssertEqual(saved.text, "aviso a")
        let values = try store.roots[0].resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testSiFaltaLaCarpetaDelGrupoGuardaEnLaDeLaApp() throws {
        let broken = URL(fileURLWithPath: "/dev/null/alerts", isDirectory: true)
        let both = AlertStore(roots: [broken, store.roots[0]])
        try both.append(BankAlert(id: "a", source: .paste, text: "x"))
        XCTAssertEqual(both.pending().map(AlertStore.id(of:)), ["a"])
        XCTAssertThrowsError(try AlertStore(roots: [broken]).append(BankAlert(source: .paste)))
        XCTAssertThrowsError(try AlertStore(roots: []).append(BankAlert(source: .paste)))
    }

    func testLoEnviadoSeGuardaUnaSemanaYVuelveSiLoPiden() throws {
        try add("viejo", at: 1)
        try add("nuevo", at: 2)
        let now = Date()
        store.markSent(store.pending()[0], at: now.addingTimeInterval(-8 * 86_400))
        store.markSent(store.pending()[0], at: now.addingTimeInterval(-6 * 86_400))
        XCTAssertEqual(store.pending(), [])
        store.forgetSent(before: now.addingTimeInterval(-7 * 86_400))
        store.resend(since: .distantPast)
        XCTAssertEqual(store.pending().map(AlertStore.id(of:)), ["nuevo"])
    }

    // MARK: - La entrega

    func testBorraSoloLoQueElServidorNombra() async throws {
        for id in ["a", "b", "c"] { try add(id) }
        FakeServer.answer = { path, body in
            path == "notices" ? (200, ["received": Self.ids(body).filter { $0 != "b" }]) : (200, [:])
        }
        await uploader.drain()
        XCTAssertEqual(store.pending().map(AlertStore.id(of:)), ["b"])
        let first = try XCTUnwrap(FakeServer.calls.first)
        XCTAssertEqual(first.url, "https://api.prueba/v1/capture/notices")
        XCTAssertEqual(first.authorization, "Inti-Capture d1.s1")
    }

    func testUnaRespuestaQueNoConfirmaNoBorraNada() async throws {
        try add("a")
        for answer in [(200, [:]), (200, ["received": [String]()]), (302, [:]), (503, [:])] as [(Int, [String: Any])] {
            FakeServer.answer = { _, _ in answer }
            await uploader.drain()
            XCTAssertEqual(store.pending().map(AlertStore.id(of:)), ["a"])
        }
    }

    func testUnoDanadoNoFrenaALosDemas() async throws {
        for i in 0..<120 { try add("n\(i)", at: i) }
        try add("malo", at: 60)
        FakeServer.answer = { path, body in
            let ids = Self.ids(body)
            if ids.contains("malo") { return (422, ["code": "invalid_input"]) }
            return (200, path == "notices" ? ["received": ids] : [:])
        }
        await uploader.drain()
        XCTAssertEqual(store.pending(), [])
        XCTAssertEqual(store.pendingCount, 1, "el dañado se conserva")
        XCTAssertLessThanOrEqual(FakeServer.calls.map { Self.ids($0.body).count }.max() ?? 0, 50)
        store.retryAside()
        XCTAssertEqual(store.pending().map(AlertStore.id(of:)), ["malo"])
    }

    func testSinCredencialLaColaEspera() async throws {
        try add("a")
        FakeServer.answer = { _, _ in (401, ["code": "device_unknown"]) }
        await uploader.drain()
        XCTAssertEqual(store.pending().map(AlertStore.id(of:)), ["a"])
        XCTAssertEqual(AlertMemory.rejected.value, "device_unknown")

        FakeServer.answer = { _, body in (200, ["received": Self.ids(body)]) }
        await uploader.drain()
        XCTAssertEqual(store.pending(), [])
        XCTAssertNil(AlertMemory.rejected.value)
    }

    func testVuelveAMandarUnaSolaVezLoQueElServidorPide() async throws {
        try add("a")
        let since = BankAlert.millis(Date()) - 60_000
        FakeServer.answer = { _, body in (200, ["received": Self.ids(body), "resendSince": since]) }
        await uploader.drain()
        await uploader.drain()
        let sent = FakeServer.calls.filter { $0.url.hasSuffix("/notices") }.map { Self.ids($0.body) }
        XCTAssertEqual(sent, [["a"], ["a"]])
        XCTAssertEqual(store.pending(), [])
    }

    func testVariosALaVezMandanUnaSolaVez() async throws {
        for i in 0..<10 { try add("n\(i)", at: i) }
        FakeServer.answer = { _, body in (200, ["received": Self.ids(body)]) }
        let one: AlertUploader = self.uploader
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<5 { group.addTask { await one.drain() } }
        }
        let sent = FakeServer.calls.flatMap { Self.ids($0.body) }
        XCTAssertEqual(sent.sorted(), (0..<10).map { "n\($0)" })
    }

    // MARK: - El latido

    func testElLatidoLlevaLoDelContrato() async throws {
        AlertHealth.addGap(from: 1, to: 2, why: "deaf")
        AlertHealth.noteBeat()
        await uploader.drain()
        await uploader.drain()
        XCTAssertEqual(FakeServer.calls.map { $0.url }, ["https://api.prueba/v1/capture/beat"], "uno, no dos")
        let body = try XCTUnwrap(FakeServer.calls.first?.body)
        XCTAssertEqual(Set(body.keys), ["status", "pending", "heard", "gaps", "appVersion"])
        let gap = try XCTUnwrap((body["gaps"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(gap.keys), ["from", "to", "reason", "recovered"])
        XCTAssertEqual(AlertMemory.gaps.value?.count, 0, "ya se le contó")
    }

    func testEstaSordoSoloSiSeProboYNoOyo() {
        let now = BankAlert.millis(Date())
        let hour = 3_600_000
        XCTAssertEqual(AlertHealth.verdict(heard: 0, notice: 0, due: 0, now: now), .unproven, "sin probar")
        XCTAssertEqual(AlertHealth.verdict(heard: 0, notice: now - hour, due: 0, now: now), .ok, "por mensajes")
        XCTAssertEqual(AlertHealth.verdict(heard: 0, notice: now - 72 * hour, due: 0, now: now), .unproven)
        XCTAssertEqual(AlertHealth.verdict(heard: now - hour, notice: 0, due: now - 2 * hour, now: now), .ok)
        XCTAssertEqual(AlertHealth.verdict(heard: now - 3 * hour, notice: now, due: now - 2 * hour, now: now), .deaf)
        XCTAssertEqual(AlertHealth.verdict(heard: 0, notice: 0, due: now - 1_000, now: now), .unproven, "va en camino")
    }

    func testMasDeDiaYMedioSinOirEsUnHueco() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        AlertHealth.noteAlive(at: start)
        AlertHealth.noteAlive(at: start.addingTimeInterval(48 * 3600))
        XCTAssertNil(AlertMemory.gaps.value, "sin latido no se sabe")
        AlertHealth.noteBeat(at: start.addingTimeInterval(48 * 3600))
        AlertHealth.noteAlive(at: start.addingTimeInterval(72 * 3600))
        XCTAssertNil(AlertMemory.gaps.value)
        AlertHealth.noteAlive(at: start.addingTimeInterval(120 * 3600))
        XCTAssertEqual(AlertMemory.gaps.value?.count, 1)
    }

    // MARK: - Ayudas

    private func add(_ id: String, at moment: Int = 1_000) throws {
        try store.append(BankAlert(id: id, source: .notification, text: "aviso \(id)", postedAt: moment))
    }

    private static func ids(_ body: [String: Any]) -> [String] {
        (body["notices"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }
}

/// Responde en lugar del servidor y anota lo que le mandaron.
final class FakeServer: URLProtocol {
    struct Call {
        let url: String
        let authorization: String?
        let body: [String: Any]
    }

    static var answer: (_ path: String, _ body: [String: Any]) -> (Int, [String: Any]) = { _, _ in (200, [:]) }
    static var calls: [Call] { lock.withLock { seen } }
    private static var seen: [Call] = []
    private static let lock = NSLock()

    static func reset() {
        lock.withLock { seen = [] }
        answer = { _, _ in (200, [:]) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let body = (try? JSONSerialization.jsonObject(with: sentData())) as? [String: Any] ?? [:]
        let call = Call(url: url.absoluteString, authorization: request.value(forHTTPHeaderField: "Authorization"), body: body)
        Self.lock.withLock { Self.seen.append(call) }
        let (status, json) = Self.answer(url.lastPathComponent, body)
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession entrega el cuerpo como un flujo.
    private func sentData() -> Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { return data }
            data.append(buffer, count: count)
        }
    }
}
