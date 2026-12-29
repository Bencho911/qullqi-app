import 'dart:async';

import 'package:flutter/material.dart';
import 'package:inti/features/bank_notices/data/bank_notice_reader.dart';

/// Enciende el lector de avisos sin las pantallas de Inti, para probarlo en un
/// teléfono (docs/avisos/PRUEBAS_ANDROID.md):
///
///     flutter run -t tool/lector_avisos.dart
///
/// Con `--dart-define=PERSONA=luis` entra otra persona.
const _server = String.fromEnvironment(
  'SERVIDOR',
  defaultValue: 'http://10.0.2.2:3777',
);
const _owner = String.fromEnvironment('PERSONA', defaultValue: 'ana');

/// Contra el servidor de verdad: lo que respondió `POST /v1/capture/devices`.
const _device = String.fromEnvironment(
  'TELEFONO',
  defaultValue: 'prueba-$_owner',
);
const _secret = String.fromEnvironment('SECRETO', defaultValue: 'secreto');

void main() => runApp(const MaterialApp(home: _Panel()));

class _Panel extends StatefulWidget {
  const _Panel();

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  final _reader = NativeBankNoticeReader();
  late final Timer _timer;
  String _text = '';

  @override
  void initState() {
    super.initState();
    _reader.delivered.listen((n) => debugPrint('LECTOR entregó $n'));
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _look());
    unawaited(_link());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _link() => _reader.link(
    server: _server,
    device: _device,
    secret: _secret,
    owner: _owner,
  );

  /// Muestra cómo va y, si cambió, lo deja en la consola.
  Future<void> _look([BankReaderState? known]) async {
    final s = known ?? await _reader.state();
    final text =
        '${s.support.name} · ${s.status.name} · de ${s.owner} · '
        'pendientes ${s.pending} · huecos ${s.gaps} · tapados ${s.covered} · '
        'catálogo ${s.catalogVersion} · rechazo ${s.rejected}';
    if (text != _text) debugPrint('LECTOR $text');
    if (mounted) setState(() => _text = text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_text),
          for (final (label, action) in <(String, Future<void> Function())>[
            ('Dar el permiso', _reader.openPermission),
            ('Probar', () => _reader.test().then(_look)),
            ('Vincular', _link),
            ('Cerrar la sesión', _reader.stop),
            ('Borrar todo', () => _reader.stop(erase: true)),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: FilledButton(
                onPressed: () => unawaited(action()),
                child: Text(label),
              ),
            ),
        ],
      ),
    ),
  );
}
