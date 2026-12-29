import Flutter
import UIKit

/// El botón «Pegar» de iOS, dentro de Flutter: pega sin que el teléfono pregunte. `Clipboard.getData` sí hace
/// salir «¿Permitir pegar?» cada vez.
///
/// Solo entrega el texto, por su propio canal (`<viewType>/<id de la vista>`, método `pegado`): la pantalla lo
/// muestra y después lo guarda con `pegar`.
final class PasteButton: UIView, FlutterPlatformView {
    static let viewType = "co.inti.app/pegar"
    private let channel: FlutterMethodChannel

    init(frame: CGRect, channel: FlutterMethodChannel) {
        self.channel = channel
        super.init(frame: frame)
        pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
        // En iOS 15 no existe: allí la pantalla deja pegar en el campo de texto.
        guard #available(iOS 16.0, *) else { return }
        let look = UIPasteControl.Configuration()
        look.displayMode = .iconAndLabel
        look.cornerStyle = .capsule
        let button = UIPasteControl(configuration: look)
        button.target = self
        button.frame = bounds
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Se crea desde Flutter") }

    func view() -> UIView { self }

    override func paste(itemProviders: [NSItemProvider]) {
        guard let provider = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
        provider.loadObject(ofClass: NSString.self) { text, _ in
            guard let text = text as? String else { return }
            DispatchQueue.main.async { self.channel.invokeMethod("pegado", arguments: text) }
        }
    }
}

final class PasteButtonFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        PasteButton(
            frame: frame,
            channel: FlutterMethodChannel(name: "\(PasteButton.viewType)/\(viewId)", binaryMessenger: messenger)
        )
    }
}
