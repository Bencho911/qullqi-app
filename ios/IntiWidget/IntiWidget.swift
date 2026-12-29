import SwiftUI
import WidgetKit

// MARK: - Datos
//
// La app escribe una foto pequeña en el grupo compartido
// (`group.co.inti.app`, clave `snapshot`). Los widgets solo la leen:
// no consultan nada ni tocan tus cuentas.
//
// Los campos son los de `WidgetSnapshot` (lib/features/widgets/domain). Que
// coincidan lo revisa test/features/native/widget_snapshot_test.dart.

struct QSnapshot: Codable {
    struct Payment: Codable {
        var title: String
        /// "Visa •• 4521": donde el nombre entero no cabe.
        var shortTitle: String
        var amount: Int?
        /// El día que vence, "2026-10-27". Los que faltan los cuenta el widget.
        var due: String
        /// Qué decir cuando la fecha pasa y no se sabe si está vencido.
        var pastLabel: String?
        /// Ya no hay prisa: el mínimo de la tarjeta está cubierto.
        var calm: Bool
    }

    /// El formato que entiende este widget: el mismo que escribe la app.
    static let format = 2

    var version: Int
    var updatedAt: String
    /// Ese mismo día, dicho: "24 de octubre".
    var updatedOn: String
    var firstName: String
    var scopeLabel: String
    var amountsHidden: Bool
    var runsShort: Bool
    var unread: Int
    /// Negativo: es lo que falta para lo que vence, o para salir del rojo si no
    /// hay pagos.
    var available: Int?
    var perDay: Int?
    var perDayUntil: String?
    var netWorth: Int?
    var payments: [Payment]

    /// Datos de ejemplo para la galería de widgets, con fechas desde hoy.
    static var sample: QSnapshot {
        let now = Date()
        let day = { (left: Int) -> String in
            QDay.text(now.addingTimeInterval(Double(left) * 86_400))
        }
        return QSnapshot(
            version: format,
            updatedAt: day(0),
            updatedOn: "",
            firstName: "Camilo",
            scopeLabel: "Todo",
            amountsHidden: false,
            runsShort: false,
            unread: 2,
            available: 3_208_672,
            perDay: 401_084,
            perDayUntil: day(7),
            netWorth: 22_623_800,
            payments: [
                Payment(
                    title: "Tarjeta Visa •• 4521",
                    shortTitle: "Visa •• 4521",
                    amount: 1_320_000,
                    due: day(3),
                    pastLabel: nil,
                    calm: false
                ),
                Payment(
                    title: "Internet y TV del hogar",
                    shortTitle: "Internet y TV del hogar",
                    amount: 89_000,
                    due: day(5),
                    pastLabel: nil,
                    calm: false
                ),
                Payment(
                    title: "Arriendo",
                    shortTitle: "Arriendo",
                    amount: 1_200_000,
                    due: day(8),
                    pastLabel: nil,
                    calm: false
                ),
            ]
        )
    }
}

enum QStore {
    static let group = "group.co.inti.app"

    static func load() -> QSnapshot? {
        guard
            let defaults = UserDefaults(suiteName: group),
            let json = defaults.string(forKey: "snapshot"),
            let data = json.data(using: .utf8),
            let snapshot = try? JSONDecoder().decode(QSnapshot.self, from: data),
            snapshot.version == QSnapshot.format
        else { return nil }
        return snapshot
    }
}

// MARK: - Fechas

enum QDay {
    /// Las fechas de la app son de este calendario, aunque el teléfono use otro.
    static let calendar = Calendar(identifier: .gregorian)

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// "2026-10-27".
    static func text(_ date: Date) -> String {
        return format.string(from: date)
    }

    /// Días de calendario desde hoy (`now`) hasta `day`. Negativo: ya pasó.
    static func left(until day: String, from now: Date) -> Int? {
        guard let date = format.date(from: day) else { return nil }
        let from = calendar.startOfDay(for: now)
        let to = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: from, to: to).day
    }
}

// MARK: - Lo que se dice

extension QSnapshot {
    /// No alcanza para lo que vence.
    var isShort: Bool {
        return (available ?? 0) < 0
    }

    /// Lo que va antes del monto, que nunca lleva signo menos.
    var label: String {
        return isShort ? "Te faltan" : "Disponible"
    }

    /// "$401 mil por día hasta el 31". Nada si no queda qué repartir, o si ya
    /// pasó el mes con que se calculó.
    func perDayText(on now: Date) -> String? {
        guard
            let amount = perDay,
            let until = perDayUntil,
            let left = QDay.left(until: until, from: now),
            left >= 0
        else { return nil }
        return "\(QMoney.compact(amount)) por día hasta el \(until.suffix(2))"
    }

    /// "Todo". Si nadie ha abierto Inti hoy, "Todo, al 24 de octubre": la cifra
    /// de ayer no se muestra como si fuera de hoy.
    func dated(_ text: String, on now: Date) -> String {
        let day = String(updatedAt.prefix(10))
        guard let left = QDay.left(until: day, from: now), left < 0 else {
            return text
        }
        return "\(text), al \(updatedOn)"
    }
}

// MARK: - Formato

enum QMoney {
    private static let grouped: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = "."
        f.groupingSize = 3
        f.maximumFractionDigits = 0
        return f
    }()

    private static func digits(_ value: Int) -> String {
        return grouped.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    // Sin signo: si falta plata lo dice el título ("Te faltan").

    /// 3208672 -> "$3.208.672"
    static func cop(_ value: Int) -> String {
        return "$" + digits(abs(value))
    }

    /// 3208672 -> "$3,2 M"; 85400 -> "$85 mil". Igual que la app: primero
    /// redondea y después elige la unidad, así 999500 es "$1 M".
    static func compact(_ value: Int) -> String {
        let a = abs(value)
        if a < 1_000 { return cop(a) }
        let thousands = (a + 500) / 1_000
        if thousands < 1_000 { return "$\(thousands) mil" }
        let tenths = (a + 50_000) / 100_000
        if tenths < 100 && tenths % 10 != 0 {
            return "$\(tenths / 10),\(tenths % 10) M"
        }
        return "$" + digits((a + 500_000) / 1_000_000) + " M"
    }

    /// 3208672 -> "3.208.672 pesos", para VoiceOver.
    static func spoken(_ value: Int) -> String {
        return digits(abs(value)) + " pesos"
    }
}

/// Con las mismas palabras de la app (`Dates.dueLabel`).
func qDueText(_ days: Int) -> String {
    switch days {
    case ..<0: return days == -1 ? "Venció hace 1 día" : "Venció hace \(-days) días"
    case 0: return "Vence hoy"
    case 1: return "Vence mañana"
    default: return "Vence en \(days) días"
    }
}

// MARK: - Colores de la marca

enum QColor {
    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }

    /// Los mismos tonos de la app (lib/core/theme/palette.dart): la tierra de
    /// día y el cielo de noche, con el sol como acento.
    static let hero = dynamic(light: 0x0B4650, dark: 0x0E2B33)
    static let heroMuted = dynamic(light: 0xBBD9DF, dark: 0xA9C0C4)
    static let accent = dynamic(light: 0xFFB968, dark: 0xFFB968)
    static let warning = dynamic(light: 0xFFC27D, dark: 0xFFC27D)
    static let danger = dynamic(light: 0xFFB3A5, dark: 0xFFB3A5)

    static let surface = dynamic(light: 0xFFFFFF, dark: 0x11292F)
    static let ink = dynamic(light: 0x0B2E36, dark: 0xEFF6F5)
    static let inkMuted = dynamic(light: 0x456067, dark: 0xA6BDC0)
    static let primary = dynamic(light: 0x0B4650, dark: 0xCFE6EA)
}

// MARK: - Enlaces (abren la app en una pantalla)

enum QLink {
    static func shortcut(_ id: String) -> URL {
        URL(string: "inti:///atajo/\(id)")!
    }
}

// MARK: - Línea de tiempo

struct QEntry: TimelineEntry {
    let date: Date
    let snapshot: QSnapshot?
}

struct QProvider: TimelineProvider {
    func placeholder(in context: Context) -> QEntry {
        QEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (QEntry) -> Void) {
        completion(QEntry(date: Date(), snapshot: context.isPreview ? .sample : QStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QEntry>) -> Void) {
        let snapshot = QStore.load()
        let now = Date()
        // Ahora y cada medianoche de los próximos 7 días: "Vence en 3 días"
        // pasa a "Vence en 2 días" aunque nadie abra la app.
        var entries = [QEntry(date: now, snapshot: snapshot)]
        let today = QDay.calendar.startOfDay(for: now)
        for day in 1...7 {
            if let midnight = QDay.calendar.date(byAdding: .day, value: day, to: today) {
                entries.append(QEntry(date: midnight, snapshot: snapshot))
            }
        }
        // Con datos nuevos, la app pide refrescar. Si nadie la abre, iOS vuelve
        // aquí cuando se acaban estos días.
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Piezas

extension View {
    /// Fondo del widget. Desde iOS 17 el sistema pone el margen; antes hay que
    /// dejarlo aquí (en la pantalla de bloqueo, ninguno) y llenar el widget.
    @ViewBuilder
    func qBackground(_ color: Color, margin: CGFloat = 16) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(color, for: .widget)
        } else {
            self
                .padding(margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(color)
        }
    }
}

/// El monto grande, sin signo, o "Abre Inti" si la persona los ocultó.
struct QAmount: View {
    let value: Int?
    let hidden: Bool
    var size: CGFloat = 28
    var color: Color = .white

    var body: some View {
        if hidden || value == nil {
            Label("Abre Inti", systemImage: "lock.fill")
                .font(.system(size: size * 0.55, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        } else {
            Text(QMoney.cop(value ?? 0))
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(QMoney.spoken(value ?? 0))
                .privacySensitive()
        }
    }
}

/// La línea bajo el monto: para cuánto alcanza al día o, si falta, para qué.
struct QHint: View {
    let snapshot: QSnapshot
    let now: Date

    var body: some View {
        if snapshot.isShort {
            Text(
                snapshot.payments.isEmpty
                    ? "para salir del rojo"
                    : "para lo que vence en 30 días"
            )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(QColor.heroMuted)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        } else if let text = snapshot.perDayText(on: now) {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(snapshot.runsShort ? QColor.warning : QColor.accent)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .privacySensitive()
        }
    }
}

/// De qué vista es la cifra y, si no es de hoy, de cuándo.
struct QScope: View {
    let snapshot: QSnapshot
    let now: Date

    var body: some View {
        Text(snapshot.dated(snapshot.scopeLabel, on: now))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(QColor.heroMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// El nombre de un pago. Si no cabe, el corte va en la mitad: así no se pierden
/// los cuatro números de la tarjeta.
struct QPaymentName: View {
    let name: String

    var body: some View {
        Text(name)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityLabel(name.replacingOccurrences(of: "••", with: "terminada en"))
    }
}

/// Fila de un pago próximo.
struct QPaymentRow: View {
    let payment: QSnapshot.Payment
    let hidden: Bool
    /// El día para el que se dibuja: iOS prepara de una vez los que vienen.
    let now: Date
    /// En media columna va el nombre corto.
    var narrow: Bool = false
    var onDark: Bool = true

    private var days: Int? {
        return QDay.left(until: payment.due, from: now)
    }

    /// La fecha pasó y no se sabe si está vencido: ni rojo ni "Venció".
    private var pastText: String? {
        guard let left = days, left < 0 else { return nil }
        return payment.pastLabel
    }

    private var dueText: String {
        if let text = pastText { return text }
        guard let left = days else { return "" }
        return qDueText(left)
    }

    private var dot: Color {
        guard let left = days, !payment.calm else { return QColor.accent }
        if left < 0 && payment.pastLabel == nil { return QColor.danger }
        return left <= 3 ? QColor.warning : QColor.accent
    }

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(dot).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                QPaymentName(name: narrow ? payment.shortTitle : payment.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(onDark ? Color.white : QColor.ink)
                Text(dueText)
                    .font(.system(size: 11))
                    .foregroundStyle(onDark ? QColor.heroMuted : QColor.inkMuted)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            if !hidden, let amount = payment.amount {
                Text(QMoney.compact(amount))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(onDark ? Color.white : QColor.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .accessibilityLabel(QMoney.spoken(amount))
                    .privacySensitive()
            }
        }
    }
}

/// Lo que se ve cuando la app aún no ha dejado datos.
struct QEmpty: View {
    var reason: String = "para ver cuánto puedes gastar"

    var body: some View {
        VStack(spacing: 6) {
            // El sol en el horizonte, la marca de Inti (desde iOS 16).
            Image(systemName: "sun.horizon.fill")
                .font(.system(size: 22))
                .foregroundStyle(QColor.accent)
            Text("Abre Inti")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Text(reason)
                .font(.system(size: 11))
                .foregroundStyle(QColor.heroMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Widget 1: lo que puedes gastar

struct AvailableView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QEntry

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .systemMedium: medium
        default: small
        }
    }

    // Pantalla de inicio, pequeño.
    private var small: some View {
        Group {
            if let s = entry.snapshot {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(s.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(QColor.heroMuted)
                        Spacer(minLength: 0)
                        if s.runsShort || s.isShort {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(QColor.warning)
                        }
                    }
                    Spacer(minLength: 0)
                    QAmount(
                        value: s.available,
                        hidden: s.amountsHidden,
                        size: 26,
                        color: s.isShort ? QColor.danger : .white
                    )
                    QHint(snapshot: s, now: entry.date)
                    QScope(snapshot: s, now: entry.date)
                }
            } else {
                QEmpty()
            }
        }
        .widgetURL(QLink.shortcut("disponible"))
        .qBackground(QColor.hero)
    }

    // Pantalla de inicio, mediano: el disponible y lo que viene.
    private var medium: some View {
        Group {
            if let s = entry.snapshot {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.isShort ? "Te faltan" : "Disponible para gastar")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(QColor.heroMuted)
                        Spacer(minLength: 0)
                        QAmount(
                            value: s.available,
                            hidden: s.amountsHidden,
                            size: 30,
                            color: s.isShort ? QColor.danger : .white
                        )
                        QHint(snapshot: s, now: entry.date)
                        QScope(snapshot: s, now: entry.date)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Lo que viene")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(QColor.heroMuted)
                        if s.payments.isEmpty {
                            Text("Nada en los próximos 30 días")
                                .font(.system(size: 12))
                                .foregroundStyle(.white)
                        } else {
                            ForEach(Array(s.payments.prefix(2).enumerated()), id: \.offset) { _, p in
                                QPaymentRow(
                                    payment: p,
                                    hidden: s.amountsHidden,
                                    now: entry.date,
                                    narrow: true
                                )
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                QEmpty()
            }
        }
        .widgetURL(QLink.shortcut("disponible"))
        .qBackground(QColor.hero)
    }

    // Pantalla de bloqueo.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let s = entry.snapshot, !s.amountsHidden, let value = s.available {
                Text(s.dated(s.label, on: entry.date))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                Text(QMoney.cop(value))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel(QMoney.spoken(value))
                    .privacySensitive()
                if let p = s.payments.first, let amount = p.amount {
                    HStack(spacing: 4) {
                        QPaymentName(name: p.shortTitle)
                        Text(QMoney.compact(amount))
                            .lineLimit(1)
                            .layoutPriority(1)
                            .accessibilityLabel(QMoney.spoken(amount))
                    }
                    .font(.system(size: 11))
                    .privacySensitive()
                }
            } else {
                Text("Disponible")
                    .font(.system(size: 12, weight: .semibold))
                    .widgetAccentable()
                Label("Abre Inti", systemImage: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .widgetURL(QLink.shortcut("disponible"))
        .qBackground(.clear, margin: 0)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if entry.snapshot?.isShort == true {
                    Text("Faltan").font(.system(size: 10, weight: .semibold))
                } else {
                    Image(systemName: "sun.horizon.fill").font(.system(size: 11))
                }
                if let s = entry.snapshot, !s.amountsHidden, let value = s.available {
                    Text(QMoney.compact(value))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .accessibilityLabel(QMoney.spoken(value))
                        .privacySensitive()
                } else {
                    Image(systemName: "lock.fill").font(.system(size: 13))
                }
            }
        }
        .widgetURL(QLink.shortcut("disponible"))
        .qBackground(.clear, margin: 0)
    }

    private var inline: some View {
        Group {
            if let s = entry.snapshot, !s.amountsHidden, let value = s.available {
                Text("\(s.label) \(QMoney.compact(value))").privacySensitive()
            } else {
                Text("Abre Inti")
            }
        }
        .widgetURL(QLink.shortcut("disponible"))
    }
}

struct IntiAvailableWidget: Widget {
    let kind = "IntiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QProvider()) { entry in
            AvailableView(entry: entry)
        }
        .configurationDisplayName("Disponible para gastar")
        .description("Lo que puedes gastar de verdad y lo que viene.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryRectangular, .accessoryCircular, .accessoryInline,
        ])
    }
}

// MARK: - Widget 2: próximos pagos

struct PaymentsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QEntry

    var body: some View {
        Group {
            if let s = entry.snapshot {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Próximos pagos")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        if s.unread > 0 {
                            Label("\(s.unread)", systemImage: "bell.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(QColor.warning)
                        }
                    }
                    if s.payments.isEmpty {
                        Spacer(minLength: 0)
                        Text("No tienes pagos en los próximos 30 días.")
                            .font(.system(size: 13))
                            .foregroundStyle(QColor.heroMuted)
                        Spacer(minLength: 0)
                    } else {
                        ForEach(Array(s.payments.prefix(family == .systemLarge ? 5 : 3).enumerated()), id: \.offset) { _, p in
                            QPaymentRow(payment: p, hidden: s.amountsHidden, now: entry.date)
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                QEmpty(reason: "para ver tus próximos pagos")
            }
        }
        .widgetURL(QLink.shortcut("pagos"))
        .qBackground(QColor.hero)
    }
}

struct IntiPaymentsWidget: Widget {
    let kind = "IntiPaymentsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QProvider()) { entry in
            PaymentsView(entry: entry)
        }
        .configurationDisplayName("Próximos pagos")
        .description("Tarjetas, pagos fijos e impuestos que vencen pronto.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Widget 3: atajos

struct QuickActionTile: View {
    let symbol: String
    let title: String
    let id: String
    var badge: Int = 0

    var body: some View {
        Link(destination: QLink.shortcut(id)) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(QColor.accent)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(QColor.warning)
                            .clipShape(Capsule())
                            .offset(x: 6, y: -4)
                    }
                }
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct QuickActionsView: View {
    let entry: QEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(greeting)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
            HStack(spacing: 6) {
                QuickActionTile(symbol: "minus.circle.fill", title: "Gasto", id: "registrar-gasto")
                QuickActionTile(symbol: "arrow.left.arrow.right.circle.fill", title: "Mover", id: "mover-plata")
                QuickActionTile(symbol: "doc.viewfinder", title: "Escanear", id: "escanear-factura")
                QuickActionTile(
                    symbol: "bell.fill",
                    title: "Avisos",
                    id: "avisos",
                    badge: entry.snapshot?.unread ?? 0
                )
            }
        }
        .qBackground(QColor.hero)
    }

    private var greeting: String {
        if let name = entry.snapshot?.firstName, !name.isEmpty {
            return "Hola, \(name)"
        }
        return "Inti"
    }
}

struct IntiQuickWidget: Widget {
    let kind = "IntiQuickActions"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QProvider()) { entry in
            QuickActionsView(entry: entry)
        }
        .configurationDisplayName("Atajos")
        .description("Registra un gasto, mueve plata o escanea una factura.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Paquete

@main
struct IntiWidgets: WidgetBundle {
    var body: some Widget {
        IntiAvailableWidget()
        IntiPaymentsWidget()
        IntiQuickWidget()
    }
}
