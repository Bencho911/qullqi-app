# Los avisos del banco en iPhone

Una app no puede leer los avisos de otras. Lo que sí puede, desde **iOS 27**, es la app **Atajos**: cuando llega una notificación de la app del banco, corre un atajo y le pasa el texto a Inti. En **iOS 17 a 26** solo sirve con los mensajes de texto.

Inti no puede crear ni encender esa automatización, ni saber si alguien la apagó. Por eso cada día se manda una notificación a sí misma y mira si el atajo la oyó.

**Todo esto está escrito sin compilar** (no hay Mac) y sin probar en un iPhone. Antes de prometer algo hacen falta las pruebas de la [sección 6](#6-lo-que-solo-dice-un-iphone).

Los nombres en **negrita** son los que muestra iOS en español de Latinoamérica, sacados de los textos del propio sistema (27.0.1, 26.7.1, 18.7.10 y 17). Dónde queda cada botón sale de guías de otras apps: confírmalo en el teléfono.

## 1. Qué se puede prometer

| iPhone con | En Colombia | App del banco | SMS del banco |
|---|---|---|---|
| iOS 27 | 64 % | Solos | Solos |
| iOS 17 a 26 | 34 % | No se puede | Solos |
| iOS 16 | 1 % | No se puede | Pide confirmar cada uno: no sirve |
| iOS 15 | 1 % | No se puede | No se puede |

En todos se puede pegar un mensaje, y con la extensión, compartirlo.

**Se puede decir**

- iOS 27: «Lo que te avise tu banco en este iPhone, Inti lo anota solo. Lo activas una vez, en unos dos minutos.»
- iOS 17 a 26: «Tu iPhone no deja leer los avisos de otras apps. Sí podemos anotar solos los mensajes de texto de tu banco.»

**No se puede decir**

- «Automático», sin decir que se activa en Atajos.
- «No se pierde ninguno»: lo que llega con la automatización apagada no queda en ninguna parte.
- «Al instante»: casi siempre lo es, pero se han visto demoras de tres minutos.
- «Funciona», si no se ha oído el latido. Antes de eso es «sin probar».

## 2. Armar el atajo que se comparte (lo hace el dueño, una vez)

**Necesitas** un iPhone con iOS 27 e Inti instalada desde TestFlight. No sirve la que se instala con Sideloadly: el atajo queda atado a la firma de la app con que se armó, y no andaría con la de la tienda. Abre Inti una vez antes de empezar.

### «Inti: avisos de tus bancos»

1. En **Atajos**, crea un atajo nuevo y ponle ese nombre.
2. En las acciones, entra a **Automatización** y agrega **Notificación**. Queda «**Al recibir una notificación de** …».
3. Toca las apps y elige las de los bancos **e Inti**. Inti va siempre: es la que prueba que funciona. No pases de 30: con más de mil, el editor se congela.
4. No agregues ningún filtro (**Agregar filtro**): el título y el texto cambian de un banco a otro.
5. Agrega la acción **Guardar aviso del banco**, de Inti. Ábrela con la flecha y conecta cada dato con lo que trae la notificación (**Entrada de atajo**; puede salir como **Notificación**):

   | En la acción de Inti | De la notificación |
   |---|---|
   | Texto | **Cuerpo** |
   | Título | **Título** |
   | Subtítulo | **Subtítulo** |
   | App | **App** |
   | Identificador de la app | **Identificador de paquete** |
   | Fecha | **Fecha** |
   | Remitente | vacío |

   Los dos de la app hacen falta: hay teléfonos en los que el nombre llega vacío.
6. En el disparador, toca la flecha y enciende **Automatización**. Deja apagados **Confirmar antes de ejecutar** y **Notificar**.
7. Toca ⓘ › **Privacidad** y enciende **Permitir ejecución en dispositivo bloqueado**.
8. Haz las pruebas T1, T2, T4 y T5.
9. **Compartir** › **Copiar enlace de iCloud**. Cualquiera con el enlace ve lo que hay adentro: nunca pongas ahí una clave.
10. Pon el enlace en el catálogo del servidor (`iphoneShortcut` en `GET /v1/capture/catalog`). No va escrito en la app, para poder corregir el atajo sin publicar otra versión. Mientras no esté, Inti abre la app Atajos.

Un enlace, un disparador: con varios del mismo tipo, iOS 27.0 y 27.1 solo muestran el primero.

### Los mensajes de texto, en iOS 27

Un atajo **por banco**, con el disparador **Mensaje** y **El mensaje contiene** `Bancolombia`. Nunca uses algo como `$`: le entregaría a Inti tus conversaciones. En la acción, Texto va con **Contenido** y Remitente con **Remitente**.

El remitente importa. Con él, Inti bota en el teléfono lo que escribió una persona, y el servidor sabe qué banco es; sin él, tendría que preguntar por cada mensaje. Si en la prueba T10 llega vacío, escribe en ese campo el nombre del banco: `Bancolombia`.

### Lo que no se puede cambiar nunca

El nombre de la acción por dentro (`SaveBankAlertIntent`) y el de sus siete datos quedan grabados en cada atajo instalado. Cambiarlos los daña sin que nadie se entere. Lo cuida `test/features/native/bank_alerts_test.dart`. Agregar otro dato opcional sí se puede.

## 3. Lo que ve la persona

### iOS 27

1. En Inti, «Activar en este iPhone». Se abre Atajos con «Inti: avisos de tus bancos».
2. **Agregar atajo**.
3. Abre el atajo y toca **Editar**. Si sale **Describe qué cambiar**, toca **Editar** arriba a la derecha.
4. Donde dice **Automatización desactivada**, toca la flecha y enciende **Automatización**. No toques lo demás.
5. Toca los nombres de las apps y deja las de sus bancos. **No quites Inti.**
6. Vuelve a Inti y toca «Probar». El iPhone pregunta **¿Permitir que “Inti: avisos de tus bancos” comparta … con “Inti”?** Toca **Permitir siempre**.
7. Inti dice que funciona.

**El paso 6 es el que más importa.** Si esa pregunta sale por primera vez con el teléfono bloqueado, nadie la contesta y ese aviso se pierde. Para probar, Inti necesita permiso de mostrar notificaciones: pídelo antes.

### iOS 17 a 26

Aquí la automatización no viaja en el enlace: se arma a mano, una por banco.

1. **Atajos** › **Automatización** › **+** (o **Nueva automatización**) › **Mensaje**.
2. En **El mensaje contiene**, escribe `Bancolombia` y toca **Listo**. Deja **Remitente** vacío: no deja elegir números cortos.
3. Elige **Ejecutar de inmediato**, apaga **Notificar al ejecutar** y toca **Siguiente**.
4. **Crear nuevo atajo** en iOS 26; **Nueva automatización en blanco** en iOS 17 y 18.
5. Busca «Inti» y elige **Guardar aviso del banco**. En Texto, pon **Entrada de atajo** › **Contenido**. En Remitente, escribe `Bancolombia`.
6. **Listo**. Con el primer mensaje, desbloquea el teléfono y toca **Permitir siempre**.

En estas versiones no hay latido: solo se sabe que funciona cuando entra un mensaje.

### Con el iPhone en español de España

| Latinoamérica | España |
|---|---|
| Agregar atajo | Añadir atajo |
| Ejecutar de inmediato | Ejecutar inmediatamente |
| Notificar | Notificaciones |
| Permitir ejecución en dispositivo bloqueado | Permitir ejecución con el dispositivo bloqueado |
| Previsualizar | Previsualización |

Inti no puede saber cuál usa cada quien: muestra imágenes, no solo texto.

### El que faltó

- **Pegar.** En Mensajes, mantén presionado el mensaje › **Copiar** › Inti › **Pegar**.
- **Compartir.** Desde una app que deje compartir texto: **Compartir** › **Inti**. Dice «Guardado» y sale hacia el servidor al abrir Inti. Solo con el instalador que trae extensiones.

## 4. Qué lo daña, y cómo se nota

| Qué pasó | Qué pasa con los avisos | Qué se ve |
|---|---|---|
| Alguien apagó la automatización o borró el atajo | Se pierden | El latido del día no se borra y dice «Si lo sigues viendo, Inti dejó de leerlos». En Inti, el estado es «sordo»; el servidor escribe un correo a las 48 horas |
| **Previsualizar** en **Nunca** para la app del banco | Llegan sin texto | Inti pregunta qué fue, con la hora, y cuenta cuántos seguidos llegan así |
| La app del banco con **Solicitar Face ID** | iOS no muestra su contenido y el atajo no lo recibe | Nada. Hay que preguntarlo al activar, y ofrecer los SMS de ese banco |
| El teléfono se reinició y nadie lo ha desbloqueado | Se pierden | Nada: no hay cómo evitarlo |
| No hay internet | Ninguno se pierde | Se guardan y salen con el siguiente aviso, en segundo plano o al abrir Inti |
| Teléfono nuevo, con la copia del anterior | Ninguno se pierde | La credencial no viaja con la copia: Inti sigue guardando y pide otra al abrirla. La automatización hay que revisarla |
| Cerró la sesión | No se guarda nada, aunque el atajo siga corriendo | Lo que faltaba por entregar se queda a su nombre, y se borra si entra otra persona |

El latido sale entre las 10 a. m. y la 1 p. m., a la misma hora siempre en cada teléfono, sin sonido y sin prender la pantalla. Empieza cuando «Probar» sale bien la primera vez.

## 5. Cómo está hecho

```
Atajos → SaveBankAlertIntent, en segundo plano y sin abrir Flutter
  1. ¿Está encendida? Si no, no se guarda nada.
  2. El filtro bota lo que no es de un banco y tapa las claves.
  3. Se escribe en el disco. Si falla, el atajo falla a la vista.
  4. Se manda, máximo 8 segundos. Lo que no salga, queda en la cola.
  5. Sale de la cola solo lo que el servidor nombra. Se guarda 7 días más, por si lo vuelve a pedir.
```

| Archivo | Qué hace |
|---|---|
| `ios/Shared/AlertStore.swift` | La cola: un archivo por aviso, cifrado hasta el primer desbloqueo y fuera de la copia de iCloud |
| `ios/Shared/AlertGate.swift` | El filtro. Las mismas expresiones de Android (`Catalog.kt`); los casos, en `ios/RunnerTests/avisos_ejemplos.json` |
| `ios/Runner/BankNotices/` | El atajo, el envío, el latido, la credencial en el llavero, la tarea en segundo plano y el puente con Flutter |
| `ios/IntiShare/` | «Compartir › Inti» |
| `ios/scripts/add_bank_notices.rb` | Mete todo en el proyecto de Xcode, al compilar en Codemagic |

El puente es `co.inti.app/avisos`, con los mismos métodos de Android (`bank_notice_reader.dart`) y uno más, `pegar`, que recibe el texto y responde `false` si no había nada que guardar. El botón **Pegar** de iOS, que no pregunta, es la vista `co.inti.app/pegar` (`IosPasteButton`).

En Codemagic, corre primero **Pruebas de iPhone** y después una de las que dejan instalador.

## 6. Lo que solo dice un iPhone

**T1, T2, T4 y T5 van antes de prometer nada, y antes de hacer las pantallas:** pueden cambiarlas.

| # | Prueba, con iOS 27 | Debe pasar | Si falla |
|---|---|---|---|
| **T1** | Un aviso real de un banco, con Inti cerrada | Se anota | No se lanza en iPhone |
| **T2** | Instalar desde el enlace, **Permitir siempre**, y cinco avisos seguidos | No vuelve a preguntar. En iOS 18 hay quien reporta que con atajos ya armados pregunta siempre | Guía para armarlo a mano |
| T3 | El enlace, con apps que la persona no tiene | Se instala y se pueden quitar | Dejar solo Inti, y que cada quien agregue las suyas |
| **T4** | Teléfono bloqueado, con **Previsualizar** en **Siempre**, **Si desbloqueaste** y **Nunca** | Llega el texto en las dos primeras | Pedir **Siempre** y explicar que los montos se verán en la pantalla bloqueada |
| **T5** | «Probar» con Inti a la vista. El latido del día con Inti cerrada y con el teléfono bloqueado | Se oye y se borra solo, sin sonido ni pantalla | Quitar el latido y medir solo el silencio |
| T6 | Resumen programado, un modo de concentración y ahorro de batería | Llega, aunque sea tarde | Decirlo al activar |
| T7 | La app del banco con **Solicitar Face ID** | No llega: confirmarlo | — |
| T8 | Reiniciar, recibir un aviso sin desbloquear y después desbloquear | Se pierde: confirmarlo | — |
| T9 | Diez avisos en un minuto. Después, tres en modo avión y volver | Entran todos, una vez cada uno | Revisar la cola |
| T10 | Un SMS de un número corto. ¿Qué llega en **Remitente**? ¿Importan mayúsculas y tildes en **El mensaje contiene**? | Llega el número | Escribir el nombre del banco en Remitente |
| T11 | Cerrar la sesión y recibir un aviso | No se guarda nada | Es un requisito: no se publica |
| T12 | Actualizar Inti y repetir T1 | Igual que antes | Revisar los nombres de la acción |

Si la acción de Inti no sale en Atajos, abre Inti una vez y reinicia el teléfono. En noviembre de 2026 alguien reportó iPhone con iOS 27 en los que las acciones de su app tardaban días en salir, y Apple no ha contestado.

De paso, mira también: que la fecha llegue con segundos (dos atajos con la misma app no deben repetir un aviso), que el botón **Pegar** no pregunte, y desde qué apps sale «Compartir › Inti».
