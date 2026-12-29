import UIKit

/// «Compartir › Inti», para el aviso de un banco que faltó. Lo deja en la cola de la app, que lo entrega
/// cuando la persona la abre. Sin Flutter: iOS le da muy poca memoria a una extensión.
///
/// Info.plist la busca por este nombre.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private enum Outcome {
        case saved, nothing, off, failed

        var title: String {
            switch self {
            case .saved: return "Guardado"
            case .nothing: return "Aquí no hay nada que guardar"
            case .off: return "Primero activa la lectura en Inti"
            case .failed: return "No pudimos guardarlo"
            }
        }

        var detail: String {
            switch self {
            case .saved: return "Lo verás al abrir Inti."
            case .nothing: return "Comparte el mensaje completo de tu banco. Las claves no se guardan."
            case .off: return "Abre Inti, activa la lectura de los avisos de tus bancos y vuelve a compartirlo."
            case .failed: return "Copia el mensaje y pégalo en Inti."
            }
        }
    }

    private let heading = UILabel()
    private let detail = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        layOut()
        readText { [weak self] text in self?.show(Self.keep(text)) }
    }

    private static func keep(_ text: String) -> Outcome {
        guard AlertSettings.isOnForShare, let root = AlertStore.groupRoot else { return .off }
        // Sin la lista de bancos: el texto lo escogió la persona. Solo se mira que no sea una clave.
        let gate = AlertGate(packages: [], senders: [], names: [])
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let safe = gate.keep(BankAlert(source: .share, text: text)) else { return .nothing }
        do {
            try AlertStore(roots: [root]).append(safe)
            return .saved
        } catch {
            return .failed
        }
    }

    private func readText(_ done: @escaping (String) -> Void) {
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        let providers = items.flatMap { $0.attachments ?? [] }
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else {
            // Algunas apps mandan el texto en el propio elemento.
            done(items.compactMap { $0.attributedContentText?.string }.first ?? "")
            return
        }
        provider.loadObject(ofClass: NSString.self) { text, _ in
            let text = text as? String ?? ""
            DispatchQueue.main.async { done(text) }
        }
    }

    private func show(_ outcome: Outcome) {
        heading.text = outcome.title
        detail.text = outcome.detail
        UIAccessibility.post(notification: .screenChanged, argument: heading)
    }

    private func layOut() {
        view.backgroundColor = .systemBackground
        heading.font = .preferredFont(forTextStyle: .title2)
        detail.font = .preferredFont(forTextStyle: .body)
        detail.textColor = .secondaryLabel
        for label in [heading, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textAlignment = .center
        }

        var look = UIButton.Configuration.filled()
        look.title = "Listo"
        look.cornerStyle = .capsule
        look.buttonSize = .large
        let button = UIButton(configuration: look, primaryAction: UIAction { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })

        let stack = UIStackView(arrangedSubviews: [heading, detail, button])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(28, after: detail)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.readableContentGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.readableContentGuide.trailingAnchor, constant: -16),
        ])
    }
}
