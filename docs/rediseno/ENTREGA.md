# Entrega del rediseño

> Borrador: faltan las imágenes de antes y después, el resultado de la segunda revisión y la prueba en el emulador.

Qué cambió, qué necesita tu decisión y qué falta comprobar. Las razones están en el [diagnóstico](DIAGNOSTICO.md), la dirección en [direcciones](DIRECCION.md) y las reglas para seguir en el [sistema de diseño](../SISTEMA_DE_DISENO.md).

## La dirección: Terrazas

Inti resta de lo que tienes lo que vence en 30 días. Esa resta ahora se ve: cada pago es un bloque, la tierra es lo que queda libre y el sol se apoya en esa línea. Es el único dibujo de la app y sale de su regla central, así que explica en vez de decorar. El tema claro es el día y el oscuro, la noche del mismo paisaje.

## Antes y después

![Las pestañas](img/antes-despues-1.png)

![Registrar, mover y pagar](img/antes-despues-2.png)

![Negocio, personas y perfil](img/antes-despues-3.png)

## Lo que se quitó

- Los componentes anteriores: tarjetas, botones, avisos breves, filas, cabeceras y campos.
- La letra Plus Jakarta Sans y los íconos de Material. Quedan Archivo y Lucide.
- La ruta `/desbloquear`: el bloqueo ahora es una capa encima, no una pantalla.
- Pantallas repetidas: Reportes y Resúmenes son una sola.
- Textos que prometían lo que la app no hace: emitir facturas, "sin costo", avisos de seguridad.

Ninguna función se quitó. Lo que vivía en el Perfil se movió a donde se usa: los bancos a Cuentas, el negocio al Inicio, compartir a Cuentas, los impuestos a Planes y al negocio, y las reglas a Movimientos.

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

- **Pantallas:** Pagos en Planes, movimientos de una sola cuenta, gastos de una categoría y dispositivos con tu cuenta.
- **Deshacer** en casi todo lo que se borra, se cobra o se paga.
- **Registrar:** centavos en cuentas en dólares y euros, y a dónde llegó un retiro o un traslado.
- **Para el negocio:** concepto, número real y fecha en cada factura, cantidad en las cotizaciones y varios repartos en los gastos de grupo.
- **Privacidad:** los saldos no se ven en el selector de apps; al salir o eliminar la cuenta no queda nada de una persona para la siguiente; los tres intentos del PIN se cuentan en toda la app.
- **Dependencias:** `lucide_icons_flutter` (íconos), `connectivity_plus` (saber si hay internet) y `share_plus` (hoja de compartir). `local_auth_android` y `local_auth_darwin` ya venían con `local_auth`; se declaran para que el diálogo de la huella salga en español.

## Lo que se corrigió de antes

La revisión también encontró fallas que venían de la versión anterior. Las que más cambian lo que ves:

- El IVA de un bimestre desaparecía el día en que el bimestre se cerraba, 11 días antes de tener que pagarlo.
- Un pago fijo ya pagado se restaba dos veces del disponible y nunca pasaba al mes siguiente.
- Un monto con decimales en una factura quedaba multiplicado por 100.
- Al importar un extracto se podía leer la columna equivocada y cambiar el signo o el valor.
- Deshacer un gasto hecho con tarjeta no dejaba la tarjeta como estaba.
- Lo de una persona le quedaba a la siguiente que entrara en el mismo teléfono.

## Para tu backend

Lo que existía sigue igual y lo nuevo es opcional, con una sola excepción: `StatementReader.read` ahora devuelve los renglones junto con lo que no pudo leer (`StatementReading`), no solo la lista.

| Interfaz | Qué se sumó |
|---|---|
| Todo lo que crea algo: mover plata, facturas, cuentas, metas, grupos, deudas… | `requestId`: la misma solicitud repetida no puede mover la plata ni crear algo dos veces |
| `AccountsRepository`, `InvestmentsRepository` | De quién es la plata al conectar, y `setOwnership` o `update` para cambiarlo después |
| Facturas, pagos a proveedores, cotizaciones, facturas mensuales, deudas y grupos | `reopen`, `release` y `restore`, para poder deshacer |
| `InvoicesRepository`, `BillsRepository` | Número real, concepto y fecha de la factura; fecha de la compra |
| `GroupsRepository` | Sumar y sacar personas, reparto distinto por persona y varios pagos de una vez |
| `DebtsRepository`, `TransactionsRepository` | Guardar, cambiar o borrar varios de una vez: todos o ninguno |
| `AuthRepository`, `DevicesRepository` | Eliminar la cuenta; ver y cerrar otras sesiones |

El archivo para el contador cambió de formato: separa con punto y coma, que es lo que Excel espera en español, y trae más columnas.
