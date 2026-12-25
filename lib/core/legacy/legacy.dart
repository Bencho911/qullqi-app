import 'package:flutter/material.dart';

import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/page.dart';
import 'package:inti/core/widgets/sheets.dart';
import 'package:inti/core/widgets/toast.dart';

export 'banner.dart';
export 'basics.dart';
export 'feedback.dart';
export 'hero_balance.dart';
export 'legacy_tokens.dart';
export 'q_button.dart';
export 'rows.dart';

// PROVISIONAL: ver legacy_tokens.dart.

Future<T?> showQSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) => showAppSheet<T>(
  context,
  title: title,
  builder: (context) =>
      Padding(padding: AppSpace.side, child: builder(context)),
);

void showQToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) => showToast(context, message, actionLabel: actionLabel, onAction: onAction);

/// Pantallas de monto que aún no usan `KeypadPage`.
class KeypadLayout extends StatelessWidget {
  const KeypadLayout({
    required this.fields,
    required this.keypad,
    required this.action,
    super.key,
  });

  final List<Widget> fields;
  final Widget keypad;
  final Widget action;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView(padding: AppSpace.side, children: fields),
      ),
      keypad,
      ActionBar(primary: action),
    ],
  );
}

/// Margen lateral de un sliver, para las pestañas que aún no migran.
class GutterSliver extends StatelessWidget {
  const GutterSliver({required this.child, super.key, this.top = 0});

  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: AppSpace.side.copyWith(top: top),
      child: child,
    ),
  );
}
