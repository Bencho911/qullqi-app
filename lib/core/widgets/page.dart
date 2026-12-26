import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverToBoxAdapter;

import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/page_bleed.dart';

/// Margen que deja el contenido centrado en tabletas y en horizontal, sin que
/// lo tapen la cámara o la isla. [width] es el ancho disponible.
///
/// Lo usan la página y su barra de acción, para que queden en la misma línea.
EdgeInsets contentGutter(BuildContext context, double width) {
  final safe = MediaQuery.paddingOf(context);
  final spare = math.max(0, (width - AppSize.contentMax) / 2).toDouble();
  return EdgeInsets.only(
    left: math.max(safe.left, spare),
    right: math.max(safe.right, spare),
  );
}

/// Marco de toda pantalla de Inti.
///
/// Dos formas, según si la pantalla tiene una cifra protagonista:
///
/// - [AppPage]: fondo liso con el título grande. Listas, ajustes, formularios.
/// - [AppPage.sky]: la parte de arriba es cielo y lleva la cifra ([header]);
///   el contenido va debajo, sobre el fondo.
///
/// En las dos, el título pequeño aparece en la barra cuando el grande se
/// esconde al desplazar, el contenido llega hasta el borde inferior (respeta
/// los gestos del sistema) y [footer] queda fijo sobre el teclado.
class AppPage extends StatefulWidget {
  const AppPage({
    required this.title,
    this.children = const [],
    this.slivers = const [],
    super.key,
    this.subtitle,
    this.modal = false,
    this.showTitle = true,
    this.actions = const [],
    this.footer,
    this.onRefresh,
    this.grouped = false,
  }) : sky = false,
       header = null,
       bar = null;

  const AppPage.sky({
    required this.title,
    required Widget this.header,
    this.children = const [],
    this.slivers = const [],
    super.key,
    this.modal = false,
    this.actions = const [],
    this.bar,
    this.footer,
    this.onRefresh,
    this.grouped = false,
  }) : sky = true,
       showTitle = false,
       subtitle = null;

  final bool sky;

  /// Título. En [AppPage.sky] solo se ve en la barra al desplazar, porque la
  /// cifra ya dice de qué trata la pantalla.
  final String title;

  /// Frase bajo el título grande.
  final String? subtitle;

  /// `false` cuando el contenido ya trae su propio título.
  final bool showTitle;

  /// Lo que va sobre el cielo.
  final Widget? header;

  /// Reemplaza la barra completa (pestañas: selector de vista y perfil).
  final Widget? bar;

  /// Se abrió como tarea: se cierra con X.
  final bool modal;
  final List<Widget> actions;

  /// Contenido simple, de arriba a abajo.
  final List<Widget> children;

  /// Contenido en slivers, para listas largas. Va después de [children].
  final List<Widget> slivers;

  /// Botones fijos abajo (ver [ActionBar]).
  final Widget? footer;

  /// Deslizar hacia abajo para actualizar.
  final Future<void> Function()? onRefresh;

  /// Fondo agrupado: ajustes con bloques.
  final bool grouped;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  /// El desplazamiento principal de la ruta: así tocar la barra de estado en
  /// iOS sube al inicio, y la hoja apilada se cierra arrastrando.
  ScrollController? _scroll;
  final GlobalKey _titleKey = GlobalKey();

  /// El título grande ya no se ve: aparece el de la barra.
  bool _collapsed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = PrimaryScrollController.maybeOf(context);
    if (next == _scroll) return;
    _scroll?.removeListener(_onScroll);
    _scroll = next?..addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final box = _titleKey.currentContext?.findRenderObject();
    final scroll = _scroll;
    if (box is! RenderSliverToBoxAdapter || scroll == null) return;
    if (!scroll.hasClients || scroll.positions.length > 1) return;
    final height = box.child?.size.height ?? 0;
    final collapsed = scroll.offset > math.max(height - 12, 8);
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final page = w.grouped ? c.group : c.page;
    final top = w.sky ? c.sky : page;
    final canPop = Navigator.of(context).canPop();
    final showBarTitle = _collapsed || (!w.sky && !w.showTitle);

    final safe = MediaQuery.paddingOf(context);

    Widget scrollFor(EdgeInsets gutter) => CustomScrollView(
      primary: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: w.onRefresh == null
          ? null
          : const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverAppBar(
          pinned: true,
          backgroundColor: top,
          automaticallyImplyLeading: false,
          toolbarHeight: math.max(
            kToolbarHeight,
            MediaQuery.textScalerOf(context).scale(22) + AppSpace.lg,
          ),
          leading: w.bar != null
              ? null
              : w.modal
              ? const CloseButton()
              : canPop
              ? const BackButton()
              : null,
          titleSpacing: w.bar != null ? 0 : (canPop ? 0 : AppSpace.gutter),
          centerTitle: w.bar == null && context.isApple,
          title:
              w.bar ??
              AnimatedOpacity(
                opacity: showBarTitle ? 1 : 0,
                duration: AppMotion.of(context, AppMotion.fast),
                child: ExcludeSemantics(
                  // El título grande ya se lee como encabezado.
                  excluding: !showBarTitle,
                  child: Text(w.title, maxLines: 2),
                ),
              ),
          actions: w.bar != null ? null : w.actions,
          actionsPadding: const EdgeInsets.only(right: AppSpace.xs),
        ),
        SliverToBoxAdapter(
          key: _titleKey,
          child: ColoredBox(
            color: top,
            child: Padding(
              padding: gutter,
              child: w.sky
                  ? w.header
                  : w.showTitle
                  ? _LargeTitle(title: w.title, subtitle: w.subtitle)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
        DecoratedSliver(
          decoration: BoxDecoration(color: page),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverPadding(
                padding: gutter,
                sliver: SliverMainAxisGroup(
                  slivers: [
                    if (w.children.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: w.children,
                        ),
                      ),
                    ...w.slivers,
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: AppSpace.xl + (w.footer == null ? safe.bottom : 0),
                ),
              ),
            ],
          ),
        ),
        // Con poco contenido, debajo sigue el fondo y no el cielo.
        SliverFillRemaining(
          hasScrollBody: false,
          child: ColoredBox(color: page),
        ),
      ],
    );

    final scroll = LayoutBuilder(
      builder: (context, box) {
        final gutter = contentGutter(context, box.maxWidth);
        return PageBleed(insets: gutter, child: scrollFor(gutter));
      },
    );

    return Scaffold(
      backgroundColor: page,
      // Los avisos breves salen encima del pie, nunca sobre su botón.
      bottomNavigationBar: w.footer == null
          ? null
          : AboveKeyboard(child: w.footer!),
      body: TapToHideKeyboard(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Al estirar la lista más allá del borde (iOS), arriba sigue
            // habiendo cielo.
            if (w.sky)
              Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: 0.5,
                  widthFactor: 1,
                  child: ColoredBox(color: top),
                ),
              ),
            if (w.onRefresh == null)
              scroll
            else
              RefreshIndicator.adaptive(
                onRefresh: w.onRefresh!,
                color: c.action,
                backgroundColor: c.surface,
                edgeOffset: MediaQuery.paddingOf(context).top + kToolbarHeight,
                child: scroll,
              ),
          ],
        ),
      ),
    );
  }
}

/// Título que nunca parte una palabra. Con texto muy grande en una pantalla
/// angosta, "Bancolombia" no cabe en una línea: baja de tamaño lo justo para
/// que quepa, en vez de quedar "Bancolombi / a".
class TitleText extends StatelessWidget {
  const TitleText(this.text, {required this.style, super.key});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      // El ancho mínimo sin partir es el de la palabra más larga.
      final fit = box.maxWidth / painter.minIntrinsicWidth;
      painter.dispose();
      return Text(
        text,
        style: fit >= 1
            ? style
            : style.copyWith(fontSize: style.fontSize! * fit * 0.98),
      );
    },
  );
}

class _LargeTitle extends StatelessWidget {
  const _LargeTitle({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.gutter,
        AppSpace.xxs,
        AppSpace.gutter,
        AppSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: TitleText(
              title,
              style: AppTypography.title.copyWith(color: c.ink),
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xxs),
              child: Text(
                subtitle!,
                style: AppTypography.body.copyWith(color: c.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tocar fuera de un campo guarda el teclado. En iPhone el teclado de números
/// no trae tecla para cerrarlo.
class TapToHideKeyboard extends StatelessWidget {
  const TapToHideKeyboard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    // Solo cuenta si nada más respondió al toque.
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
    child: child,
  );
}

/// Sube con el teclado del sistema lo que va fijo al pie.
class AboveKeyboard extends StatelessWidget {
  const AboveKeyboard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

/// Botones fijos al pie: la acción principal siempre queda a la vista, al
/// alcance del pulgar y por encima del teclado.
class ActionBar extends StatelessWidget {
  const ActionBar({
    required this.primary,
    super.key,
    this.secondary,
    this.note,
  });

  final Widget primary;

  /// Alternativa. Va debajo, para no partir los textos; solo en horizontal,
  /// donde sobra ancho y falta alto, van lado a lado.
  final Widget? secondary;

  /// Por qué no se puede seguir todavía, o qué va a pasar.
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final wide = isShortLandscape(context);
    return ColoredBox(
      color: c.page,
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        minimum: const EdgeInsets.only(bottom: AppSpace.sm),
        child: LayoutBuilder(
          builder: (context, box) => Padding(
            padding: contentGutter(context, box.maxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                AppSpace.sm,
                AppSpace.gutter,
                0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (note != null) ...[
                    note!,
                    const SizedBox(height: AppSpace.sm),
                  ],
                  if (wide && secondary != null)
                    Row(
                      spacing: AppSpace.sm,
                      children: [
                        Expanded(child: secondary!),
                        Expanded(child: primary),
                      ],
                    )
                  else ...[
                    primary,
                    if (secondary != null) ...[
                      const SizedBox(height: AppSpace.xs),
                      secondary!,
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bloque de una pantalla: título, acción opcional y contenido. El aire de
/// arriba es siempre el mismo; el margen lateral lo pone cada hijo.
class Section extends StatelessWidget {
  const Section({
    required this.title,
    required this.children,
    super.key,
    this.count,
    this.trailing,
    this.action,
    this.onAction,
    this.actionLabel,
    this.first = false,
  });

  final String title;

  /// Cantidad junto al título ("Por ordenar 3").
  final int? count;

  /// Dato a la derecha, si no hay acción (el total de un grupo).
  final Widget? trailing;

  /// "Ver todo", "Crear".
  final String? action;
  final VoidCallback? onAction;

  /// Texto completo para el lector ("Ver todos los movimientos").
  final String? actionLabel;

  /// Primer bloque de la pantalla: menos aire arriba.
  final bool first;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: first ? AppSpace.sm : AppSpace.section - AppSpace.sm),
        SectionTitle(
          title,
          count: count,
          trailing: trailing,
          action: action,
          onAction: onAction,
          actionLabel: actionLabel,
        ),
        ...children,
      ],
    );
  }
}

/// Encabezado de sección. Mide lo mismo con acción o sin ella.
class SectionTitle extends StatelessWidget {
  const SectionTitle(
    this.title, {
    super.key,
    this.count,
    this.trailing,
    this.action,
    this.onAction,
    this.actionLabel,
  });

  final String title;
  final int? count;
  final Widget? trailing;
  final String? action;
  final VoidCallback? onAction;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final large = isLargeText(context);
    final heading = Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          text: title,
          children: [
            if (count != null)
              TextSpan(
                text: '  $count',
                style: AppTypography.strong.copyWith(color: c.inkMuted),
              ),
          ],
        ),
        style: AppTypography.heading.copyWith(color: c.ink),
      ),
    );
    final link = action == null
        ? null
        : TextButton(onPressed: onAction, child: Text(action!));
    // "Ver todo" se entiende mirando; al oírlo hace falta decir de qué.
    final button = link == null || actionLabel == null
        ? link
        : Semantics(
            button: true,
            label: actionLabel,
            onTap: onAction,
            excludeSemantics: true,
            child: link,
          );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSize.touch),
      child: Padding(
        // El botón trae su propio aire: su texto queda alineado al margen.
        padding: EdgeInsets.only(
          left: AppSpace.gutter,
          right: button == null ? AppSpace.gutter : AppSpace.xs,
        ),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  ?trailing,
                  if (button != null)
                    Transform.translate(
                      offset: const Offset(-AppSpace.sm, 0),
                      child: button,
                    ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: heading),
                  ?trailing,
                  ?button,
                ],
              ),
      ),
    );
  }
}
