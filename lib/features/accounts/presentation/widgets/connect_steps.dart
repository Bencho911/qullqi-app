import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/data/request_key.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/institution_colors.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Piezas que comparten "Conectar un banco" y "Conectar tus inversiones":
/// elegir, entender el permiso, esperar y ver el resultado.

/// El número de la conexión que se le pide a cada banco ("cuenta bbva"), según
/// lo que ya se veía de él al elegirlo. Va con el banco y no con la pantalla:
/// quien deja de esperar, no la ve en sus cuentas y la conecta otra vez pide la
/// misma, y no queda repetida. Otra cuenta del mismo banco sí es otra.
///
/// Se estrena cuando se sabe que quedó, también si la persona ya no estaba
/// mirando: quien la quita y la conecta de nuevo pide una nueva.
final ProviderFamily<RequestKey, String> connectKeyProvider =
    Provider.family<RequestKey, String>((ref, bank) => RequestKey());

/// Un banco o fondo para elegir.
class SourceRow extends StatelessWidget {
  const SourceRow({
    required this.name,
    required this.badge,
    required this.detail,
    required this.onTap,
    super.key,
    this.tag,
  });

  final String name;
  final String badge;

  /// Qué se puede conectar de ahí ("Ahorros y tarjetas").
  final String detail;

  /// Estado, si ya hay algo de ahí en Inti.
  final Tag? tag;

  /// `null` si no hay nada más que conectar de ahí.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => RowTile(
    leading: LeadingText(badge, tint: InstitutionColors.of(badge)),
    title: name,
    subtitle: detail,
    tags: [?tag],
    onTap: onTap,
  );
}

/// El permiso en tres datos: qué ve Inti, qué no puede hacer y cómo se quita.
class PermissionFacts extends StatelessWidget {
  const PermissionFacts({
    required this.sees,
    required this.cannot,
    required this.revoke,
    super.key,
  });

  final String sees;
  final String cannot;
  final String revoke;

  @override
  Widget build(BuildContext context) => RowGroup(
    children: [
      RowTile(
        leading: const LeadingIcon(AppIcons.show),
        title: 'Qué ve Inti',
        subtitle: sees,
      ),
      RowTile(
        leading: const LeadingIcon(AppIcons.lock),
        title: 'Qué no puede hacer',
        subtitle: cannot,
      ),
      RowTile(
        leading: const LeadingIcon(AppIcons.disconnect),
        title: 'Cómo se quita',
        subtitle: revoke,
      ),
    ],
  );
}

/// La autorización, con la forma de ver qué se guarda antes de aceptar.
class ConsentField extends StatelessWidget {
  const ConsentField({
    required this.source,
    required this.value,
    required this.onChanged,
    super.key,
    this.error,
  });

  /// De quién es la información ("Bancolombia").
  final String source;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CheckTile(
        value: value,
        onChanged: onChanged,
        error: error,
        label:
            'Autorizo a Inti a consultar mi información financiera en '
            '$source, según las leyes 1266 de 2008 y 1581 de 2012.',
      ),
      Padding(
        // El texto queda alineado con el de la casilla: el margen, más la
        // casilla (que trae 15 de aire), menos el aire propio del botón.
        padding: const EdgeInsets.only(
          left: AppSpace.gutter + AppSize.touch - 15 - AppSpace.sm,
        ),
        child: AppButton.text(
          label: 'Ver qué guardamos',
          onPressed: () => context.push(Routes.myData),
        ),
      ),
    ],
  );
}

/// Cuánto se espera a que un banco conteste. Pasado este tiempo no se sabe si
/// la conexión quedó: se dice así, y no que falló.
const Duration connectTimeout = Duration(seconds: 30);

/// Una solicitud a un banco que no encierra a nadie: tiene límite y se puede
/// dejar de esperar.
///
/// Dejar de esperar no la cancela. Si la respuesta llega tarde y la persona
/// sigue ahí, se le muestra; si ya pidió otra cosa, se ignora. Si un enlace la
/// llevó a otra parte, se le dice allá cómo quedó.
class BankCall {
  int _current = 0;
  Timer? _limit;
  bool _left = false;

  Future<void> run<T>(
    Future<T> Function() work, {
    required ValueChanged<T> onDone,
    required ValueChanged<Object> onFailed,
    required VoidCallback onLimit,
    required ValueChanged<bool> onAway,
  }) async {
    final mine = ++_current;
    _limit?.cancel();
    _limit = Timer(connectTimeout, onLimit);
    final T answer;
    try {
      answer = await work();
    } on Object catch (e) {
      if (mine != _current) return;
      _limit?.cancel();
      return _left ? onAway(false) : onFailed(e);
    }
    if (mine != _current) return;
    _limit?.cancel();
    _left ? onAway(true) : onDone(answer);
  }

  /// La persona no quiere esperar más.
  void giveUp() => _limit?.cancel();

  /// La pantalla se cerró.
  void dispose() {
    _left = true;
    _limit?.cancel();
  }
}

/// Dice cómo quedó la conexión con [source] a quien ya no está en su pantalla.
/// Se arma con ella abierta: después no hay con qué. Si quedó, [key] ya sirvió.
ValueChanged<bool> tellFromAway(
  BuildContext context,
  String source, {
  RequestKey? key,
}) {
  final lasting = lastingContext(context);
  return (ok) {
    if (ok) key?.renew();
    if (!lasting.mounted) return;
    showToast(
      lasting,
      ok
          ? 'Conectamos $source'
          : 'No pudimos conectar con $source. Intenta de nuevo.',
      kind: ok ? ToastKind.done : ToastKind.failed,
    );
  };
}

/// El banco está respondiendo. Si tarda, se puede dejar de esperar.
class ConnectWait extends StatelessWidget {
  const ConnectWait({required this.source, required this.onGiveUp, super.key});

  final String source;
  final VoidCallback onGiveUp;

  @override
  Widget build(BuildContext context) => Semantics(
    namesRoute: true,
    explicitChildNodes: true,
    label: 'Conectando con $source',
    child: Scaffold(
      body: SafeArea(
        child: BusyView(
          title: 'Conectando con $source',
          message: 'Puede tardar unos segundos.',
          onGiveUp: onGiveUp,
        ),
      ),
    ),
  );
}

/// Lo que se acaba de conectar ya se llevaba a mano. Si es lo mismo, esa plata
/// está contando dos veces; no se da por hecho, porque se pueden tener dos.
class AlreadyByHand extends StatelessWidget {
  const AlreadyByHand({required this.title, required this.onSee, super.key});

  /// "¿Es la misma Nequi que llevas a mano?".
  final String title;
  final VoidCallback onSee;

  @override
  Widget build(BuildContext context) => InlineNotice(
    tone: MessageTone.warning,
    margin: AppSpace.side.copyWith(top: AppSpace.sm),
    title: title,
    message:
        'Si es la misma, elimina la que llevas a mano: su plata está contando '
        'dos veces.',
    actionLabel: 'Ver la que llevas a mano',
    onAction: onSee,
  );
}

/// Cómo salió, a pantalla completa.
class ConnectOutcome extends StatelessWidget {
  const ConnectOutcome({required this.state, super.key});

  final StateView state;

  @override
  Widget build(BuildContext context) => AppPage.sky(
    title: state.title,
    modal: true,
    header: const SizedBox.shrink(),
    children: [state],
  );
}

/// Se dejó de esperar y no se sabe si quedó. No dice que falló: repetirla a
/// ciegas dejaría la cuenta dos veces.
class ConnectUnknown extends StatelessWidget {
  const ConnectUnknown({
    required this.message,
    required this.checkLabel,
    required this.onCheck,
    required this.onRetry,
    super.key,
    this.retryFirst = false,
  });

  /// Qué pasó y dónde se comprueba.
  final String message;
  final String checkLabel;
  final VoidCallback onCheck;
  final VoidCallback onRetry;

  /// Lo principal es reintentar: hay algo a medias esperando la cuenta.
  final bool retryFirst;

  @override
  Widget build(BuildContext context) {
    const retry = 'Reintentar';
    return ConnectOutcome(
      state: StateView(
        mood: StateMood.nothing,
        title: 'No sabemos si quedó conectada',
        message: message,
        actionLabel: retryFirst ? retry : checkLabel,
        onAction: retryFirst ? onRetry : onCheck,
        secondaryLabel: retryFirst ? checkLabel : retry,
        onSecondary: retryFirst ? onCheck : onRetry,
      ),
    );
  }
}
