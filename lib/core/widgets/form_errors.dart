import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'package:inti/core/feel/haptics.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/widgets/fields.dart';
import 'package:inti/core/widgets/rows.dart';

/// Lleva a la persona al primer dato que falta o está mal, le da el foco y
/// anuncia cuántos hay.
///
/// Se llama después de marcar los errores al intentar guardar:
///
/// ```dart
/// setState(() => _tried = true);
/// if (!_valid) return revealErrors(context);
/// ```
void revealErrors(BuildContext context) {
  Haptics.reject();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final found = <Element>[];
    void visit(Element e) {
      final hasError = switch (e.widget) {
        AppField(:final error) => error != null,
        PickField(:final error) => error != null,
        CheckTile(:final error) => error != null,
        FieldMessage(:final error) => error != null,
        _ => false,
      };
      if (hasError) {
        found.add(e);
        return;
      }
      e.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    if (found.isEmpty) return;

    unawaited(
      Scrollable.ensureVisible(
        found.first,
        alignment: 0.2,
        duration: AppMotion.of(context, AppMotion.standard),
        curve: AppMotion.enter,
      ),
    );
    void focus(Element e) {
      final w = e.widget;
      if (w is EditableText) {
        w.focusNode.requestFocus();
        return;
      }
      e.visitChildren(focus);
    }

    focus(found.first);
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        found.length == 1
            ? 'Falta un dato por corregir'
            : 'Faltan ${found.length} datos por corregir',
        Directionality.of(context),
      ),
    );
  });
}
