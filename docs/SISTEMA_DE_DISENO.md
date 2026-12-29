# Sistema de diseño de Inti

Dirección **Terrazas**. Inti significa "sol" en quechua y las terrazas son las de los Andes. La app dibuja la regla que la hace distinta, *lo que tienes menos lo que vence en 30 días*, como un paisaje: cada pago es un bloque, la tierra es lo que queda libre y el sol se apoya en esa línea. El tema claro es el día y el oscuro es la noche del mismo paisaje.

Todo se puede ver junto en la galería (`/dev/galeria`, solo en desarrollo). El código está en `lib/core/theme`, `lib/core/widgets` y `lib/core/feel`.

## Las siete reglas

1. **Una cifra por pantalla, sobre el cielo.** Lo que la persona vino a saber va arriba, grande, con una frase que dice qué significa. Lo demás son filas.
2. **Lo redondo se toca, lo recto se lee.** Botones, chips e íconos de fila son cápsulas o círculos. Barras, gráficas, etiquetas y avisos tienen esquinas rectas. Solo los objetos que se sostienen (una cuenta, una hoja) llevan esquina curva.
3. **El sol marca lo que estás leyendo.** El día en la gráfica, el cursor del monto. Uno por pantalla, siempre sobre el cielo; nunca es un botón ni una alerta. En filas y leyendas, "hoy" es una raya de tinta, y la pestaña activa, una pastilla.
4. **Lo elegido se rellena.** La opción activa va con el color de acción y el texto invertido, no con un tono apenas distinto.
5. **Filas con aire, no tarjetas.** Las secciones se separan con espacio y un título; dentro, una línea fina.
6. **Verde solo para la plata que entra.** Los gastos van en tinta. El rojo es para lo vencido o lo que se pierde. Todo estado lleva además texto o ícono.
7. **La acción principal siempre está a la vista**, abajo, al alcance del pulgar y encima del teclado. Una por pantalla.

## Tokens

| Qué | Dónde | Nota |
|---|---|---|
| Colores medidos (`cielo90`, `laguna26`) | `palette.dart` | Solo los usa `app_colors.dart` |
| Colores por función | `app_colors.dart`, con `context.colors` | `page`, `sky`, `ink`, `action`, `sun`, `ground`, `income`, `danger`… |
| Tonos de categoría | `c.hue(Hue.blue)` | Los de los billetes colombianos |
| Colores de cada banco | `institution_colors.dart` | Solo en su círculo |
| Letra | `app_typography.dart` | Archivo, con cifras tabulares |
| Espacio, formas, tamaños, movimiento | `app_tokens.dart` | `AppSpace`, `AppRadius`, `AppSize`, `AppMotion` |
| Íconos | `app_icons.dart` | Lucide, por lo que significan (`AppIcons.goal`) |

Los pares de color cumplen WCAG 2.2 AA en los dos temas: 4,5:1 en texto y 3:1 en controles. Lo comprueba `test/core/theme/contrast_test.dart`.

## Qué plantilla usar

| La pantalla es… | Se arma con |
|---|---|
| Una pestaña | `TabPage` (`lib/app/shell/tab_page.dart`) |
| Un detalle o resumen con una cifra | `AppPage.sky` con `Figure` en `header`. Si falta plata, `short: true` la pone en rojo y con ícono |
| Una lista, un ajuste, un centro | `AppPage` con `RowGroup` y `RowTile` |
| Un formulario | `AppPage(modal: true)` con `footer: ActionBar(...)`, dentro de `DiscardGuard` |
| Escribir un monto | `KeypadPage` con `AmountDisplay` y `AmountKeypad` |
| Elegir de una lista | `pickFromSheet` |
| Elegir una fecha | `pickDate`: calendario en Android, ruedas en iOS |
| Explicar un cálculo | `showAppSheet` con `FactList` |
| Escribir algo corto en una hoja | `showFormSheet` con su `SheetAction`: el botón queda fijo encima del teclado. Con `guarded` (por defecto) lleva `DiscardGuard` adentro: cerrarla arrastrando no pregunta |
| Una tarea por pasos | `StepSwitcher`: funde un paso con el otro y el lector dice el título del nuevo |
| Confirmar algo que no se deshace | `confirmDestructive`; si se puede deshacer, `showToast` con "Deshacer" |
| Celebrar algo grande (una meta completa) | `Celebration`: el sol sube una vez y se puede saltar |

Si la cifra depende de Todo, Personal o Negocio y no es una pestaña, la barra lleva `ScopeAction`: nadie debe leer una parte creyendo que es el total.

```dart
return DiscardGuard(
  dirty: _dirty,
  busy: busy, // mientras guarda no se puede salir a medias
  title: '¿Descartar esta meta?',
  confirmLabel: 'Descartar meta',
  child: AppPage(
    title: 'Meta nueva',
    modal: true,
    footer: ActionBar(
      primary: AppButton(
        label: 'Crear meta',
        loading: busy,
        loadingLabel: 'Creando…',
        onPressed: _save,
      ),
    ),
    children: [...],
  ),
);
```

## Estados

- **Carga, error y contenido** se resuelven en un solo lugar con `AsyncView` (con `section: true` si es solo una parte de la pantalla). Si la pantalla depende de varias fuentes, `combineAsync`: no se muestra una cifra calculada con lo que alcanzó a llegar. En un `switch` a mano se usa `value.settled`: sin eso, una falla se ve como carga mientras se reintenta sola.
- **La carga tiene la forma de lo que llega**: `SkySkeleton` arriba y `LoadingRows` debajo. Nada salta cuando aparecen los datos.
- **Carga lenta**: a los 8 segundos `SkeletonRows` y `LoadingRows` lo dicen y dejan reintentar; sin `onRetry` vuelven a pedir lo que no ha llegado. Fuera de las filas, `SlowLoad`; para un "Cargando…" dentro de una fila, `WhenSlow`.
- **No se pudo actualizar**: `FreshnessNotice` con las fuentes de la pantalla. Lo de ayer nunca se muestra como si fuera de hoy.
- **Vacío**: `StateView` con lo que se gana y un botón para empezar. No es lo mismo "aún no hay nada", "nada con este filtro" y "nada en Negocio": cada uno ofrece su salida.
- **Falla al guardar**: `BusyAction.runBusy`. Bloquea el doble toque, muestra el avance en el botón, dice qué no se hizo y suelta a la persona a los 45 segundos. Al terminar, la pantalla se cierra con `context.finish()` o se cambia con `finishTo`, nunca con `pop` a secas; la de algo que se eliminó, con `leaveGone()`, que no toca lo que ya se abrió encima. Con `RequestKey`, reintentar no guarda dos veces. Con una hoja abierta, `showToast` dice la falla en la misma hoja: detrás no se vería. En una pantalla de monto sale sobre el teclado, sin taparlo.
- **Decidir algo mientras se guarda otra cosa**: `runBusy(inTurn: true)` si la decisión vino de una hoja. Espera su turno en vez de perderse. Una fila que no conviene tocar mientras tanto lleva `onTap` en `null`. Si repetirlo haría daño, lo que se está guardando va con la cosa y no con la pantalla: quien sale y vuelve a entrar la encuentra quieta (`_savingProvider` en un grupo) o pide lo mismo sin repetirlo (`connectKeyProvider` al conectar un banco, `unansweredOrdersProvider` al mover plata).
- **Decir cómo quedó**: con `lastingContext(context)`, tomado antes de guardar. Así sale aunque la persona ya esté en otra pantalla. `runBusy`, `runOrExplain` y `changeAndTell` ya lo hacen.
- **Deshacer**: `showUndo`. Si no se pudo, se vuelve a ofrecer: "intenta de nuevo" sin un botón no sirve. Devuelve solo lo suyo, sobre lo que haya en ese momento, y no una copia de cómo estaba todo.
- **Sin internet**: franja al pie (`onlineProvider`), también en los formularios y en las pantallas de monto; lo guardado sigue a la vista. Si la frase no cabe en un renglón, se dice más corta.
- **Listo**: `showToast` si es una acción corta; `StateView(mood: success)` si la persona espera un resultado. El sol sube. Al empezar otra acción, el aviso de la anterior se retira (`runBusy` ya lo hace): su "Deshacer" parecería el de la nueva. Con una hoja al frente espera a que se cierre, y en una pantalla de monto sale encima del teclado o, si ahí no cabe, al cerrarla: `showToast` ya lo resuelve.
- **Comparar, promediar o proyectar**: solo con los días que Inti conoce (`knownDaysProvider`), y al comparar, de los dos periodos. Quien empezó el 24 no tiene un octubre completo, un extracto cubre su mes y nada más, una pausa de semanas no es un mes sin gastar y de un banco con el permiso vencido se sabe hasta que se actualizó. Si no alcanza, se dice por qué ("de octubre solo vemos una parte") y no se da la cifra. Lo mismo vale para lo que se comparte.
- **Un banco que dejó de actualizarse**: `BehindNotice` donde las cifras salen de los movimientos. Un $0 ahí no quiere decir que no se haya gastado. El Inicio y Cuentas lo dicen desde el primer día; las demás, desde la semana.
- **Hoy**: `nowProvider` es la hora en que se abrió la app o se volvió a ella. Sirve para mostrar y se compara por días (`dateOnly`, `dayAfter`), nunca por horas: lo que se anota después también es de hoy. Para guardar o programar algo se lee `clockProvider`.
- **Falta plata**: se dice para qué (`shortfallReason`). Una cuenta en rojo no es un pago pendiente, y con plata que falta nada está "en orden".
- **Botón que aún no se puede usar**: se deja activo y, al tocarlo, `revealErrors` lleva al primer dato que falta.

## Movimiento y respuesta al tacto

- Las pestañas y los filtros cambian al instante. Las pantallas usan la transición y el gesto de volver de cada sistema (`stackedPage`, `TaskPage`).
- Solo se anima lo que explica un cambio: la entrada del paisaje, una cifra que cambia, el sol que vuelve. Las barras no crecen desde cero.
- `AppMotion.of(context, …)` da cero si se pidió reducir el movimiento.
- Una vibración por acción (`Haptics.select`, `commit`, `reject`). Los avisos breves ya vibran solos.
- Cuando algo se abre o se cierra encima de la pantalla, los toques esperan 400 ms (`withoutDoubleTap`): el segundo de un doble toque no puede elegir por la persona, cerrar la hoja ni tocar lo que quedó atrás. `showAppSheet`, `pickDate` y `context.leave` ya lo hacen.

## iOS y Android

La marca es una; cambian las costumbres. En iOS: barra flotante translúcida, hojas apiladas, título centrado y chevrón. En Android: barra de borde a borde, pantallas que suben y flecha. `context.isApple` decide, y casi todo ya lo resuelven los componentes.

## Accesibilidad

- Área táctil de 48 × 48 como mínimo (`TapTarget` si el control se ve más pequeño).
- El texto crece hasta 200 % sin cortarse: con `isLargeText` las filas bajan el monto a su propia línea. Un monto nunca se parte.
- Un título nunca parte una palabra ni un monto (`TitleText`) y "•• 4521" va siempre en el mismo renglón.
- En un teléfono acostado (`isShortLandscape`) lo que iba arriba y abajo va lado a lado.
- Cada control dice su nombre, su papel y su acción en un solo nodo. Los montos se leen con `Cop.spoken`; dentro de una frase, `Cop.spokenIn` también dice "terminada en 4521"; una fila completa se arma con `Cop.spokenRow`.
- Lo que cambia sin que nadie lo toque se dice solo: la cifra al cambiar de mes o de vista, el paso nuevo, un error. Se hace con regiones vivas, no con anuncios, que Android puede ignorar. El texto va en el mismo nodo marcado: un aviso usa `InlineNotice(live: true)`, y una fila o un botón, `MergeSemantics`.
- Todo se usa con teclado físico, y se ve dónde está el foco: las filas propias van sobre `RowInk`, los controles sobre `Pressable` o `TapTarget`. Para guardar el teclado del teléfono, `hideKeyboard()`: con `unfocus()` a secas el tabulador deja de moverse.
- El teclado del teléfono solo acomoda la pantalla que está al frente (`FrontKeyboard`, ya puesto en las rutas): con una hoja encima, la de atrás no se vuelve a armar. Lo que pide el foco solo (`autofocus`) y puede quedar debajo de una hoja mira antes si su pantalla está al frente (`ModalRoute.isCurrentOf`), o se lo quitaría al campo de la hoja.
- Un aviso breve con botón espera 30 segundos con lector o teclado físico, y "Deshacer" responde a Ctrl + Z (Cmd + Z en Apple).
- Una lista armada por partes va en `OrderedSliverGroup`: con el grupo de Flutter, el lector y el tabulador se saltan filas.
- `test/pantallas/` abre todas las pantallas en doce teléfonos (320 px, letra al 200 %, negrita, acostado, dividido, tableta, con el teclado abierto…), baja hasta el final y revisa controles, textos, lo que oye el lector, el contraste y que nada tape un texto. Una pantalla, hoja o paso nuevo va en `test/helpers/screens/`.

## Voz

De tú, corto y con la palabra de la calle. Las fechas salen de `Dates` (`day` agrega el año cuando no es este) y dos frases se unen con `sentences`. Cada texto cumple:

1. Promete solo lo que la app hace.
2. Una cosa, una palabra (tabla de abajo).
3. El verbo del botón llega hasta el final: "Pagar tarjeta", "Pagar $1.320.000", "Tarjeta pagada". El de un aviso promete lo que se encuentra al llegar: "Ver factura".
4. Toda cifra de gasto lleva su plazo: "hasta el 31 de octubre".
5. El error dice qué falló, en qué quedó y qué hacer.
6. Cada dato se dice una sola vez por pantalla.

| Se dice | Significa | No se dice |
|---|---|---|
| plata | El dinero | dinero |
| disponible para gastar | Lo que tienes menos lo que vence en 30 días | mi disponible |
| cuenta | Dónde hay plata: banco, billetera o efectivo | "cuenta" para una deuda o un registro |
| permiso | Lo que el banco deja compartir; vence y se reconecta | conexión, autorización |
| banco | Banco, billetera o fondo | entidad |
| mover plata, traslado | Pasar entre tus cuentas; lo que queda anotado | transferir |
| pagar | Tarjetas y proveedores | mover plata a la tarjeta |
| cobro que se repite | El que Inti detecta cada mes | pago recurrente |
| pago fijo | El que ya sabes que viene | |
| pago total, pago mínimo | Lo que pide la tarjeta este mes | pago del corte |
| factura | Lo que un cliente te debe | cobro |
| factura mensual | La que registras cada mes al mismo cliente | factura recurrente, plantilla |
| registrar | Anotar en Inti; no emite ni envía | emitir |
| pago pendiente | Lo que el negocio le debe a un proveedor | cuenta por pagar |
| confirmar un pago | Decir que un depósito pagó una factura | conciliar |
| presupuesto, tope | El plan de una categoría y su máximo | límite |
| separar | Anotar plata para una meta, sin moverla | aportar |
| quedar a mano | Nadie le debe a nadie | saldar |
| aviso | Lo que Inti te dice | notificación (solo la del teléfono) |
| resumen | Qué entró, qué salió y en qué | reporte, cierre |
| patrimonio | Lo que tienes menos lo que debes | patrimonio neto |
| ganancia | Lo que queda del negocio o lo que creció una inversión | utilidad, rentabilidad |
| al año | Cuánto rinde o cobra en un año | e. a. |
| Excel | Un archivo que se abre en Excel | CSV |
| entrar, cerrar sesión | Abrir y cerrar Inti | ingresar |
| eliminar, quitar, descartar | Borra lo que solo vive en Inti; sale de Inti y sigue afuera; salir sin guardar | cancelar |

## Agregar o cambiar algo

1. Busca primero en la galería. Si falta una variante, se agrega al componente, no a la pantalla.
2. Ningún color suelto fuera de `lib/core/theme`, y ningún tamaño de letra, radio o duración suelta fuera de ahí y de los componentes (`lib/core/widgets`). Lo revisa `test/core/theme/estilos_sueltos_test.dart`.
3. La pantalla nueva se agrega a `test/helpers/screens/`: entra sola a las capturas y a la revisión de accesibilidad. Si muestra cifras, también como la ve alguien que apenas empieza (`primeros_dias.dart`). Para usar la app así: `flutter run --dart-define=INTI_DEMO=false`.
4. Lo que cambia más de una cosa (un movimiento y su saldo, un pago y su factura) nunca va directo al repositorio: se le pide a una operación, que lo hace completo o no lo hace. Los movimientos, a `Ledger`; cobrar, pagar y confirmar, a `BusinessLedger`; cotizaciones y facturas que salen de ellas, a `Billing`; los pagos fijos, a `CommitmentPayments`; de quién es una cuenta, a `AccountOwner`; una regla, a `RuleKeeper`; un extracto, a `StatementImporter`. Cada una es una interfaz, y lo que decide la persona es un solo llamado: con el servidor será un solo pedido (lo revisa `test/app/one_request_test.dart`). Las de la demostración se llaman `Local…` y comparten una fila: dos decisiones seguidas no se cruzan, y los saldos cuadran.
5. Mírala antes de darla por lista:

```powershell
$env:CAPTURAS='build/capturas'; $env:CAPTURAS_SOLO='^42'; flutter test tool/capturas_test.dart
```
