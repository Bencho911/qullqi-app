import BackgroundTasks
import Foundation

/// Otra oportunidad para lo que no salió, sin que nadie abra Inti. iOS decide cuándo la da, y puede no darla:
/// es una red de más, no una garantía.
enum AlertRefresh {
    /// El mismo que permite `BGTaskSchedulerPermittedIdentifiers` en Info.plist.
    static let id = "co.inti.app.avisos"

    /// Una sola vez, y antes de que termine de abrir la app: iOS la cierra si se repite.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            schedule()
            let work = Task {
                await AlertHealth.recheck()
                await AlertUploader.shared.drainAll()
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// Pronto si falta algo por entregar; si no, en unas horas, para decirle al servidor cómo va.
    static func schedule() {
        guard AlertSettings.isOn else { return }
        let request = BGAppRefreshTaskRequest(identifier: id)
        let wait: TimeInterval = AlertStore.shared.pendingCount > 0 ? 15 * 60 : 6 * 3600
        request.earliestBeginDate = Date(timeIntervalSinceNow: wait)
        // Falla en el simulador, o si la persona apagó «Actualización en segundo plano»: quedan las otras
        // dos vías, el próximo aviso y abrir Inti.
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
    }
}
