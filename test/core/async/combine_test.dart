import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inti/core/async/combine.dart';

void main() {
  const loading = AsyncLoading<int>();
  final failed = AsyncError<int>(Exception('red'), StackTrace.empty);

  test('con todo listo arma el resultado', () {
    final v = combineAsync([
      const AsyncData(2),
      const AsyncData(3),
    ], () => 'listo');
    expect(v.requireValue, 'listo');
  });

  test('si falta una fuente no hay resultado a medias', () {
    var built = false;
    final v = combineAsync([const AsyncData(2), loading], () => built = true);
    expect(v, isA<AsyncLoading<bool>>());
    expect(built, isFalse);
  });

  test('si una falla sin datos, es error aunque otra siga cargando', () {
    final v = combineAsync([loading, failed], () => 1);
    expect(v, isA<AsyncError<int>>());
  });

  test('si falla al actualizar, conserva lo que se veía', () async {
    var fail = false;
    final source = FutureProvider<int>((ref) async {
      if (fail) throw Exception('red');
      return 7;
    }, retry: (_, _) => null);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sub = container.listen(source, (_, _) {});
    await container.read(source.future);

    fail = true;
    container.invalidate(source);
    await expectLater(container.read(source.future), throwsException);
    final now = sub.read();
    expect(now.hasError, isTrue);
    expect(combineAsync([now], () => now.value).value, 7);
    expect(anyStale([now]), isTrue);
    expect(anyStale([const AsyncData(1)]), isFalse);
  });
}
