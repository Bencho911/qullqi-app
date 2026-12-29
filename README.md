# Inti

> **¿Vas a seguir este proyecto?** Empieza por [docs/CONTINUAR.md](docs/CONTINUAR.md).

App de plata para Colombia: une la personal y la del negocio, y responde cuánto puedes gastar de verdad (lo que tienes menos lo que vence en 30 días). Flutter para iOS y Android, probada con Flutter 3.47.7.

## Correrla

```powershell
flutter pub get
flutter run
```

Todo funciona con datos de demostración detrás de las mismas interfaces (`*Repository`) que usará el backend. En la demostración se entra con cualquier correo y contraseña; si creas una cuenta, el código del SMS es `123456`. El PIN lo creas tú, y no puede ser una fecha ni números seguidos o repetidos.

Para verla como alguien que acaba de llegar, sin cuentas ni movimientos:

```powershell
flutter run --dart-define=INTI_DEMO=false
```

Con el servidor (`inti-backend`), la demostración queda apagada y todo es de la persona que entra:

```powershell
flutter run --dart-define=INTI_API_URL=https://api.tudominio.co
```

Cómo funciona y cómo se conecta cada parte está en [la app y el servidor](docs/SERVIDOR.md).

## Dónde está cada cosa

| Carpeta | Qué hay |
|---|---|
| `lib/app` | Rutas, barra de pestañas, bloqueo y atajos |
| `lib/core/theme` | Colores, letra, espacio, movimiento e íconos |
| `lib/core/widgets` | Componentes del sistema de diseño |
| `lib/core/feel` | Vibración y movimiento reducido |
| `lib/core/api` | Hablar con el servidor y la copia de sus datos en el teléfono |
| `lib/features/<área>` | `domain` (reglas), `data` (repositorios) y `presentation` (pantallas) |
| `test/pantallas` | Todas las pantallas en doce teléfonos: controles, textos, lector de pantalla y contraste |

## Documentos

- [Sistema de diseño](docs/SISTEMA_DE_DISENO.md): reglas, componentes, estados y voz. Léelo antes de tocar una pantalla.
- [La app y el servidor](docs/SERVIDOR.md): cómo se prende, qué garantiza y cómo se conecta un repositorio.
- [Entrega del rediseño](docs/rediseno/ENTREGA.md): qué cambió, cómo se comprobó, qué se decidió y qué falta.
- [Diagnóstico](docs/rediseno/DIAGNOSTICO.md) y [direcciones](docs/rediseno/DIRECCION.md) del rediseño.
- [Hoja de ruta](docs/ROADMAP_FRONT.md) y [widgets, avisos y atajos](docs/WIDGETS_Y_ATAJOS.md).

## Herramientas

```powershell
flutter test
```

```powershell
$env:CAPTURAS='build/capturas'; flutter test tool/capturas_test.dart
```

```powershell
flutter test tool/iconos_test.dart
```

La primera corre las pruebas; la segunda guarda una captura de cada pantalla (tema, sistema, tamaño y texto se eligen con variables, ver el archivo); la tercera genera los íconos y el arranque de iOS y Android a partir del símbolo.
