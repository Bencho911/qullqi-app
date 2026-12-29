# Para quien siga: persona o IA

Estado al 29 de diciembre de 2026, rama `conectar-backend`. El servidor (`inti-backend`, rama `backend-completo`) está completo; lee primero su `docs/CONTINUAR.md`. Aquí, lo de la app.

## 1. En qué va

| Parte | Estado |
|---|---|
| El rediseño y todas las pantallas, con la demostración | Listo (`rediseno-integral`, ya en GitHub) |
| Cliente HTTP, copia cifrada de los datos, hora de Colombia | Listo: [SERVIDOR.md](SERVIDOR.md) |
| Registro, entrada, sesión, perfil, dispositivos, ajustes y respuestas | Conectado y probado contra el servidor real |
| Cuentas y movimientos | **Solo se leen.** Guardar, cambiar o borrar falla, y lo dice |
| Operaciones separadas en interfaces (`Ledger`, `BusinessLedger`, `Billing`, `CommitmentPayments`, `AccountOwner`, `RuleKeeper`, `StatementImporter`) | Lista la versión local; **falta la del servidor** |
| Todo lo demás (negocio, planes, inversiones, grupos, pagos fijos, reglas) | **Sin conectar** |
| Lector de avisos en Android | Listo, y probado en un emulador con el servidor real |
| Lector de avisos en iPhone | Escrito. **Nunca se ha compilado ni probado** |
| Pantallas de los avisos del banco | **No existen.** Nadie llama todavía a `BankNoticeReader.link()` |

**No le entregues a nadie una versión con `INTI_API_URL` todavía.** Lo que no está conectado vive solo en memoria: se pierde al cerrar la app. Además, el lector de extractos en PDF y Excel devuelve movimientos de ejemplo y los enlaces de pago inventan direcciones. Sin esa variable, la app es la demostración de siempre.

## 2. Qué sigue, en orden

Cada paso se puede entregar aparte. Los marcados con ∥ se pueden hacer a la vez.

1. **La plata.** `ApiLedger`, lo que escribe `ApiAccountsRepository`, pagos fijos y meses, reglas, importar extractos. El 409 `movement_exists` pregunta «Ya tienes uno igual. ¿Es el mismo?».
2. ∥ **El negocio.** Los cuatro repositorios, `ApiBusinessLedger` y `ApiBilling`. Preguntar «¿Cuánto entró?» al cobrar: a una empresa le descuentan retenciones, y sin ese dato el depósito que avisa el banco no se reconoce y puede contarse dos veces.
3. ∥ **Planes, inversiones y con otras personas.** Las entidades de inversión quedan como «no se conecta».
4. ∥ **Activar los avisos** (sección 3).
5. ∥ **Resolver los avisos** (sección 3).
6. ∥ **Lo que hoy no se puede hacer y una persona real necesita**: crear, cambiar y eliminar un pago fijo; agregar una tarjeta a mano; corregir el saldo (`sayBalance` ya existe, sin pantalla) y el corte de una tarjeta cuando pasa su fecha; anotar el pago de una tarjeta como traslado; corregir el valor o la fecha de un movimiento mal leído.
7. **Apagar con servidor lo que no tiene respaldo**: mover plata, escanear una factura, enlaces de pago, invitar al contador, PDF y Excel.
8. Tasas del día (`GET /rates`) en vez de las fijas, y `PUT /me/devices/current`.
9. Las 36 pruebas de [avisos/PRUEBAS_ANDROID.md](avisos/PRUEBAS_ANDROID.md) que faltan, y en teléfonos de verdad. En iPhone, [avisos/IPHONE.md](avisos/IPHONE.md): T1, T2, T4 y T5 van **antes** de prometer nada.
10. Las dos revisiones acordadas, por alguien que no lo construyó.

La tabla de [rediseno/ENTREGA.md](rediseno/ENTREGA.md) dice qué pedido corresponde a cada método. `ledgerProvider`, `businessLedgerProvider` y `billingProvider` esperan la versión local de sus repositorios: un repositorio y su operación se cambian **juntos**, o falla al abrir.

## 3. Cómo deben ser las pantallas de los avisos

Con servidor, ninguna pantalla dice «conectar tu banco», «permiso del banco» ni «Open Finance»: los movimientos llegan porque Inti lee lo que el banco le avisa a la persona. «Aviso» a secas es lo que dice Inti; lo del banco es «los avisos de tu banco».

**Agregar un banco** (reemplaza a conectar):
1. Escoger el banco del catálogo (`GET /capture/catalog`). Los que no tienen `proven` dicen «En prueba». Al final, «Agregar una cuenta a mano».
2. Qué tiene ahí: ahorros, corriente o tarjeta.
3. La primera vez, la autorización: qué lee, qué descarta, cuánto se guarda, cómo se apaga, y que puede usar Inti sin esto. Google Play la exige antes del permiso. Hay un texto propuesto en `inti-backend/docs/analisis/seguridad-operacion.md`, sección 1.3; lo tiene que ver un abogado.
4. El permiso del teléfono. Avisar antes que Android dirá que Inti podrá leer **todas** las notificaciones, y que las demás se descartan ahí mismo. Al volver, mirar `bankReaderStateProvider`.
5. «¿Cuánto tienes ahora en Nequi?». Desde ahí Inti suma y resta. En una tarjeta, lo que debe y su corte.
6. Los últimos cuatro de la cuenta y de la tarjeta débito, si quiere: así no hay que preguntarle después.
7. `POST /capture/devices`, `link()`, `test()`, y «Esperando el primer aviso de Nequi» con la `note` del banco (qué activar y desde qué valor avisa).

**Cómo va la lectura**: en Cuentas, «Leyendo los avisos de 2 bancos, hace 2 h» o, en rojo, «Inti dejó de leer…» con el botón para arreglarlo. Adentro: cada banco con su último aviso, «Probar ahora», los ratos sin leer (`gaps`), los bancos callados (`quiet`), los que se ofrecen (`offers`), todo lo leído (`GET /notices`) y «Dejar de leer». El silencio nunca puede parecer que todo está bien.

**Lo que hay que preguntar** (lista `notices`) va en «Por resolver», de a uno, con la respuesta a un toque: «¿Fueron dos compras?», «¿De cuál cuenta es?», «¿Cuánto te llegó?», «¿Qué fue?». La tabla está en el contrato, 8.3. Se puede deshacer.

**El detalle de un movimiento** muestra el aviso que lo trajo (`GET /transactions/{id}/notices`) y deja corregirlo.

**En iPhone**, `ReaderSupport` dice qué ofrecer: todo (iOS 27), solo mensajes de texto (17 a 26) o pegar a mano.

## 4. Cómo trabajar aquí

- [SISTEMA_DE_DISENO.md](SISTEMA_DE_DISENO.md) manda en diseño y en palabras; [SERVIDOR.md](SERVIDOR.md), en cómo se conecta un repositorio.
- Una pantalla nueva entra en `test/helpers/screens/`, y se mira en claro, oscuro, 320 px y letra al 200 %.
- Las pruebas, por carpetas: completa son unas 7.700 y tarda. Dos miden tiempo y pueden fallar con el computador ocupado.
- **Contra el servidor de verdad**: `docker compose up -d --build` en `inti-backend` (el código del registro es siempre `123456`) y

  ```bash
  flutter test --dart-define=INTI_TEST_SERVER=http://127.0.0.1:3000 test/core/api/contract_test.dart
  ```

  Lo que conectes se prueba así también, no solo con `fake_server.dart`.
- **Al entrar, la app espera a que cada `StreamProvider` y `FutureProvider` abierto traiga algo** (`replaceMemory`). Uno que pueda pasar días callado no puede ser un proveedor: nadie entraría.
- Android necesita `JAVA_HOME` en `C:/Program Files/Android/Android Studio/jbr`.

### Probar el lector en el emulador con el servidor real

1. Registra una persona por la API, agrégale una cuenta con `keptBy: "notices"` y pide `POST /capture/devices`.
2. `flutter run -t tool/lector_avisos.dart` con `--dart-define` de `SERVIDOR=http://10.0.2.2:3000`, `PERSONA`, `TELEFONO` y `SECRETO` (el id de la persona y lo que respondió el paso 1).
3. Da los permisos (`avisos/PRUEBAS_ANDROID.md`, sección 1) y abre una vez la app de mensajes.
4. SMS: `adb emu sms send 890806 'NEQUI: Pagaste 2.950,00 en METRO'`. Notificaciones con el nombre de un banco: `bash tool/banco_falso/hacer.sh com.nequi.MobileApp`, instala el `.apk`, dale `POST_NOTIFICATIONS` y

   ```bash
   adb shell am broadcast -f 0x20 -n com.nequi.MobileApp/falso.Avisar --ei id 1 --es titulo "$(printf Envío | base64)" --es texto "$(printf 'JUAN te envió $50.000, ¡lo mejor!' | base64 -w0)"
   ```
