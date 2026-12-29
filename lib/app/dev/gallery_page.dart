import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/theme/app_colors.dart';
import 'package:inti/core/theme/app_icons.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/theme/theme_mode.dart';
import 'package:inti/core/widgets/widgets.dart';

/// Galería del sistema de diseño: cada componente con datos de ejemplo, en el
/// tema que esté puesto. Herramienta interna (solo en desarrollo); las reglas
/// están en `docs/SISTEMA_DE_DISENO.md`.
class GalleryPage extends ConsumerStatefulWidget {
  const GalleryPage({super.key});

  @override
  ConsumerState<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends ConsumerState<GalleryPage> {
  String _kind = 'todos';
  int _segment = 0;
  Set<String> _friends = {'ana'};
  bool _switch = true;
  bool _busy = false;
  String _digits = '85400';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AppPage.sky(
      title: 'Sistema de diseño',
      actions: [
        CircleButton(
          icon: dark ? AppIcons.light : AppIcons.dark,
          tooltip: dark ? 'Usar tema de día' : 'Usar tema de noche',
          onTap: () => unawaited(
            ref
                .read(themeModeProvider.notifier)
                .select(dark ? ThemeMode.light : ThemeMode.dark),
          ),
        ),
      ],
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Figure(
            label: 'Disponible para gastar',
            value: 3208672,
            caption: r'Después de pagar $9.041.328 de aquí al 23 de noviembre.',
            onInfo: () => unawaited(
              showAppSheet<void>(
                context,
                title: 'Una hoja',
                builder: (context) => FactList(
                  children: [
                    FactRow.money('En tus cuentas', 12250000),
                    FactRow.money('Disponible', 3208672, emphasis: true),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          const Landscape(),
        ],
      ),
      children: [
        Section(
          title: 'Botones',
          children: [
            Padding(
              padding: AppSpace.side,
              child: Column(
                spacing: AppSpace.sm,
                children: [
                  AppButton(
                    label: 'Guardar gasto',
                    loading: _busy,
                    loadingLabel: 'Guardando…',
                    onPressed: () async {
                      setState(() => _busy = true);
                      await Future<void>.delayed(const Duration(seconds: 1));
                      if (!context.mounted) return;
                      setState(() => _busy = false);
                      showToast(
                        context,
                        'Gasto guardado',
                        actionLabel: 'Deshacer',
                        onAction: () {},
                      );
                    },
                  ),
                  AppButton.secondary(
                    label: 'Conectar un banco',
                    icon: AppIcons.connect,
                    onPressed: () {},
                  ),
                  const AppButton(label: 'Deshabilitado', onPressed: null),
                  AppButton.danger(label: 'Eliminar meta', onPressed: () {}),
                  AppButton.text(label: 'Ahora no', onPressed: () {}),
                ],
              ),
            ),
          ],
        ),
        Section(
          title: 'Elegir',
          children: [
            ChoiceChips<String>(
              options: const [
                Choice('todos', 'Todos'),
                Choice('gastos', 'Gastos', icon: AppIcons.expense),
                Choice('ingresos', 'Ingresos', icon: AppIcons.income),
              ],
              selected: _kind,
              onSelected: (v) => setState(() => _kind = v),
            ),
            const SizedBox(height: AppSpace.sm),
            Padding(
              padding: AppSpace.side,
              child: Segmented<int>(
                options: const [
                  Choice(0, 'Pagos'),
                  Choice(1, 'Presupuestos'),
                  Choice(2, 'Metas'),
                ],
                selected: _segment,
                onSelected: (v) => setState(() => _segment = v),
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            MultiChips<String>(
              options: const [
                Choice('ana', 'Ana'),
                Choice('beto', 'Beto'),
                Choice('caro', 'Caro'),
              ],
              selected: _friends,
              onChanged: (v) => setState(() => _friends = v),
            ),
            SwitchTile(
              title: 'Avisarme antes de cada pago',
              subtitle: '3 días antes y el mismo día',
              value: _switch,
              onChanged: (v) => setState(() => _switch = v),
            ),
          ],
        ),
        Section(
          title: 'Filas y etiquetas',
          count: 3,
          action: 'Ver todo',
          onAction: () {},
          children: [
            RowGroup(
              children: [
                RowTile(
                  leading: LeadingIcon(
                    AppIcons.groceries,
                    tint: c.hue(Hue.green),
                  ),
                  title: 'Éxito Chapinero',
                  subtitle: 'Nequi, hoy 14:32',
                  value: const MoneyText(-85400),
                  onTap: () {},
                ),
                RowTile(
                  leading: LeadingIcon(AppIcons.fees, tint: c.hue(Hue.green)),
                  title: 'Anticipo proyecto UX',
                  subtitle: 'Davivienda, ayer 11:15',
                  tags: const [Tag('Negocio', tone: TagTone.business)],
                  value: MoneyText(2500000, signed: true, color: c.income),
                  onTap: () {},
                ),
                RowTile(
                  leading: LeadingIcon(
                    AppIcons.disconnect,
                    tint: Tint(c.dangerInk, c.dangerSoft),
                  ),
                  title: 'Reconecta Davivienda',
                  subtitle: 'Venció el permiso: el saldo es del 17 de octubre.',
                  onTap: () {},
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Wrap(
                spacing: AppSpace.xs,
                runSpacing: AppSpace.xs,
                children: [
                  Tag('Por revisar', tone: TagTone.transfer),
                  Tag('Vence en 3 días', tone: TagTone.warning),
                  Tag('Vencida', tone: TagTone.danger),
                  Tag('Pagada', tone: TagTone.success),
                ],
              ),
            ),
          ],
        ),
        Section(
          title: 'Avisos',
          children: [
            InlineNotice(
              tone: MessageTone.warning,
              title: 'A este ritmo te quedas corto',
              message: r'Te faltarían $2.021.050 antes de que termine octubre.',
              actionLabel: 'Ver presupuestos',
              onAction: () {},
            ),
          ],
        ),
        const Section(
          title: 'Barras',
          children: [
            Padding(
              padding: AppSpace.side,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpace.md,
                children: [
                  PaceMeter(
                    value: 0.85,
                    today: 0.77,
                    tone: MeterTone.warning,
                    semanticLabel: 'Vas en el 85 % de Mercado',
                  ),
                  PaceMeter(
                    value: 1.2,
                    today: 0.77,
                    limitAt: 0.83,
                    tone: MeterTone.danger,
                    semanticLabel: 'Te pasaste en Suscripciones',
                  ),
                ],
              ),
            ),
            SizedBox(height: AppSpace.xs),
            TodayLegend('Hoy: va el 77 % del mes'),
          ],
        ),
        const Section(
          title: 'Campos',
          children: [
            AppField(label: '¿Dónde fue?', hint: 'Éxito Calle 80'),
            SizedBox(height: AppSpace.md),
            AppField(label: 'Correo', error: 'Le falta algo como @correo.com.'),
            SizedBox(height: AppSpace.md),
            Padding(
              padding: AppSpace.side,
              child: SearchField(
                hint: 'Buscar en tus movimientos',
                onChanged: _ignore,
              ),
            ),
          ],
        ),
        Section(
          title: 'Montos',
          children: [
            ColoredBox(
              color: c.sky,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: AmountDisplay(
                  label: '¿Cuánto gastaste?',
                  digits: _digits,
                  note: r'En Nequi tienes $540.000.',
                ),
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            BanknoteBar(
              onAdd: (v) => setState(
                () => _digits = '${(int.tryParse(_digits) ?? 0) + v}',
              ),
            ),
            AmountKeypad(
              digits: _digits,
              onChanged: (d) => setState(() => _digits = d),
            ),
          ],
        ),
        Section(
          title: 'Estados',
          children: [
            StateView(
              title: 'Empieza con una cuenta',
              message: 'Conecta tu banco y verás cuánto puedes gastar.',
              actionLabel: 'Conectar un banco',
              onAction: () {},
            ),
            const SizedBox(height: AppSpace.lg),
            const SkeletonRows(count: 2),
          ],
        ),
        Section(
          title: 'Letra',
          children: [
            Padding(
              padding: AppSpace.side,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpace.xs,
                children: [
                  for (final (name, style) in [
                    ('Título', AppTypography.title),
                    ('Encabezado', AppTypography.heading),
                    ('Destacado', AppTypography.strong),
                    ('Cuerpo', AppTypography.body),
                    ('Apoyo', AppTypography.small),
                  ])
                    Text(name, style: style.copyWith(color: c.ink)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

void _ignore(String _) {}
