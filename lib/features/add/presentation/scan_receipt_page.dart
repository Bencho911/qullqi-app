import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/widgets.dart';
import 'package:inti/features/add/data/receipt_reader.dart';
import 'package:inti/features/add/presentation/widgets/receipt_sketch.dart';
import 'package:inti/features/transactions/presentation/widgets/step_switcher.dart';

enum _Stage { ready, reading, denied, unreadable, failed }

/// Escanear una factura. Primero dice qué va a leer y para qué quiere la
/// cámara; lo leído se revisa y se corrige en "Registrar gasto" antes de
/// guardarlo.
class ScanReceiptPage extends ConsumerStatefulWidget {
  const ScanReceiptPage({super.key});

  @override
  ConsumerState<ScanReceiptPage> createState() => _ScanReceiptPageState();
}

class _ScanReceiptPageState extends ConsumerState<ScanReceiptPage> {
  _Stage _stage = _Stage.ready;

  Future<void> _scan() async {
    if (_stage == _Stage.reading) return;
    setState(() => _stage = _Stage.reading);
    try {
      final read = await ref.read(receiptReaderProvider).read();
      if (!mounted) return;
      if (read == null) {
        setState(() => _stage = _Stage.ready);
        return;
      }
      Haptics.commit();
      context.pushReplacement(Routes.addExpense, extra: read);
    } on ReceiptException catch (e) {
      _stop(switch (e.problem) {
        ReceiptProblem.cameraDenied => _Stage.denied,
        ReceiptProblem.unreadable => _Stage.unreadable,
      });
    } on Object {
      _stop(_Stage.failed);
    }
  }

  void _stop(_Stage stage) {
    if (!mounted) return;
    Haptics.failure();
    setState(() => _stage = stage);
  }

  void _byHand() => context.pushReplacement(Routes.addExpense);

  @override
  Widget build(BuildContext context) =>
      StepSwitcher(step: _stage, child: _step());

  Widget _step() => switch (_stage) {
    _Stage.ready => AppPage(
      title: 'Escanear factura',
      subtitle:
          'Leemos el comercio, el NIT y el valor. Tú los revisas antes de '
          'guardar.',
      modal: true,
      footer: ActionBar(
        primary: AppButton(
          label: 'Abrir la cámara',
          icon: AppIcons.camera,
          onPressed: _scan,
        ),
        secondary: AppButton.text(
          label: 'Registrar a mano',
          expand: true,
          onPressed: _byHand,
        ),
      ),
      children: const [
        ReceiptSketch(),
        SizedBox(height: AppSpace.lg),
        TrustNote(
          'Usamos la cámara solo para leer la factura. La foto no se guarda.',
          icon: AppIcons.camera,
        ),
      ],
    ),
    _Stage.reading => const AppPage(
      title: 'Escanear factura',
      showTitle: false,
      modal: true,
      children: [
        Padding(
          padding: EdgeInsets.only(top: AppSpace.xxl * 2),
          child: BusyView(
            title: 'Leyendo la factura',
            message: 'Toma unos segundos.',
          ),
        ),
      ],
    ),
    _Stage.denied => _Problem(
      mood: StateMood.nothing,
      title: 'Inti no puede usar la cámara',
      message:
          'Para escanear, permítela en los ajustes del teléfono, en los '
          'permisos de Inti. Si prefieres, anota la factura a mano.',
      primary: AppButton(label: 'Registrar a mano', onPressed: _byHand),
      secondary: AppButton.text(
        label: 'Ya la permití',
        expand: true,
        onPressed: _scan,
      ),
    ),
    _Stage.unreadable || _Stage.failed => _Problem(
      mood: StateMood.error,
      title: 'No pudimos leer la factura',
      message: _stage == _Stage.failed
          ? 'Algo falló de nuestro lado. Prueba otra vez o anótala a mano.'
          : 'Ponla estirada y completa dentro del marco, con buena luz.',
      primary: AppButton(
        label: 'Tomar otra foto',
        icon: AppIcons.camera,
        onPressed: _scan,
      ),
      secondary: AppButton.text(
        label: 'Registrar a mano',
        expand: true,
        onPressed: _byHand,
      ),
    ),
  };
}

/// No se pudo, y qué hacer ahora.
class _Problem extends StatelessWidget {
  const _Problem({
    required this.mood,
    required this.title,
    required this.message,
    required this.primary,
    required this.secondary,
  });

  final StateMood mood;
  final String title;
  final String message;
  final Widget primary;
  final Widget secondary;

  @override
  Widget build(BuildContext context) => AppPage.sky(
    title: 'Escanear factura',
    modal: true,
    header: const SizedBox.shrink(),
    footer: ActionBar(primary: primary, secondary: secondary),
    children: [
      Semantics(
        liveRegion: true,
        child: StateView(mood: mood, title: title, message: message),
      ),
    ],
  );
}
