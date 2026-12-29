# Widgets, notificaciones y atajos

Qué hay, cómo se instala y qué límites tiene. Lo nativo de iOS **no se pudo
compilar ni ver en Windows**: está escrito con cuidado, pero la primera corrida
en Codemagic puede pedir 1–3 ajustes mirando el log.

## Qué incluye

| Pieza | Dónde | Estado de la verificación |
| --- | --- | --- |
| Foto de datos para widgets y la respuesta de Siri (`WidgetSnapshot`) | `lib/features/widgets/` | Pruebas Dart ✔ |
| Recordatorios locales con diseño y acciones | `lib/features/reminders/` | Pruebas Dart ✔ |
| Atajos del ícono (mantener pulsado) | `lib/app/quick_actions_service.dart` | Pruebas Dart ✔ |
| Enlaces `inti:///atajo/<id>` | `lib/app/shortcuts.dart` | Pruebas Dart ✔ |
| Widgets SwiftUI (3) | `ios/IntiWidget/` | **Sin compilar**; una prueba Dart revisa que lea los campos que la app escribe |
| Atajos de Siri / app Atajos (App Intents) | `ios/Runner/IntiShortcuts.swift` | **Sin compilar**; una prueba Dart revisa que sus atajos existan |
| Script que añade la extensión al proyecto | `ios/scripts/add_widget_extension.rb` | **Sin ejecutar** |

## Widgets

- **Disponible para gastar**: pequeño y mediano (inicio) + rectangular,
  circular y en línea (pantalla de bloqueo).
- **Próximos pagos**: mediano (3) y grande (5).
- **Atajos**: mediano, con Gasto / Mover / Escanear / Avisos.

Qué dicen, y por qué:

- **Los días los cuenta el widget.** La app le manda la fecha de cada pago
  (`"due": "2026-10-27"`), no cuántos días faltan. El widget prepara de una vez
  los próximos 7 días, uno por medianoche: "Vence en 3 días" pasa a "Vence en 2
  días" aunque nadie abra Inti.
- **Una cifra de otro día lleva su fecha.** Si nadie ha abierto Inti hoy, dice
  "Todo, al 24 de octubre". Siri también lo dice. En los de la pantalla de
  bloqueo, solo el rectangular: en el circular y en el de una línea no cabe.
- **Si no alcanza, dice "Te faltan"** y cuánto, sin signo menos.
- **"$401 mil por día hasta el 31"** es la misma cifra del Inicio: reparte lo
  disponible entre los días que quedan del mes. Si no queda nada que repartir,
  no sale.
- **Lo que no se puede asegurar no se da por vencido**: pasada su fecha, el IVA
  dice "Era hacia el 12 de noviembre", y una tarjeta con el mínimo cubierto,
  "Era hasta el 12 de noviembre".
- **El número de avisos es el de la campana.**

Si cambia lo que la app escribe, sube `WidgetSnapshot.version` y
`QSnapshot.format`. Mientras no coincidan (la app se actualizó y nadie la ha
abierto), el widget dice "Abre Inti" en vez de leer mal.

Privacidad: si ocultas los montos en la app (en iPhone: Perfil → "Mostrar montos
en los widgets"; en Android el ajuste no sale porque todavía no hay widgets), los
widgets muestran "Abre Inti". Los montos usan
`.privacySensitive()`, así que iOS los oculta también en la pantalla de bloqueo
cuando corresponde.

## Avisos en el teléfono

Son recordatorios que el mismo teléfono guarda y muestra: no hay servidor. Se
encienden en Perfil → Avisos, o desde la campana ("Recibirlos en el teléfono").

- **Hacen falta dos permisos**: que la persona los encienda en Inti
  (`pushPrefsProvider`) y que el teléfono los deje (`allowed()` de
  `LocalNotifier`). En Android también cuenta el canal "Avisos de Inti", que se
  puede callar aparte.
- **Para mostrar si llegan se usa `noticesReachPhoneProvider`**, nunca solo lo
  que la persona eligió: el interruptor no puede aparecer encendido si no van a
  llegar.
- **El permiso se cambia afuera**, así que se mira al abrir Inti y cada vez que
  se vuelve. Si el teléfono no los deja, los ajustes de avisos lo dicen y abren
  los del teléfono; al volver con el permiso dado quedan encendidos y se
  programan de nuevo.

## Atajos de Siri

Frases (di "Oye Siri, …"): "Cuánto puedo gastar en Inti", "Registrar un gasto
en Inti", "Mover plata en Inti", "Escanear una factura en Inti", "Mis
próximos pagos en Inti". También aparecen en la app Atajos y en Spotlight.

"¿Cuánto puedo gastar?" responde en voz alta sin abrir la app: dice la frase que
la app dejó lista en la última foto (`spoken`), con cuánto hay, para cuánto
alcanza al día y hasta cuándo; o cuánto falta. Si en Inti se está viendo solo lo
personal o solo el negocio, lo aclara. Los demás abren la app en la pantalla
pedida.

## Instalar (con widgets)

1. Sube el repo a GitHub (ya está conectado a Codemagic).
2. En Codemagic elige el flujo **"iPhone con widgets y atajos (experimental)"**.
3. Descarga `Inti-widgets.ipa` e instálalo con Sideloadly.
4. Mantén pulsada la pantalla de inicio → `+` → Inti para añadir widgets.

Si ese flujo falla o Sideloadly rechaza el paquete, usa **"iPhone (sin
firmar)"**: es la app completa, sin widgets ni atajos de Siri (los atajos del
ícono y las notificaciones locales sí funcionan). Los dos traen la acción
«Guardar aviso del banco» para la app Atajos: ver [avisos/IPHONE.md](avisos/IPHONE.md).

## Límites que debes conocer

- **Apple ID gratuito + Sideloadly**: los App Groups y las extensiones pueden
  fallar al firmar o consumir más de tu cupo de App IDs (límite semanal). Es la
  causa más probable de problemas, no el código.
- **Notificaciones push remotas** (desde un servidor) requieren cuenta de
  Apple Developer de pago. Las **locales programadas** (vencimientos, avisos
  diarios) no la necesitan y ya funcionan.
- Los widgets no se actualizan en tiempo real: la app los refresca cuando
  cambian los datos. Entre tanto, solo cambian los días que faltan.
- Los atajos de Siri necesitan iOS 16 o superior.
- Las notificaciones con imágenes o botones personalizados remotos necesitan
  una *Notification Service Extension* y APNs: pendiente hasta tener backend.

## Si algo falla

- *"No such module 'WidgetKit'"*, o error de firma en la extensión → pega el
  log de Codemagic y lo ajusto.
- El widget dice "Abre Inti" y no has ocultado los montos → abre la app una vez
  (deja la primera foto).
- Siri dice "Abre Inti y te digo cuánto puedes gastar" → igual: abre la app y
  vuelve a intentarlo.
