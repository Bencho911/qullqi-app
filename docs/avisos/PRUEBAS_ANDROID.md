# Probar el lector de avisos en un Android

Las reglas puras (filtro, claves, identidad, envío, cola, huecos) se prueban en el computador:

```bash
cd android && ./gradlew :app:testDebugUnitTest
```

Lo demás solo lo dice un teléfono. **El 29 de diciembre de 2026 se corrieron, en un emulador con Android 17 y contra el servidor de verdad, las pruebas 1, 2, 5, 9 (con cinco), 12 y las de un SMS personal, el permiso quitado, la detención forzada y los avisos tapados después de una clave: todas bien, después de corregir lo que salió. Las demás, no.** Falta ver de cerca que, si quitan el permiso mientras se espera a que un aviso se destape, salga como tapado. `redact_otp_from_untrusted_listeners` no se deja cambiar con el usuario de adb en Android 17, pero ahí el tapado ya viene encendido. Gradle necesita `JAVA_HOME`. Hazla completa en el emulador y repite las que dicen «(real)» en un Samsung y en un Xiaomi de verdad: el emulador no cierra procesos como ellos, ni trae su detector de avisos «sensibles». Versiones que importan: 9, 12, 14, 15, 16 y 17.

## 1. Preparar

En Git Bash, desde la carpeta de la app:

```bash
export MSYS_NO_PATHCONV=1
SDK="$LOCALAPPDATA/Android/Sdk"
adb() { "$SDK/platform-tools/adb.exe" "$@"; }
L=co.inti.app/co.inti.app.capture.BankNotificationListener

# Mandar un aviso: por SMS (sms 'texto' [número]) o como si fuera la app del banco (app <etiqueta> 'texto')
sms() { adb emu sms send "${2:-85540}" "$1"; }
app() { adb shell "cmd notification post -S bigtext -t Nequi '$1' '$2'"; }

llego() { curl -s localhost:3777; }                          # lo que tiene el servidor
modo()  { curl -s -X POST "localhost:3777/modo/$1"; }        # cómo se porta el servidor
red()   { adb shell "svc wifi $1; svc data $1"; }            # red disable, red enable: los SMS siguen llegando

# Lo que hay en la cola. state: 0 tapado que se está esperando, 1 pendiente, 2 entregado
cola() {
  f="$(cygpath -m "$LOCALAPPDATA")/Temp/cola.db"
  adb exec-out run-as co.inti.app cat databases/capture.db > "$f"
  node -e "const { DatabaseSync } = require('node:sqlite'); console.table(new DatabaseSync(process.argv[1]).prepare('select state, source, app, attempts, sealed, length(body) bytes, sent_at from notice order by captured_at').all())" "$f"
}
# Lo que Inti escribió en los registros del teléfono que parezca de un aviso
registros() { adb logcat -d --pid="$(adb shell pidof co.inti.app)" | grep -i -e compraste -e recibiste -e 85540 -e secreto; }
# Ocupa todo el disco del teléfono; se devuelve borrando /data/local/tmp/lleno
llenar() { adb shell 'fallocate -l $(($(df -k /data | tail -1 | tr -s " " | cut -d" " -f4) * 1024)) /data/local/tmp/lleno'; }
```

En una terminal, el servidor de mentira; en otra, el lector sin las pantallas de Inti:

```bash
node tool/servidor_avisos.mjs
flutter run -t tool/lector_avisos.dart
```

Abre una vez la app de mensajes del teléfono y acepta lo que pida. La consola de `flutter run` escribe una línea `LECTOR …` cada vez que algo cambia. En un teléfono de verdad: `adb reverse tcp:3777 tcp:3777` y `--dart-define=SERVIDOR=http://localhost:3777`.

```bash
adb shell pm grant co.inti.app android.permission.POST_NOTIFICATIONS
adb shell cmd notification allow_listener $L
```

Debe decir `LECTOR yes · ok · de ana · … · catálogo 2 · rechazo null` en menos de un minuto, y el servidor debe mostrar un `latido` con `"status":"ok"`. Si dice otra cosa, no sigas.

`cmd notification post` publica como `com.android.shell`, que solo se lee en la versión de depuración.

## 2. Que no se pierda ni se repita

| # | Prueba | Comandos | Debe pasar |
|---|---|---|---|
| 1 | En vivo | `app t1 'Recibiste $50.000 de JUAN'` y `sms 'Bancolombia: Compraste $45.900,00 en EXITO con tu T.Deb *1234'` | Los dos en el servidor en un segundo, sin `recovered`. La consola dice `entregó 1` dos veces |
| 2 | Dos compras iguales | `sms 'NEQUI: Pagaste 2.950,00 en METRO' 890806` dos veces | Dos avisos, con distinto `id` |
| 3 | Mismo aviso otra vez | `app t1 'Recibiste $50.000 de JUAN'` | Uno más (otra hora): decide el servidor. `app t1 'Recibiste $70.000 de JUAN'` también entra, aunque reemplaza al anterior en la barra |
| 4 | Conversación larga (real) | Sin abrir los mensajes: `for i in $(seq 1 26); do sms "Bancolombia: Compraste \$$i.000,00 en TIENDA $i"; done` | 26 más, sin repetidos (`repetidos` no sube) |
| 5 | Muerte del proceso | `adb shell am crash co.inti.app; sms 'Bancolombia: Compraste $5.001,00 en MUERTE'` | Entra solo, una vez, con `recovered` si llegó antes de que volviera |
| 6 | Actualización | `adb install -r build/app/outputs/flutter-apk/app-debug.apk & sleep 2; sms 'Bancolombia: Compraste $5.002,00 en ACTUALIZA'` | Entra en unos 10 segundos. Sin hueco |
| 7 | Reinicio | `adb shell locksettings set-pin 1234; adb reboot; adb wait-for-device; sleep 40; sms 'Bancolombia: Compraste $5.003,00 en REINICIO'`, y desbloquear | Entra al desbloquear, sin abrir Inti. Sin hueco si pasaron menos de diez minutos |
| 8 | Pospuesto | `adb shell am force-stop co.inti.app; app t2 'Recibiste $8.000 de ANA'`; `adb shell cmd notification list` da su clave; `adb shell "cmd notification snooze --for 600000 '<clave>'"`; abrir la app | Entra con `recovered` aunque ya no esté en la barra |
| 9 | Sin red | `red disable`; 20 veces `app r$i "Recibiste \$$i.000 de RED"`; `cola`; `red enable` | 20 en la cola con `state` 1 y `sealed` 1. Al volver, 20 en el servidor, una vez cada uno |
| 10 | Recibo perdido | `modo pierde; app p1 'Recibiste $9.000 de PIERDE'; sleep 5; modo normal; app p2 'Recibiste $9.001 de OTRO'` | El servidor lo tiene una vez, `repetidos` sube y en `cola` queda `state` 2 |
| 11 | Uno dañado | `modo rompe; app d1 'Recibiste $1.000 de ROMPE'; app d2 'Recibiste $2.000 de BIEN'` | Llega el segundo. El primero sigue en la cola con `attempts` subiendo; con `modo normal` termina entrando |
| 12 | Servidor caído | `modo caido; app c1 'Recibiste $3.000 de CAIDO'`, y a los dos minutos `modo normal` | Entra solo, en un par de minutos |
| 13 | Credencial rechazada | `modo rechaza; app x1 'Recibiste $4.000 de RECHAZO'` | `rechazo device_unknown`, y la cola intacta. Con `modo normal` y el botón **Vincular**, entra |
| 14 | El servidor perdió datos | `modo reenvia; app z1 'Recibiste $6.000 de NUEVO'` | Vuelve todo lo de la última hora, una sola vez |
| 15 | En reposo | `adb shell "dumpsys battery unplug; dumpsys deviceidle force-idle"`; `sms …` | Entra de una vez. Después: `adb shell "dumpsys deviceidle unforce; dumpsys battery reset"` |
| 16 | Cuota al mínimo | `adb shell am set-standby-bucket co.inti.app restricted; sms …` | Igual |
| 17 | Disco lleno | `llenar; app l1 'Recibiste $7.000 de LLENO'`; borrarlo de la barra; `adb shell rm /data/local/tmp/lleno` | El lector sigue vivo. El aviso entra solo en unos minutos, y el siguiente latido trae `problems` |

## 3. Lo que Android tapa, desde la versión 15 (real)

```bash
adb shell cmd notification redact_otp_from_untrusted_listeners true
adb shell dumpsys notification --noredact      # lo que hay de verdad
```

| # | Prueba | Comandos | Debe pasar |
|---|---|---|---|
| 18 | Se destapa | Con la conversación del 85540 ya conocida (prueba 1): `sms 'Bancolombia: Transferiste $50.000,00 desde tu cuenta 1234'` | Entra con su texto en segundos. No queda ningún `hidden` |
| 19 | No se destapa | Sin abrir los mensajes: `sms 'Your verification code is 482913'` y luego `sms 'Bancolombia: Compraste $11.000,00 en TAPADO'` | A los tres minutos, avisos `hidden` con `sender` 85540 y su hora. Nada del texto |
| 20 | Se leyó antes | Repite la 19, abre la conversación antes de un minuto y manda `sms 'Bancolombia: Compraste $12.000,00 en DESPUES'` | Entra el de DESPUES, y el tapado también se cuenta |
| 21 | De quien no se sabe | `sms 'Your code is 555123' 3105550142` | Nada en la cola ni en el servidor. `tapados` sube en uno |

## 4. Nada personal

| # | Prueba | Comandos | Debe pasar |
|---|---|---|---|
| 22 | Una persona | `sms 'te consigné $50.000' 3105550142` | Nada en `cola` |
| 23 | Una clave | `sms 'Bancolombia: Tu clave dinamica es 445566. No la compartas.'` | Nada en `cola` |
| 24 | Clave con plata | `sms 'Compra por $45.900 tarjeta 1234 codigo de autorizacion 998877'` | Entra como `codigo de autorizacion ••••••`, con `masked` |
| 25 | El disco | `adb shell run-as co.inti.app grep -rl -e Compraste -e Recibiste -e 998877 databases shared_prefs files no_backup` | Nada: todo va cifrado |
| 26 | Los registros | `registros` | Nada |
| 27 | Otra persona | `red disable; app o1 'Recibiste $1.500 de ANA'`; botón **Cerrar la sesión**; `red enable`; `flutter run -t tool/lector_avisos.dart --dart-define=PERSONA=luis` | El de ANA no sale nunca, ni con `prueba-luis` ni con `prueba-ana`. Lo que seguía en la barra tampoco entra para luis. Lo nuevo sale con `prueba-luis` |
| 28 | La misma persona | Igual, pero volviendo a los tres minutos como `ana`, con el botón **Vincular** | Sale con `prueba-ana`, lo que llegó mientras tanto entra con `recovered`, y el latido trae un hueco `off` |

## 5. Que diga la verdad

| # | Prueba | Comandos | Debe pasar |
|---|---|---|---|
| 29 | Permiso quitado | `adb shell cmd notification disallow_listener $L`, y el botón **Probar** | `noAccess`, latido `no_access` y una notificación: «Inti dejó de leer los avisos de tus bancos». Al tocarla abre la página del permiso. Al darlo otra vez se quita sola, y el latido trae el hueco |
| 30 | La página exacta | Botón **Dar el permiso** | En Android 11 o posterior, la de «Avisos de tus bancos», no la lista |
| 31 | Detención forzada (real) | `adb shell am force-stop co.inti.app`; a los cinco minutos, abrir la app | Mientras tanto nada. Al abrir, un hueco `exit:10` con la hora en que se detuvo |
| 32 | Apagado de noche | `adb shell svc power shutdown`; quince minutos después, `"$SDK/emulator/emulator.exe" -avd Medium_Phone_API_37.0 -no-snapshot-load`, y desbloquear de una vez | Sin hueco |
| 33 | Prendido sin desbloquear | Igual, pero desbloqueando 15 minutos después de prender | Un hueco `boot` que empieza cuando se prendió, no cuando se apagó |
| 34 | Sin permiso de mostrar avisos | `adb shell pm revoke co.inti.app android.permission.POST_NOTIFICATIONS`, y **Probar** | `ok` si oyó otra notificación desde la última revisión; si no, `unproven`. Nunca `deaf` |
| 35 | La prueba no molesta | Botón **Probar** mirando la barra | Un ícono que dura menos de un segundo, sin sonido |
| 36 | Seis horas después (real) | Dejar el teléfono quieto toda la noche | Latidos con seis horas o poco más entre uno y otro. Sin huecos inventados |

## 6. Al terminar

```bash
adb shell cmd notification disallow_listener $L
adb shell locksettings clear --old 1234
adb uninstall co.inti.app
```

Lo que falle, con la versión de Android y la marca, va a la lista de pendientes. Lo que más importa saber y nadie ha confirmado:

- Si el detector de Google y el de Samsung se portan como el de Android abierto (pruebas 18 a 21).
- Si la hora de cada mensaje no cambia cuando llega otro (prueba 4) en Samsung Messages.
- Si quitar y dar el permiso por la página exacta sirve en HyperOS y One UI (pruebas 29 y 30).
