import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverToBoxAdapter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:inti/core/money/money.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/busy.dart';
import 'package:inti/core/widgets/money_text.dart';
import 'package:inti/core/widgets/offline_note.dart';
import 'package:inti/core/widgets/ordered_slivers.dart';
import 'package:inti/core/widgets/page_bleed.dart';
import 'package:inti/core/widgets/step_switcher.dart';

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
/// los gestos del sistema) y [footer] queda fijo sobre el teclado. Al abrirse,
/// el lector de pantalla dice el título, se vea o no.
class AppPage extends ConsumerStatefulWidget {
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
    this.offlineNote = true,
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
    this.offlineNote = true,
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

  /// Dice "Sin internet" al pie cuando no hay. Se apaga donde ya lo dice el
  /// marco (las pestañas).
  final bool offlineNote;

  @override
  ConsumerState<AppPage> createState() => _AppPageState();
}

class _AppPageState extends ConsumerState<AppPage> {
  /// Con el teclado abierto, lo mínimo que hay que dejar para el campo, su
  /// pregunta y su mensaje. Con menos, el pie se suelta y baja con el
  /// contenido. Crece con la letra.
  static const double _minField = 130;

  /// El desplazamiento principal de la ruta: así tocar la barra de estado en
  /// iOS sube al inicio.
  ScrollController? _scroll;
  final GlobalKey _titleKey = GlobalKey();
  final GlobalKey _footerKey = GlobalKey();

  /// El título grande ya no se ve: aparece el de la barra.
  bool _collapsed = false;

  /// Debajo del pie sigue habiendo contenido: lo separa una línea.
  bool _more = false;

  /// La última cifra del encabezado, para decir en voz alta cuando cambia.
  final FigureStore _figure = FigureStore();

  /// Cuánto mide el pie, para saber si con el teclado abierto cabe.
  double _footerHeight = AppSize.button + AppSpace.lg;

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

  bool _onMetrics(ScrollMetrics m, int depth) {
    if (depth != 0 || m.axis != Axis.vertical) return false;
    final more = m.extentAfter > AppSpace.xl;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  /// Mide el pie mientras está en su sitio y sin el teclado encima.
  void _measureFooter() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _footerKey.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final height = box.size.height;
      if ((height - _footerHeight).abs() > 1) {
        setState(() => _footerHeight = height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final page = w.grouped ? c.group : c.page;
    final top = w.sky ? c.sky : page;
    // Abierta desde un enlace no tiene nada debajo: la flecha lleva al Inicio.
    final canPop =
        Navigator.of(context).canPop() || GoRouter.maybeOf(context) != null;
    void close() => unawaited(context.close());
    final showBarTitle = _collapsed || (!w.sky && !w.showTitle);

    final safe = MediaQuery.paddingOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final toolbar = math.max(kToolbarHeight, scaler.scale(22) + AppSpace.lg);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final room =
        MediaQuery.sizeOf(context).height -
        keyboard -
        safe.top -
        toolbar -
        _footerHeight;
    final loose =
        w.footer != null &&
        keyboard > 0 &&
        room < _minField * scaler.scale(10) / 10;
    if (w.footer != null && keyboard == 0) _measureFooter();
    final footer = w.footer == null
        ? null
        : KeyedSubtree(
            key: _footerKey,
            child: FooterEdge(line: _more && !loose, child: w.footer!),
          );
    final docked = loose || footer == null
        ? null
        : AboveKeyboard(child: footer);
    final bottomBar = w.offlineNote
        ? withOfflineNote(ref, child: docked)
        : docked;
    // El lector dice cómo se llama la pantalla al abrirla. Si el título grande
    // está a la vista, lo dice él; si no, el de la barra, aunque no se vea.
    final spokenTitle = Cop.spokenIn(w.title) ?? w.title;
    final barNames = showBarTitle || w.sky;

    Widget scrollFor(EdgeInsets gutter) => CustomScrollView(
      primary: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: w.onRefresh == null
          ? null
          : const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverAppBar(
          // Acostado y con el teclado abierto, el alto es del campo.
          pinned: keyboard == 0 || !isShortLandscape(context),
          backgroundColor: top,
          automaticallyImplyLeading: false,
          toolbarHeight: toolbar,
          // En una tableta la barra se alinea con el contenido.
          leadingWidth: kToolbarHeight + gutter.left - safe.left,
          leading: w.bar != null || !(w.modal || canPop)
              ? null
              : Padding(
                  padding: EdgeInsets.only(left: gutter.left - safe.left),
                  child: w.modal
                      ? CloseButton(onPressed: close)
                      : BackButton(onPressed: close),
                ),
          titleSpacing: w.bar != null ? 0 : (canPop ? 0 : AppSpace.gutter),
          centerTitle: w.bar == null && context.isApple,
          title: w.bar != null
              ? Padding(
                  padding: EdgeInsets.only(
                    left: gutter.left - safe.left,
                    right: gutter.right - safe.right,
                  ),
                  child: w.bar,
                )
              : Semantics(
                  namesRoute: barNames ? true : null,
                  header: barNames ? true : null,
                  liveRegion: barNames && StepScope.of(context) ? true : null,
                  label: barNames ? spokenTitle : null,
                  excludeSemantics: true,
                  child: AnimatedOpacity(
                    opacity: showBarTitle ? 1 : 0,
                    duration: AppMotion.of(context, AppMotion.fast),
                    child: Text(w.title, maxLines: 2),
                  ),
                ),
          actions: w.bar != null ? null : w.actions,
          actionsPadding: EdgeInsets.only(
            right: AppSpace.xs + gutter.right - safe.right,
          ),
        ),
        SliverToBoxAdapter(
          key: _titleKey,
          child: ColoredBox(
            color: top,
            child: Padding(
              padding: gutter,
              child: w.sky
                  ? FigureMemory(store: _figure, child: w.header!)
                  : w.showTitle
                  ? _LargeTitle(title: w.title, subtitle: w.subtitle)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
        DecoratedSliver(
          decoration: BoxDecoration(color: page),
          sliver: OrderedSliverGroup(
            slivers: [
              SliverPadding(
                padding: gutter,
                sliver: OrderedSliverGroup(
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
                  height: AppSpace.xl + (bottomBar == null ? safe.bottom : 0),
                ),
              ),
              if (loose) SliverToBoxAdapter(child: footer),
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

    final scroll = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _onMetrics(n.metrics, n.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _onMetrics(n.metrics, n.depth),
        child: LayoutBuilder(
          builder: (context, box) {
            final gutter = contentGutter(context, box.maxWidth);
            return PageBleed(insets: gutter, child: scrollFor(gutter));
          },
        ),
      ),
    );

    return Scaffold(
      backgroundColor: page,
      // Los avisos breves salen encima del pie, nunca sobre su botón.
      bottomNavigationBar: bottomBar,
      // Con el tabulador, el pie va después de todo el contenido: también del
      // que todavía no se ve.
      body: FocusTraversalGroup(
        child: TapToHideKeyboard(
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
                  edgeOffset:
                      MediaQuery.paddingOf(context).top + kToolbarHeight,
                  child: scroll,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Título que nunca parte una palabra ni un monto. Con texto muy grande en una
/// pantalla angosta, "Bancolombia" no cabe en una línea: baja de tamaño lo
/// justo para que quepa, en vez de quedar "Bancolombi / a".
///
/// Un monto dentro del título se oye en pesos.
class TitleText extends StatelessWidget {
  const TitleText(
    this.text, {
    required this.style,
    super.key,
    this.after,
    this.textAlign,
  });

  final String text;
  final TextStyle style;

  /// Lo que sigue al título en la misma línea (una cantidad).
  final InlineSpan? after;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Entre el menos y el signo de pesos se puede cortar: quedaría "−" en un
      // renglón y "$350.000" en el otro.
      final shown = text.replaceAll(r'−$', '−\u2060\$');
      final fit = box.maxWidth / longestWord(context, shown, style);
      final fitted = fit >= 1
          ? style
          : style.copyWith(fontSize: style.fontSize! * fit * 0.98);
      return Text.rich(
        TextSpan(text: shown, children: [?after]),
        style: fitted,
        textAlign: textAlign,
        semanticsLabel: after == null ? Cop.spokenIn(text) : null,
      );
    },
  );
}

/// Cuánto mide la palabra más larga de [text]: menos que eso y se parte.
double longestWord(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.minIntrinsicWidth;
  painter.dispose();
  return math.max(1, width);
}

/// Le dice al pie si debajo sigue habiendo contenido.
class FooterEdge extends InheritedWidget {
  const FooterEdge({required this.line, required super.child, super.key});

  final bool line;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FooterEdge>()?.line ?? false;

  @override
  bool updateShouldNotify(FooterEdge old) => old.line != line;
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
            namesRoute: true,
            liveRegion: StepScope.of(context) ? true : null,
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
                semanticsLabel: Cop.spokenIn(subtitle!),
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
    onTap: hideKeyboard,
    child: child,
  );
}

/// Guarda el teclado del teléfono. Solo suelta un campo de texto: quitarle el
/// foco a la pantalla entera deja sin efecto el tabulador.
void hideKeyboard() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
    focus!.unfocus();
  }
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
/// alcance del pulgar y por encima del teclado. Una línea lo separa cuando el
/// contenido sigue por debajo: sin ella, un renglón cortado parece un error.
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.page,
        border: Border(
          top: FooterEdge.of(context)
              ? BorderSide(color: c.line)
              : BorderSide.none,
        ),
      ),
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
      child: TitleText(
        title,
        after: count == null
            ? null
            : TextSpan(
                text: '  $count',
                style: AppTypography.strong.copyWith(color: c.inkMuted),
              ),
        style: AppTypography.heading.copyWith(color: c.ink),
      ),
    );
    // "Ver todo" se entiende mirando; al oírlo hace falta decir de qué.
    final button = action == null
        ? null
        : TextButton(
            onPressed: onAction,
            child: Text(action!, semanticsLabel: actionLabel),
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
