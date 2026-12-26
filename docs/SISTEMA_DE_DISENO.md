# Sistema de diseño de Inti

Dirección **Terrazas**. Inti significa "sol" en quechua y las terrazas son las de los Andes. La app dibuja la regla que la hace distinta, *lo que tienes menos lo que vence en 30 días*, como un paisaje: cada pago es un bloque, la tierra es lo que queda libre y el sol se apoya en esa línea. El tema claro es el día y el oscuro es la noche del mismo paisaje.

Todo se puede ver junto en la galería (`/galeria`, solo en desarrollo). El código está en `lib/core/theme`, `lib/core/widgets` y `lib/core/feel`.

## Las siete reglas

1. **Una cifra por pantalla, sobre el cielo.** Lo que la persona vino a saber va arriba, grande, con una frase que dice qué significa. Lo demás son filas.
2. **Lo redondo se toca, lo recto se lee.** Botones, chips e íconos de fila son cápsulas o círculos. Barras, gráficas, etiquetas y avisos tienen esquinas rectas. Solo los objetos que se sostienen (una cuenta, una hoja) llevan esquina curva.
3. **El sol marca dónde estás.** Hoy, el cursor, la pestaña activa. Uno por pantalla. Nunca es un botón ni una alerta.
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
| Un detalle o resumen con una cifra | `AppPage.sky` con `Figure` en `header` |
| Una lista, un ajuste, un centro | `AppPage` con `RowGroup` y `RowTile` |
| Un formulario | `AppPage(modal: true)` con `footer: ActionBar(...)`, dentro de `DiscardGuard` |
| Escribir un monto | `KeypadPage` con `AmountDisplay` y `AmountKeypad` |
| Elegir de una lista | `pickFromSheet` |
| Elegir una fecha | `pickDate`: calendario en Android, ruedas en iOS |
| Explicar un cálculo | `showAppSheet` con `FactList` |
| Confirmar algo que no se deshace | `confirmDestructive`; si se puede deshacer, `showToast` con "Deshacer" |
| Celebrar algo grande (una meta completa) | `Celebration`: el sol sube una vez y se puede saltar |

Si la cifra depende de Todo, Personal o Negocio y no es una pestaña, la barra lleva `ScopeAction`: nadie debe leer una parte creyendo que es el total.

```dart
return DiscardGuard(
  dirty: _dirty && !busy,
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

- **Carga, error y contenido** se resuelven en un solo lugar con `AsyncView`. Si la pantalla depende de varias fuentes, `combineAsync`: no se muestra una cifra calculada con lo que alcanzó a llegar.
- **Vacío**: `StateView` con lo que se gana y un botón para empezar. No es lo mismo "aún no hay nada", "nada con este filtro" y "nada en Negocio": cada uno ofrece su salida.
- **Falla al guardar**: `BusyAction.runBusy`. Bloquea el doble toque, muestra el avance en el botón y dice qué no se hizo.
- **Sin internet**: franja sobre la barra (`onlineProvider`); lo guardado sigue a la vista.
- **Listo**: `showToast` si es una acción corta; `StateView(mood: success)` si la persona espera un resultado. El sol sube.
- **Botón que aún no se puede usar**: se deja activo y, al tocarlo, `revealErrors` lleva al primer dato que falta.

## Movimiento y respuesta al tacto

- Las pestañas y los filtros cambian al instante. Las pantallas usan la transición y el gesto de volver de cada sistema (`stackedPage`, `TaskPage`).
- Solo se anima lo que explica un cambio: la entrada del paisaje, una cifra que cambia, el sol que vuelve. Las barras no crecen desde cero.
- `AppMotion.of(context, …)` da cero si se pidió reducir el movimiento.
- Una vibración por acción (`Haptics.select`, `commit`, `reject`). Los avisos breves ya vibran solos.

## iOS y Android

La marca es una; cambian las costumbres. En iOS: barra flotante translúcida, hojas apiladas, título centrado y chevrón. En Android: barra de borde a borde, pantallas que suben y flecha. `context.isApple` decide, y casi todo ya lo resuelven los componentes.

## Accesibilidad

- Área táctil de 48 × 48 como mínimo (`TapTarget` si el control se ve más pequeño).
- El texto crece hasta 200 % sin cortarse: con `isLargeText` las filas bajan el monto a su propia línea. Un monto nunca se parte.
- Un título nunca parte una palabra (`TitleText`) y "•• 4521" va siempre en el mismo renglón.
- En un teléfono acostado (`isShortLandscape`) lo que iba arriba y abajo va lado a lado.
- Cada control dice su nombre, su papel y su acción en un solo nodo. Los montos se leen con `Cop.spoken`; dentro de una frase, `Cop.spokenIn` también dice "terminada en 4521". Los componentes ya lo hacen.
- `test/pantallas/` abre todas las pantallas en siete teléfonos y revisa controles, textos y contraste.

## Voz

De tú, corto y con la palabra de la calle. Cada texto cumple:

1. Promete solo lo que la app hace.
2. Una cosa, una palabra (tabla de abajo).
3. El verbo del botón llega hasta el final: "Pagar tarjeta", "Pagar $1.320.000", "Tarjeta pagada".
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
2. Ningún color, tamaño de letra, radio o duración suelta fuera de `lib/core/theme`. Lo revisa `test/core/theme/estilos_sueltos_test.dart`.
3. La pantalla nueva se agrega a `test/helpers/screens.dart`: entra sola a las capturas y a la revisión de accesibilidad.
4. Mírala antes de darla por lista:

```powershell
$env:CAPTURAS='build/capturas'; $env:CAPTURAS_SOLO='^42'; flutter test tool/capturas_test.dart
```
