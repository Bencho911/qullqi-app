# La app y el servidor

La app habla con `inti-backend`. Qué se pide y qué responde está en su `docs/CONTRATO.md`; aquí, cómo lo usa la app.

## Prenderlo

```powershell
flutter run --dart-define=INTI_API_URL=http://10.0.2.2:3000
```

`10.0.2.2` es tu computador visto desde el emulador de Android. La versión de tienda solo acepta `https://`. Sin esa variable la app corre con la demostración, como siempre. Pasar de una a otra en el mismo teléfono borra una vez lo que había: nada inventado puede parecer de la persona.

## Qué garantiza

| Pieza | Qué hace |
|---|---|
| `ApiClient` | Cada operación termina en 40 segundos, con sus repeticiones. Si se pierde la respuesta, repite el mismo envío con la misma llave. Lanza `ApiException` si se sabe que no quedó y `TimeoutException` si no se sabe |
| `ServerCopy` | Todas las listas de la persona. Aplica completo lo que responde cada cambio y después avisa. La guarda cifrada: sin internet se ve lo último, y la pantalla dice que no es de hoy |
| `SessionNotifier` | Entra cuando ya están los datos de esa persona. Se entera si le cerraron la sesión desde otro teléfono. Salir nunca espera al servidor |
| `colombia.dart` | El único sitio que convierte instantes. Dentro de la app, una fecha es lo que marca un reloj en Colombia |

Se piden los cambios al abrir, al volver a la app, cuando vuelve el internet, al deslizar y después de un envío que no se sabe si quedó. Quien necesite pedirlos por otra razón (el lector de avisos entregó algo) llama `ServerCopy.refresh()`.

## Conectar un repositorio

```dart
class ApiPlansRepository implements PlansRepository {
  const ApiPlansRepository(this._copy);

  final ServerCopy _copy;

  @override
  Stream<List<Budget>> watchBudgets() =>
      _copy.watch(ServerList.budgets, budgetFromServer);

  @override
  Future<Budget> createBudget({required String categoryId, …, String? requestId}) async {
    final result = await _copy.change(
      'POST',
      '/budgets',
      body: {'categoryId': categoryId, 'limit': limit, 'ownership': ownership.name},
      key: requestId,
    );
    // Al terminar ya está en su lista: se puede abrir su detalle.
    return budgetFromServer(_copy.find(ServerList.budgets, result['createdId']! as String)!);
  }
}
```

Y en su proveedor, `if (copy != null) return ApiPlansRepository(copy);`, como en `accountsRepositoryProvider`.

- **Leer:** `Json` trae `pick` (con un valor de respaldo para lo que esta versión no conozca), `pesos`, `instant` y `day`. Un objeto que no se pueda leer se salta; los demás se ven.
- **Escribir fechas:** `writeInstant` y `writeDay`. Nunca `toIso8601String` a secas: sin zona, el servidor la rechaza.
- **La llave:** el `requestId` que ya da la pantalla. Sin él, cada llamada es un cambio nuevo.
- **Errores:** `runBusy`, `runOrExplain` y `changeAndTell` ya muestran lo que explica el servidor («Esa factura ya está pagada»). Se decide por `ApiException.code`.

## Probarlo

`test/helpers/fake_server.dart` es un servidor en memoria con las reglas del contrato, y `fake_phone.dart`, un teléfono que recuerda lo que la app guarda, para cerrarla y volver a abrirla.

```dart
final server = FakeServer();
final ana = server.person();
final nequi = ana.account(balance: 850000);
final phone = FakePhone(server);
await phone.signIn(ana);

final app = await phone.open(tester);
server.next(Fault.lost, on: 'POST');     // guarda, y la respuesta se pierde
server.offline = true;                   // sin red
ana.movement(nequi, 50000);              // llegó un aviso del banco
```

Para otra lista basta `server.on('POST', '/budgets', (turn) { … })`.

En una prueba de pantallas el reloj solo corre con `pump`: un envío sin red repite durante 2 segundos antes de fallar.
