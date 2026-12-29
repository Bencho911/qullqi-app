# Diagnóstico del rediseño

Siete especialistas revisaron la app sin tocar el código: UX, visual, sistema de diseño, movimiento, accesibilidad, contenido e ingeniería. Midieron sobre las 86 pantallas del inventario, con la app corriendo en pruebas. Aquí están los hallazgos sin duplicados. Los códigos permiten rastrear cada uno: UX, V (visual), SD (sistema), M (movimiento), A11Y (accesibilidad), T (contenido) e ING (ingeniería).

## Qué se conserva, qué se mejora y qué se rehace

**Se conserva**
- La regla central: disponible = lo que tienes menos lo que vence en 30 días.
- Todo, Personal y Negocio como eje de la app, y las cuatro pestañas con el botón de registrar.
- Los datos detrás de repositorios, el reloj y la identidad inyectables, los montos en enteros y todas las rutas.
- El tono: de tú, en español de Colombia, sin regaños.
- Confirmar que eres tú antes de mover plata, y descartar un formulario con una pregunta.

**Se mejora**
- Avisos, presupuestos, metas, detalle de cuentas y movimientos: la función estaba bien, la jerarquía no.
- Textos: un solo nombre para cada cosa y ninguna promesa que la app no cumpla.

**Se rehace**
- Dirección visual, íconos, tipografía y tema oscuro.
- Inicio, sección de pagos, registrar con teclado de montos, bienvenida y bloqueo.
- Todos los componentes de selección, avisos breves, filas, campos y estados.
- La navegación: transiciones, gesto de volver y bloqueo.

## Críticos

| Hallazgo | Impacto | Códigos | Solución |
|---|---|---|---|
| "Puedes gastar por día" contradecía al disponible: $765.250 por 8 días son 6,1 millones, y el disponible era de 3,2 | Seguir ese consejo deja en cero antes del arriendo | UX-01, V01, T1 | Pasa a "Cómo va octubre" y dice hasta cuándo sirve. Con aprobación del dueño, ahora reparte lo disponible: $401.084, igual en el Inicio, el widget y Siri |
| El teclado de montos quedaba bajo el botón en teléfonos pequeños, con texto grande o en horizontal | No se podía escribir el monto | M1, V02, A11Y-02, ING-05, UX-12 | `KeypadPage`: cifra, teclas y botón siempre a la vista; en horizontal, dos columnas |
| Una respuesta perdida al mover plata decía "no se movió nada" y ofrecía reintentar | Transferir dos veces | T2, ING-02 | Cuarto resultado, "No sabemos si se movió", sin reintento, y un identificador por solicitud |
| Un doble toque creaba dos facturas o cobraba dos veces | Ingresos e IVA inflados | M4, ING-04 | Una acción a la vez en pantalla y repositorios que no repiten |
| Si una fuente fallaba, la cifra se calculaba sin ella: el disponible subía $630.000 | Decidir con plata que no hay | ING-03 | `combineAsync`: sin todo lo que la compone no hay cifra |
| El bloqueo borraba lo escrito, perdía los enlaces y cancelaba los recordatorios | Trabajo perdido y pagos sin aviso | UX-03, A11Y-07, ING-06 | El bloqueo es una capa encima, no una pantalla |
| La hora quedaba guardada: con la app abierta desde ayer, "vence mañana" era hoy | Pagar tarde | ING-07 | `nowProvider` se refresca a medianoche y al volver |
| Seis pantallas filtraban por Personal o Negocio sin decirlo | Leer una parte como el total | UX-02 | La vista activa se ve y se cambia en la barra (`ScopeAction`) |
| Todo lo conectado quedaba en Personal | El negocio no se podía separar | UX-04 | Se elige de quién es la plata al conectar |
| Los pagos no se podían tocar y los avisos no llevaban a ellos | Ver el problema sin poder resolverlo | UX-05 | Cada pago lleva a donde se resuelve; Planes gana la sección Pagos |
| Sin cuentas, registrar un gasto era un callejón sin salida | Quien usa efectivo no podía empezar | UX-06, ING-08 | Crear el efectivo en un toque sin perder el monto |
| 182 controles se anunciaban como botón y no hacían nada con lector de pantalla | App inutilizable con TalkBack o VoiceOver | A11Y-01 | Nombre, papel y acción en un solo nodo; lo revisa una prueba en cada pantalla |
| Los montos se partían entre dígitos con texto grande | Leer otra cifra | A11Y-03 | Un monto nunca se parte: baja completo o se ajusta |
| Lo elegido se distinguía por 1,05:1 | No saber qué está elegido | SD-01, V03, A11Y-06 | Relleno invertido |
| "Deshacer" en oscuro tenía 1,42:1, el aviso no se cerraba nunca y tapaba "Guardar" | Borrar sin querer el gasto anterior | SD-02, A11Y-04, M7, ING-01 | Aviso nuevo: se va solo, se lee y nunca tapa un botón |
| Reducir movimiento en iPhone no tenía efecto | Mareo | M2, A11Y-09 | `MotionScope` une las dos señales del sistema |
| Confirmar el segundo pago de una lista se quedaba girando | Tarea imposible de terminar | M3 | Cada propuesta tiene su propio estado |
| Textos que prometían lo que la app no hace: emisión de facturas, "sin costo", avisos de seguridad, fechas de impuestos | Confiar en algo que no pasa | T3, T4, T5, T6 | Reescritos con lo que de verdad ocurre |

## Altos

| Hallazgo | Códigos | Solución |
|---|---|---|
| 45 pantallas abrían sin transición y sin gesto de volver en iPhone | M5, ING-09 | Cada ruta define su página; una prueba lo exige |
| 19 avisos en una lista; la misma causa salía tres veces | UX-08 | Por resolver y novedades; una causa, un aviso; la campana baja al resolver |
| "Tus cuentas están al día" con un banco desconectado | M12 | "Actualizamos 5 de 6 cuentas. Falta Davivienda." |
| Lo que viene estaba en cinco lugares | UX-09, UX-10 | Planes, sección Pagos; Perfil queda solo para tu cuenta |
| Pagar la tarjeta abría en $0, sin fecha ni mínimo | UX-11 | Pago total, mínimo u otro valor, con todo el flujo diciendo "pagar" |
| La acción principal flotaba a media pantalla o bajo el teclado | UX-13, ING-14 | Siempre fija al pie |
| Apagar "Tengo negocio" escondía $3.750.000 sin avisar | UX-14, T15 | Dice qué se deja de ver y se puede deshacer |
| Lo separado para metas no se menciona junto al disponible | UX-15, T14 | Se dice al explicar el cálculo. Restarlo es decisión del dueño |
| Borrar deudas o gastos de grupo con un toque | SD-06, M13 | Se puede deshacer o se confirma |
| 15 operaciones sin respuesta si fallaban; el internet como culpable de todo | ING-11, T12 | Cada falla dice qué no se hizo; franja propia cuando no hay internet |
| Cerrar sesión a 12 px del 0, sin confirmar; tres PIN errados sacaban sin explicar | A11Y-08, M9 | Lejos, con confirmación y con una pantalla que explica |
| El verde de siempre, igual al de otras apps de plata del país | V09, V11 | Dirección Terrazas |
| Palabras y etiquetas partidas a la mitad | V05, V06, SD-05, SD-09 | Filas y datos que miden antes de repartir el ancho |
| La cifra de una cuenta contaba hacia la de otra al cambiar de vista | M6 | Cada cifra es de su cuenta |

## Contradicciones y cómo se resolvieron

- **Quitar o conservar "por día".** Contenido pedía quitarlo y UX moverlo. Se conserva, abajo y con su plazo: es una función existente. La fórmula la decidió el dueño: reparte lo disponible.
- **Tarjetas o filas.** Visual pedía menos bloques y sistema una sola tarjeta. Ganaron las filas: la única superficie con relleno es el objeto cuenta.
- **Migrar a `material_ui`.** Ingeniería lo propuso para recuperar las transiciones. Se logró lo mismo definiendo la página de cada ruta, sin tocar 110 archivos. Queda como tarea aparte, junto con subir a Flutter 3.50, que ya marca la versión actual como obsoleta.
- **Barra nativa de iOS o propia.** Se hizo propia, con las costumbres de cada sistema: flotante y translúcida en iPhone, de borde a borde en Android.
- **"Escanear factura" o "Escanear recibo".** Se queda "factura": es la palabra que la gente usa en Colombia y la que tienen los atajos del teléfono.
- **Textos en un archivo aparte.** Queda recomendado; hacerlo a la vez que el rediseño duplicaba el riesgo.
