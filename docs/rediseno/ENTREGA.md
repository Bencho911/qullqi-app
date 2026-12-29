# Entrega del rediseño

Qué cambió, cómo se comprobó, qué decidí por ti y qué queda en tus manos. Las razones están en el [diagnóstico](DIAGNOSTICO.md), la dirección en [direcciones](DIRECCION.md) y las reglas para seguir en el [sistema de diseño](../SISTEMA_DE_DISENO.md).

## La dirección: Terrazas

Inti resta de lo que tienes lo que vence en 30 días. Esa resta ahora se ve: cada pago es un bloque, la tierra es lo que queda libre y el sol se apoya en esa línea. Es el único dibujo de la app y sale de su regla central, así que explica en vez de decorar. El tema claro es el día y el oscuro, la noche del mismo paisaje.

Ganó entre tres porque es la única en la que la forma *es* la información: responde de un vistazo, explica el porqué y ninguna otra app de plata se ve así.

## Antes y después

Las cuatro pestañas:

![Inicio, Movimientos, Planes y Cuentas](img/antes-despues-1.png)

Registrar, mover y pagar:

![Registrar, mover y pagar](img/antes-despues-2.png)

Negocio, personas y perfil:

![Negocio, personas y perfil](img/antes-despues-3.png)

Bienvenida, bloqueo, patrimonio y una meta:

![Bienvenida, bloqueo, patrimonio y una meta](img/antes-despues-4.png)

De noche, en iPhone:

![Cinco pantallas de noche en iPhone](img/noche-iphone.png)

## Lo que se quitó

- Los componentes anteriores: tarjetas, botones, avisos breves, filas, cabeceras y campos.
- La letra Plus Jakarta Sans y los íconos de Material. Quedan Archivo y Lucide; el calendario de Android es del sistema y conserva los suyos.
- La ruta `/desbloquear`: el bloqueo ahora es una capa encima, no una pantalla.
- Pantallas repetidas: Reportes y Resúmenes son una sola.
- Textos que prometían lo que la app no hace: emitir facturas, "sin costo", avisos de seguridad.

Ninguna función se quitó. Lo que vivía en el Perfil se movió a donde se usa: los bancos a Cuentas, el negocio al Inicio, compartir a Cuentas, los impuestos a Planes y al negocio, y las reglas a Movimientos. A todo eso se llega también sin haber agregado una cuenta.

## Lo que se rehízo

| Área | Lo principal |
|---|---|
| Inicio | La cifra, el paisaje que se recorre con el dedo, lo que hay por resolver y lo que viene |
| Movimientos | El mes en barras, una cifra que obedece a los filtros y un detalle que se corrige ahí mismo |
| Registrar, mover y pagar | Monto, teclado y botón siempre a la vista; cuatro resultados posibles al mover plata |
| Planes | Pagos con lo que te queda después de cada uno, presupuestos contra los días del mes y metas como escalones |
| Cuentas | Lo que tienes y lo que debes, de cuándo es cada saldo y qué cuesta pagar solo el mínimo |
| Negocio | Lo que te deben con su fecha, un pago por confirmar a la vez y qué registra Inti y qué no |
| Con otras personas | Quién está arriba y quién abajo, y qué falta para quedar a mano |
| Acceso y perfil | Registro en cuatro pasos, bloqueo con el sol, y un Perfil solo con tu cuenta y tus ajustes |
| Marca | Ícono (también el temático de Android, los de noche y teñido de iPhone y el de los avisos) y arranque de día y de noche |

## Lo que se agregó

- **Pantallas:** Pagos en Planes, movimientos de una sola cuenta y gastos de una categoría.
- **Deshacer** en casi todo lo que se borra, se cobra, se paga o se separa.
- **Registrar:** centavos en cuentas en dólares y euros, y a dónde llegó un retiro o un traslado.
- **Para el negocio:** concepto, número real y fecha en cada factura, cantidad en las cotizaciones y varios repartos en los gastos de grupo.
- **Privacidad:** los saldos no se ven en el selector de apps al salir de Inti; al cerrar sesión o eliminar la cuenta no queda nada de una persona para la siguiente; los tres intentos del PIN se cuentan en toda la app.
- **Dependencias:** `lucide_icons_flutter` (íconos), `connectivity_plus` (saber si hay internet) y `share_plus` (hoja de compartir). `local_auth_android` y `local_auth_darwin` ya venían con `local_auth`; se declaran para que el diálogo de la huella salga en español.

## Lo que se corrigió de antes

La revisión también encontró fallas que venían de la versión anterior. Las que más cambian lo que ves:

- El IVA de un bimestre desaparecía el día en que el bimestre se cerraba, 11 días antes de tener que pagarlo.
- Un pago fijo ya pagado se restaba dos veces del disponible y nunca pasaba al mes siguiente.
- Los resúmenes comparaban con meses que Inti había visto a medias, y mostraban ahorros que no existían.
- Repetir un traslado que se quedó sin respuesta podía mandar la plata dos veces.
- Un monto con decimales en una factura quedaba multiplicado por 100.
- Al importar un extracto se podía leer la columna equivocada y cambiar el signo o el valor.
- Deshacer un gasto hecho con tarjeta no dejaba la tarjeta como estaba.
- «Últimos 30 días» sumaba 31.
- Importar el extracto del mes pasado hacía ver muy barato el día típico, y escondía la advertencia de que la plata no alcanzaba.
- Con las cuentas en rojo y nada por pagar, decía que faltaba plata para los pagos.
- El 1 de enero, la ayuda para la renta quedaba en cero, justo cuando se declara el año que se acaba de cerrar.
- Una factura mensual que no se alcanzó a registrar desaparecía al cambiar de mes.
- Lo de una persona le quedaba a la siguiente que entrara en el mismo teléfono.

## Cómo se comprobó

- **Nueve revisiones de quienes no participaron.** La primera encontró 50 problemas graves; la segunda, 11; la tercera, 4; la cuarta, 1; la quinta, 6, casi todos por tocar dos cosas seguidas mientras la primera se guardaba; la sexta, 8, casi todos en los primeros días de alguien que llega sin nada; la séptima, 7, con el reloj andando y saliendo a mitad de un guardado; la octava, 2, la otra mitad de algo ya corregido; la novena y última, 6, casi todos con un banco que deja de actualizarse. Cada arreglo quedó con su prueba.
- **2.456 pruebas** pasan y el analizador no da avisos.
- **376 pantallas y estados en doce teléfonos:** pequeño, acostado, dividido, tableta, iPhone de noche, negrita, letra al 130 y al 200 %, y con el teclado abierto. En cada una se revisa que nada se corte ni se tape, que ningún monto se parta, que cada control tenga nombre y mida 48 puntos, el contraste, lo que oye el lector y que el teclado no tape ni suelte ningún campo. Incluyen los primeros días: sin cuentas, con un solo gasto o en rojo.
- **Vidas simuladas:** unas 175 personas inventadas que usan Inti al azar de octubre a marzo, unos 10.000 pasos. Después de cada uno se compara lo que dice la app con lo que debería.
- **Decisiones cruzadas:** Más de 30.000 secuencias al azar de cobrar, pagar, corregir, borrar y deshacer sin esperar, con la red fallando en medio. Los saldos cuadraron con los movimientos en todas.
- **La versión de tienda en un Android emulado:** entrar, crear el PIN, registrar un gasto con el teclado del teléfono, recordatorios, compartir, quedarse sin internet, girar, pasar a noche y agrandar la letra. Sin errores.
- **Fluidez, en ese mismo emulador:** armar un cuadro toma unas 3 milésimas en los gestos comunes y casi ninguno pasa de 16, que es el límite para que se vea fluido.

## Lo que no se pudo comprobar aquí

- **iPhone de verdad.** Este computador es Windows: las pantallas de iPhone se vieron con sus medidas y costumbres, pero la app no se ha compilado ni abierto en uno. Lo nativo (widgets, Siri, ícono de noche) está escrito y sin probar.
- **Una persona usando TalkBack o VoiceOver.** Lo que oye el lector se revisó pantalla por pantalla con pruebas, no con alguien que lo use a diario.
- **Huella y rostro** en un teléfono real.
- **La versión firmada para la tienda.** Hoy se firma con la llave de pruebas.

## Decisiones que tomé por ti

Se pueden cambiar; cada una está en un solo lugar del código.

**De marca y de forma**

- La app se sigue llamando Inti. El dibujo, los colores, la letra y los íconos son nuevos.
- Android y iPhone comparten la marca y no las costumbres: en iPhone la barra flota, las fechas son ruedas y las hojas se separan del borde.
- Reportes y Resúmenes son una sola pantalla, y el Perfil quedó solo con tu cuenta y tus ajustes.

**De plata**

- Un pago vencido se sigue restando del disponible hasta que digas que ya lo hiciste. Si son varios meses del mismo pago, salen en un solo renglón con lo que suman, y se marcan de una vez o uno por uno.
- Lo que gastas en un día típico no cuenta los pagos grandes y únicos (un proveedor, el IVA, un pago fijo). Quien lleva menos de una semana todavía no ve esa cifra ni con cuánto terminaría el mes: con dos días de datos sería inventada.
- Los promedios, las comparaciones con el mes pasado y los topes sugeridos usan solo los días que Inti vio. Si empezaste el 24 de octubre, en noviembre dice que de octubre solo vio una parte, en vez de decir que gastaste muchísimo más. Tampoco cuentan como días sin gastar una pausa de más de dos semanas, ni lo que pasó después de que a un banco se le venciera el permiso. Cuando un banco lleva una semana sin actualizarse, lo dicen también Movimientos, Presupuestos, Resúmenes y tu negocio.
- Una cuenta que llevas a mano y queda en menos de cero sale en «Por resolver»: falta anotar plata que entró. Un toque lleva a registrar el ingreso, y con «Ya lo sé» no insiste, salvo que la cuenta se recupere y vuelva a caer.
- Si repites «Ya lo pagué» con otra cuenta mientras se guarda, vale la última que dijiste y se descuenta una sola vez.
- Una tarjeta pagada de más dice «A tu favor» y cuánto. No suma al patrimonio ni al disponible.
- Una cuenta en dólares o euros guarda los centavos. Si se cambia a pesos, se quitan: se guarda lo que se ve.
- El patrimonio de meses anteriores se rotula como estimado, porque se calcula hacia atrás.
- De enero a octubre, Impuestos muestra primero el año que se declara y debajo lo que va del actual. A tu contador le puedes mandar el año pasado completo.
- El estimado del 4x1000 no cuenta lo que pagas en efectivo.
- Una factura mensual sin registrar sigue pendiente hasta que llega el día de la siguiente. Registrarla tarde no le quita su lugar a la de este mes.
- Al deshacer una importación, la factura que se había pagado con uno de esos depósitos vuelve a quedar pendiente, y la app lo dice.

**De uso**

- Al abrir o cerrar una hoja, o al salir con un botón, los toques esperan 0,4 segundos: el segundo de un doble toque no puede elegir por ti.
- Lo que decides mientras se guarda otra cosa espera su turno, en el orden en que lo pediste. Cómo quedó se dice aunque ya estés en otra pantalla.
- Si dejas de esperar a un banco y lo conectas otra vez, es la misma conexión: la cuenta no queda repetida y vale lo último que respondiste.
- Si repites un traslado que se quedó sin respuesta, es el mismo y no sale dos veces. Si tu saldo ya bajó, el primero salió y el que pides es otro.
- Al conectar un banco que ya llevabas a mano, pregunta si es el mismo. No elimina nada sola: podrías tener dos cuentas ahí.
- «Deshacer» dura 10 segundos, y 30 si usas lector de pantalla o teclado físico. Se va antes si empiezas otra cosa, porque parecería el de la nueva. Al completar una meta sale cuando vuelves de la celebración, porque allá taparía los botones.
- El ajuste para mostrar montos en los widgets sale solo en iPhone: en Android todavía no hay widgets.

**Técnicas**

- La versión de tienda de Android ahora puede usar internet. Antes solo podía la de pruebas, y habría fallado el día de conectar el servidor.
- La compilación de iPhone en la nube quedó fija en Flutter 3.47.7, la que se probó, y no en la última que salga.

## Lo que solo tú puedes decidir

**De producto**

- Si lo separado para metas y los cobros que se repiten deben restarse del disponible. Hoy no restan: lo de las metas se dice al explicar el cálculo, y lo de los cobros que se repiten, en Planes › Pagos y en su propia lista.
- Si hacen falta pantallas para lo que hoy no se puede: editar una meta o retirar plata de ella, crear o cambiar pagos fijos, editar un movimiento, una factura o una cotización ya guardados, corregir el saldo de una cuenta a mano, marcar una cuenta exenta de 4x1000 y pagarle a un proveedor con tarjeta.
- Si el ritmo de una meta se calcula con el promedio de tres meses, como hoy.
- Si dividir una cuenta debe anotar tu parte como gasto, y si las personas repetidas se pueden unir.
- Los recordatorios salen a las 9 de la mañana, o a las 8 si algo vence ese día. Por eso las horas de silencio que se pueden elegir hoy no cambian nada: sirven cuando haya avisos a otras horas.

**Con un experto**

- Un contador: la fecha del IVA según el último dígito del NIT, el calendario tributario, la UVT de cada año y si el archivo que se exporta le sirve.
- Un abogado: los textos legales y la autorización de datos (leyes 1581 y 1266).

**Con un aliado**

- Enlaces de pago, invitación al contador, lectura de facturas con la cámara, verificación por SMS y dispositivos con tu cuenta. Las pantallas están completas; hoy responden con datos de demostración.

## Para tu backend

Los repositorios (`*Repository`) leen, crean y cambian una cosa a la vez. Lo que cambia varias se le pide a una operación, y es un solo pedido: el servidor lo hace completo o no lo hace. Las versiones de hoy (`Local…`) lo hacen por pasos y, si uno falla, deshacen los demás. Esos pasos (mover un saldo por diferencia, marcar una factura como pagada) solo existen ahí: el servidor no los tiene que ofrecer.

| Operación | Qué pide |
|---|---|
| `Ledger` | `record`: `POST /transactions` · `change`: `PATCH /transactions/{id}` · `editAll`: `PATCH /transactions` · `remove`: `DELETE /transactions/{id}` · `removeAll`: `POST /transactions/delete` · `restore`: `POST /transactions/{id}/restore` |
| `BusinessLedger` | `collect`, `confirm`, `pay`: `PUT` en `/invoices/{id}/payment` o `/bills/{id}/payment` · `undoCollect`, `undoConfirm`, `undoPay`, `stillOwed`, `stillOwedTo`: `DELETE` en la misma ruta · `removeBill`, `restoreBill`: `/bills/{id}` · `removeMovement`, `removeMovements`, `writeNote`, `becameTransfer`: las rutas de los movimientos |
| `Billing` | `accept`, `undoAccept`: `/quotes/{id}/accept` · `setStatus`: `PATCH /quotes/{id}` · `registerMonth`: `POST /invoice-templates/{id}/invoices` · `setMonthlyActive`: `PATCH /invoice-templates/{id}` · eliminar y devolver: `DELETE` y `…/restore` de cada una |
| `CommitmentPayments` | `pay`: `POST /cycles/pay` · `close`: `POST /cycles/settle` · `reopen`: `POST /cycles/reopen` |
| `AccountOwner` | `change`: `PATCH /accounts/{id}`, con sus movimientos |
| `RuleKeeper` | `save`: `PUT /rules`, con sus movimientos · `remove`: `POST /rules/remove` · deshacer: `POST /operations/undo` |
| `StatementImporter` | `compare`: `POST /imports/preview` · `import`: `POST /imports` · `undo`: `POST /transactions/delete` |

Lo demás que hay que saber:

**Cambió lo que devuelven tres**

| Interfaz | Antes | Ahora |
|---|---|---|
| `StatementReader.read` | La lista de renglones | `StatementReading`: los renglones y lo que no se pudo leer; acepta la contraseña del PDF |
| `IdentityVerifier.verifyBiometrics` | Sí o no | `BiometricResult`: por qué no se pudo (no era, se cerró, sin huella registrada, sin permiso, bloqueado) |
| `ReceiptReader.read` | Siempre un resultado | `null` si la persona cerró la cámara; si no se pudo leer, dice por qué |

**Tienen funciones nuevas**

| Interfaz | Qué se sumó |
|---|---|
| Todo lo que crea algo: mover plata, facturas, cuentas, metas, grupos, deudas… | `requestId`: la misma solicitud repetida no puede mover la plata ni crear algo dos veces |
| `AccountsRepository`, `InvestmentsRepository` | De quién es la plata al conectar, y `setOwnership` o `update` para cambiarlo después. `AccountsRepository.sayBalance`: «hoy tengo esto». Lo anotado antes ya venía incluido y no vuelve a contar |
| Deudas y grupos | `reopen` y `restore`, para poder deshacer |
| `PlansRepository`, `SharedGoalsRepository` | `undoContribution`: quita de la meta lo que se separó con ese mismo `requestId`. Repetirla no quita nada más |
| `InvoicesRepository`, `BillsRepository` | Número real, concepto y fecha de la factura; fecha de la compra y del pago |
| `InvoiceTemplate` | `lastIssued` y `lastInvoiceId`: de qué fecha es la última que se registró, y qué factura quedó. Sin la fecha, registrar tarde la de octubre ocuparía el lugar de la de noviembre. `activeSince`, opcional: desde cuándo está activa. Sin ese dato, la app cuenta desde la última que se registró |
| `GroupsRepository` | Sumar y sacar personas, reparto distinto por persona y varios pagos de una vez |
| `DebtsRepository` | Anotar varias de una vez: todas o ninguna. `markSettled` recibe el día, para que deshacer devuelva el de verdad |
| `Transaction` | `source: notice`, lo que trajo un aviso del banco. `original`, si fue en otra moneda. `invoiceId` y `billId`, qué pagó: si vienen, mandan sobre la nota |
| `AuthRepository`, `LocalNotifier` | Eliminar la cuenta; saber si el teléfono deja mostrar los avisos |

**Son nuevas:** `DevicesRepository` (ver y cerrar otras sesiones). `ConnectionMonitor`, `PhoneSettings`, `PhoneTheme` y `ShareService` hablan con el teléfono y ya funcionan.

**Cuatro cuidados con la plata**

- Toda solicitud tiene que terminar, con respuesta o con error, en menos de 45 segundos: el límite lo pone el cliente de red, que además la cancela. La app manda de a uno todo lo que mueve plata; si uno se queda esperando para siempre, los demás también.
- Si una solicitud falla, la app vuelve a leer para saber si de todos modos quedó. Por eso, al suscribirse, `watch()` tiene que traer lo que hay en el servidor y no una copia guardada en el teléfono.
- **Lo que anotas a mano en una cuenta de banco llega otra vez cuando el banco lo trae, y hoy Inti no los une:** quedarían los dos. La demostración no trae movimientos nuevos y por eso no se nota. Antes de conectar el servidor hay que decidir cómo se cruzan: misma cuenta, mismo valor y pocos días de diferencia, como ya hace `matchStatement` con los extractos. Lo mismo al conectar otra vez una cuenta que se había quitado.
- La fecha de un pago fijo ya pagado no debe cambiar: Inti sabe que un mes está pagado por el pago y su fecha.

El archivo para el contador cambió de formato: separa con punto y coma, que es lo que Excel espera en español, y trae más columnas.

## Siguientes pasos

1. **En enero, poner la UVT de 2027** en `uvtByYear` (`lib/features/taxes/domain/tax_calendar.dart`) cuando salga la resolución. La DIAN [propuso $55.673](https://www.dian.gov.co/Prensa/Paginas/NN-Proyecto-de-Resolucion-25-11-2026.aspx). Mientras tanto se usa la de 2026, y la app dice que la cuenta exenta llega a unos $18 millones al mes en vez de 19.
2. **Verla como alguien nuevo:** `flutter run --dart-define=INTI_DEMO=false` la abre sin cuentas ni movimientos.
3. **Abrirla en un iPhone.** El flujo de Codemagic ya existe ([cómo](../WIDGETS_Y_ATAJOS.md)). Es lo único grande sin ver.
4. **Dársela a cinco personas** con esta tarea: "¿cuánto puedes gastar hoy y por qué?". Es la pregunta que la dirección promete responder.
5. **Una sesión con alguien que use lector de pantalla.**
6. **Conectar el backend**, empezando por cuentas y movimientos.
7. **Firma de la versión de tienda** y las declaraciones de privacidad de Apple y Google.

Técnicos, sin afán:

- **Subir a Flutter 3.50.** Todo se probó con la 3.47.7 y la compilación de iPhone quedó fija en esa. La 3.50 ya marca como obsoletos los componentes que usa la app (hay que pasar a `material_ui` y `cupertino_ui`) y sube lo mínimo que pide para Android. Además, el complemento de los widgets (`home_widget`) todavía usa una forma de compilar que Flutter va a dejar de aceptar.
- Con esa subida, revisar si ya corrigieron una falla de Flutter al abrir una pantalla con el lector encendido en iOS ([flutter/flutter#195316](https://github.com/flutter/flutter/issues/195316)). En la 3.50.4 todavía no está.
- Llevar los textos a archivos de traducción, si algún día hay otro idioma.
- Los widgets de Android.

## Detalles menores que conozco

No le dañan la plata ni la tarea a nadie. Los dejo escritos para que no sorprendan.

- En un presupuesto nuevo, en el teléfono más pequeño, el segundo mensaje de error queda en parte detrás del botón.
- En la lista de facturas de un teléfono de 320 puntos, el nombre del cliente se corta si el monto tiene diez cifras o más.
- Un nombre de 80 letras sin espacios se encoge en los encabezados.
- Si dos meses de un mismo pago fijo se pueden cubrir con el mismo gasto y las fechas no lo aclaran, Inti prefiere seguir restando de más.
- El aviso breve muestra uno a la vez: el último reemplaza al anterior. En un formulario con el teclado del teléfono abierto, uno que llega tarde puede tapar un rato el campo siguiente.
- Con dos facturas iguales del mismo cliente y mala señal, mientras se guarda el pago de una, la otra alcanza a preguntar si ese depósito la pagó. Si dices que sí, no la da por pagada y te lo dice.
- Una tarjeta con el permiso vencido que pagas desde otro banco se sigue restando del disponible hasta que la reconectes.
- La explicación del disponible y Siri no dicen de cuándo es el saldo de un banco que dejó de actualizarse. El Inicio y Cuentas sí.
- Al quitar una cuenta baja la cuenta del 4x1000 de ese mes, aunque sus gastos se quedan.
- Una inversión que ya venció deja de salir en Avisos; se sigue viendo en Inversiones.
- En una pantalla de monto, si giras el iPhone con un aviso breve a la vista, el aviso tapa el 0 unos segundos.
