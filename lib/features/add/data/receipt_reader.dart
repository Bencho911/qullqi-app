import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/api/api_config.dart';
import 'package:inti/core/data/latency.dart';
import 'package:inti/features/add/domain/add_prefill.dart';

/// Por qué no se pudo leer una factura.
enum ReceiptProblem {
  /// La persona no dejó usar la cámara.
  cameraDenied,

  /// Hubo foto, pero no se entiende.
  unreadable,
}

class ReceiptException implements Exception {
  const ReceiptException(this.problem);

  final ReceiptProblem problem;

  @override
  String toString() => 'ReceiptException(${problem.name})';
}

/// Lee una factura con la cámara.
///
/// Es una interfaz: hoy devuelve una factura de ejemplo; la versión con cámara
/// y reconocimiento de texto la reemplaza sin tocar la pantalla. La foto no se
/// guarda: la pantalla se lo promete a la persona.
abstract interface class ReceiptReader {
  /// Abre la cámara (la primera vez, el sistema pide el permiso) y lee la
  /// foto. `null` si se cerró sin tomarla; [ReceiptException] si no se pudo.
  Future<AddPrefill?> read();
}

final receiptReaderProvider = Provider<ReceiptReader>(
  (ref) => ref.watch(apiBaseUrlProvider) != null
      ? const NoReceiptReader()
      : _SampleReceiptReader(ref.watch(mockLatencyProvider)),
);

/// Con el servidor no hay factura de ejemplo, y todavía nadie lee la de verdad:
/// la pantalla ofrece anotarla a mano.
class NoReceiptReader implements ReceiptReader {
  const NoReceiptReader();

  @override
  Future<AddPrefill?> read() async =>
      throw UnsupportedError('Todavía no se leen facturas');
}

class _SampleReceiptReader implements ReceiptReader {
  _SampleReceiptReader(this.latency);

  final Duration latency;

  @override
  Future<AddPrefill?> read() async {
    await Future<void>.delayed(latency * 2);
    return const AddPrefill.receipt(
      amount: 85400,
      title: 'Éxito Calle 80',
      categoryId: 'mercado',
      nit: '890.900.608-9',
    );
  }
}
