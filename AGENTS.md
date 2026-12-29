# Para una IA que trabaje en este repositorio

Lee en este orden: `docs/CONTINUAR.md` (en qué va y qué sigue), `docs/SISTEMA_DE_DISENO.md` (diseño y palabras) y `docs/SERVIDOR.md` (cómo se conecta con `inti-backend`).

- Código en inglés; comentarios, textos, commits y respuestas en español de Colombia, claros y cortos.
- Lo que mueve plata pasa por `Ledger`, `BusinessLedger` o `Billing`, nunca directo al repositorio. Con servidor, cada operación es un solo pedido.
- Sin `INTI_API_URL` la app es la demostración y todas sus pruebas pasan. Con ella, nada inventado.
- `BankNotificationListener` y `SaveBankAlertIntent` no se renombran ni se mueven: el permiso y los atajos quedan atados a ese nombre.
- Antes de decir que está listo: `flutter analyze` limpio y las pruebas de lo que tocaste.
- No subas nada a GitHub sin que el dueño lo pida.
