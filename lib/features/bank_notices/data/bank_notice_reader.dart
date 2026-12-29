import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Si este teléfono deja leer los avisos de los bancos.
enum ReaderSupport {
  yes,

  /// iPhone sin iOS 27: solo los mensajes de texto, no las notificaciones.
  messagesOnly,

  /// iPhone más viejo: solo lo que la persona pegue o comparta.
  byHand,

  /// Android Go de los primeros: el sistema no lo permite.
  lowMemory,

  /// Inti está en el perfil de trabajo. Instalada en el personal sí puede.
  workProfile,

  /// No es un teléfono, o esta compilación no trae el lector.
  unavailable,
}

/// Si el lector de verdad oye. El permiso solo no prueba nada.
enum ReaderStatus {
  /// Se probó y oye.
  ok,

  /// Tiene permiso, pero no se ha podido probar. No es lo mismo que [ok].
  unproven,

  /// Tiene permiso y no oye: hay que apagar y prender el permiso.
  deaf,

  /// No tiene el permiso, o se lo quitaron.
  noAccess,
}

/// Cómo va la lectura en este teléfono.
@immutable
class BankReaderState {
  const BankReaderState({
    required this.support,
    this.status = ReaderStatus.noAccess,
    this.owner,
    this.rejected,
    this.pending = 0,
    this.gaps = 0,
    this.covered = 0,
    this.checkedAt,
    this.noticeAt,
    this.catalogVersion = 0,
  });

  final ReaderSupport support;
  final ReaderStatus status;

  /// El id de la persona para la que lee; `null` si está apagado. Si no es el
  /// de la sesión abierta, hay que apagarlo.
  final String? owner;

  /// Con qué código dejó de recibirlo el servidor (`device_unknown`,
  /// `consent_required`). Sigue leyendo y guardando: hay que pedir otra
  /// credencial y volver a llamar a [BankNoticeReader.link].
  final String? rejected;

  /// Avisos guardados que todavía no llegan al servidor.
  final int pending;

  /// Ratos sin leer que el servidor todavía no sabe.
  final int gaps;

  /// Mensajes que Android tapó y no se sabe si eran de un banco. Si hay varios,
  /// ayuda apagar las «notificaciones mejoradas» del teléfono.
  final int covered;

  /// La última vez que se probó.
  final DateTime? checkedAt;

  /// La última vez que oyó a un banco.
  final DateTime? noticeAt;

  final int catalogVersion;

  /// Si se le puede decir a la persona que sus movimientos están entrando.
  bool get works =>
      owner != null && status == ReaderStatus.ok && rejected == null;
}

/// Lee los avisos de los bancos en este teléfono, también con Inti cerrada.
///
/// La app no interviene en la lectura: pide el permiso, dice para quién se lee
/// y mira cómo va. Cada aviso se guarda en el teléfono antes de cualquier otra
/// cosa y sale de ahí cuando el servidor dice que ya lo tiene.
abstract interface class BankNoticeReader {
  /// Cómo va. El permiso se da y se quita en los ajustes del teléfono: hay que
  /// volver a mirarlo al regresar (ver [bankReaderStateProvider]).
  Future<BankReaderState> state();

  /// Abre la página donde se le da a Inti el permiso de leer avisos. Devuelve
  /// `false` si este teléfono no deja: hay que decir por dónde se llega.
  Future<bool> openPermission();

  /// Empieza a leer para [owner], el id de la persona. [server] va sin `/v1`;
  /// [device] y [secret] son lo que respondió `POST /v1/capture/devices`.
  ///
  /// Lee desde este momento: lo que ya estaba en la barra pudo ser de quien
  /// usaba antes el teléfono. A quien vuelve sí se le rescata lo que llegó
  /// mientras no estaba. Si lo guardado es de otra persona, primero se borra.
  Future<void> link({
    required String server,
    required String device,
    required String secret,
    required String owner,
  });

  /// Deja de leer. Antes intenta entregar lo que falte, durante cinco segundos
  /// como mucho: por eso va antes de cerrar la sesión en el servidor.
  ///
  /// Devuelve cuántos avisos quedaron sin salir. Se quedan en el teléfono a
  /// nombre de la persona y se entregan cuando vuelva; con [erase] se borran.
  Future<int> stop({bool erase = false});

  /// Prueba ahora mismo que sí oye. Puede tardar un minuto si hay que volver a
  /// engancharlo.
  Future<BankReaderState> test();

  /// Usa este catálogo (`GET /v1/capture/catalog`) si es más nuevo. El lector
  /// también lo baja solo. Devuelve la versión que quedó en uso.
  Future<int> useCatalog(String json);

  /// Guarda un aviso que la persona pegó. `false` si ahí no hay nada del banco.
  Future<bool> paste(String text);

  /// Cuántos avisos recibió el servidor, cada vez que recibe. Es el momento de
  /// pedirle los cambios.
  Stream<int> get delivered;
}

/// Donde no se puede: lo que no es un teléfono, y las pruebas.
class NoBankNoticeReader implements BankNoticeReader {
  const NoBankNoticeReader();

  @override
  Future<BankReaderState> state() async =>
      const BankReaderState(support: ReaderSupport.unavailable);

  @override
  Future<bool> openPermission() async => false;

  @override
  Future<void> link({
    required String server,
    required String device,
    required String secret,
    required String owner,
  }) async => throw UnsupportedError('Aquí no se pueden leer avisos');

  @override
  Future<int> stop({bool erase = false}) async => 0;

  @override
  Future<BankReaderState> test() => state();

  @override
  Future<int> useCatalog(String json) async => 0;

  @override
  Future<bool> paste(String text) async => false;

  @override
  Stream<int> get delivered => const Stream.empty();
}

/// El lector real se pone en `main`; por defecto no se puede.
final bankNoticeReaderProvider = Provider<BankNoticeReader>(
  (_) => const NoBankNoticeReader(),
);

/// Cómo va la lectura. El permiso se cambia afuera: se vuelve a mirar cada vez
/// que se regresa a Inti.
final bankReaderStateProvider = FutureProvider<BankReaderState>((ref) {
  final life = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(life.dispose);
  return ref.watch(bankNoticeReaderProvider).state();
});

/// El lector del teléfono. Lo que falle se lanza: la app no puede creer que
/// está leyendo si no quedó. Sin la parte nativa, es «no se puede».
class NativeBankNoticeReader implements BankNoticeReader {
  NativeBankNoticeReader() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'entregado') _delivered.add(call.arguments as int);
    });
  }

  /// Lo atienden `CaptureBridge.kt` y `BankNoticesPlugin.swift`.
  static const _channel = MethodChannel('co.inti.app/avisos');

  final _delivered = StreamController<int>.broadcast();

  @override
  Stream<int> get delivered => _delivered.stream;

  @override
  Future<BankReaderState> state() => _ask('estado');

  @override
  Future<BankReaderState> test() => _ask('probar');

  Future<BankReaderState> _ask(String method) async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(method);
      if (map == null) throw StateError('El lector no respondió');
      return _read(map);
    } on MissingPluginException {
      return const BankReaderState(support: ReaderSupport.unavailable);
    }
  }

  static BankReaderState _read(Map<String, Object?> map) {
    DateTime? time(String key) => switch (map[key]) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    };
    int count(String key) => map[key] as int? ?? 0;
    return BankReaderState(
      support: switch (map['support']) {
        'low_memory' => ReaderSupport.lowMemory,
        'work_profile' => ReaderSupport.workProfile,
        'messages_only' => ReaderSupport.messagesOnly,
        'by_hand' => ReaderSupport.byHand,
        _ => ReaderSupport.yes,
      },
      status: switch (map['status']) {
        'ok' => ReaderStatus.ok,
        'deaf' => ReaderStatus.deaf,
        'no_access' => ReaderStatus.noAccess,
        _ => ReaderStatus.unproven,
      },
      owner: map['owner'] as String?,
      rejected: map['rejected'] as String?,
      pending: count('pending'),
      gaps: count('gaps'),
      covered: count('covered'),
      checkedAt: time('checkedAt'),
      noticeAt: time('noticeAt'),
      catalogVersion: count('catalogVersion'),
    );
  }

  @override
  Future<bool> openPermission() async =>
      await _channel.invokeMethod<bool>('permiso') ?? false;

  @override
  Future<void> link({
    required String server,
    required String device,
    required String secret,
    required String owner,
  }) => _channel.invokeMethod<void>('vincular', {
    'server': server,
    'device': device,
    'secret': secret,
    'owner': owner,
  });

  @override
  Future<int> stop({bool erase = false}) async {
    try {
      return await _channel.invokeMethod<int>('desvincular', {
            'erase': erase,
          }) ??
          0;
    } on MissingPluginException {
      return 0; // Sin lector no hay nada que apagar.
    }
  }

  @override
  Future<bool> paste(String text) async =>
      await _channel.invokeMethod<bool>('pegar', text) ?? false;

  @override
  Future<int> useCatalog(String json) async =>
      await _channel.invokeMethod<int>('catalogo', json) ?? 0;
}
