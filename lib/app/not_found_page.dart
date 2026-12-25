import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/app/routes.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Un enlace que no lleva a ninguna parte (viejo o mal copiado).
class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Enlace no encontrado',
    showTitle: false,
    children: [
      StateView(
        mood: StateMood.error,
        title: 'Este enlace no lleva a ninguna parte',
        message: 'Puede estar vencido o mal copiado. Tus datos están bien.',
        actionLabel: 'Ir al inicio',
        onAction: () => context.go(Routes.home),
      ),
    ],
  );
}
