import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'demo_screen.dart';
import 'history_screen.dart';
import 'menu_screen.dart';
import 'sync_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

const _primaryDestinations = [
  (
    RegisterSection.menu,
    'Kasir',
    Icons.grid_view_outlined,
    Icons.grid_view_rounded,
  ),
  (
    RegisterSection.history,
    'Riwayat',
    Icons.receipt_long_outlined,
    Icons.receipt_long,
  ),
];

const _bottomDestination = (
  RegisterSection.demo,
  'Demo',
  Icons.tune_outlined,
  Icons.tune,
);

const _allDestinations = [..._primaryDestinations, _bottomDestination];

/// Register shell: full-height dark icon rail on wide/short-landscape windows,
/// white bottom navigation bar on portrait phones, and a top bar with search,
/// sync status and operator badge.
///
/// Uses a persistent body [GlobalKey] so scroll position and widget state
/// survive crossing between the rail and bottom bar on rotation.
///
/// Composed directly from public Rakit primitives because `AdaptiveNavShell`
/// does not support a dark rail theme, a top brand mark, a bottom-pinned
/// destination slot, a left active indicator, or a full-height rail beside a
/// content-column header (see `docs/rakit-gaps.md`).
class RegisterShell extends StatefulWidget {
  const RegisterShell({super.key});

  @override
  State<RegisterShell> createState() => _RegisterShellState();
}

class _RegisterShellState extends State<RegisterShell> {
  final _bodyKey = GlobalKey();
  final _searchKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final rail = size.width >= railBreakpoint || size.height < 480;
    final railWidth = size.width >= 1100 ? 76.0 : 64.0;

    final body = KeyedSubtree(
      key: _bodyKey,
      child: switch (register.section) {
        RegisterSection.menu => const MenuScreen(),
        RegisterSection.history => const HistoryScreen(),
        RegisterSection.demo => const DemoScreen(),
      },
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(section: register.section, searchKey: _searchKey),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: body,
          ),
        ),
      ],
    );

    return Scaffold(
      body: rail
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DarkNavRail(
                  width: railWidth,
                  selected: register.section,
                  onSelected: register.showSection,
                ),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: !rtl,
                    removeRight: rtl,
                    child: content,
                  ),
                ),
              ],
            )
          : content,
      bottomNavigationBar: rail
          ? null
          : _BottomNavBar(
              selected: register.section,
              onSelected: register.showSection,
            ),
    );
  }
}

class _DarkNavRail extends StatelessWidget {
  const _DarkNavRail({
    required this.width,
    required this.selected,
    required this.onSelected,
  });

  final double width;
  final RegisterSection selected;
  final ValueChanged<RegisterSection> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = PaymentLocalizations.of(context);
    final theme = PaymentTheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final topInset = MediaQuery.paddingOf(context).top;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.navigation,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (topInset > 0)
            ColoredBox(
              color: theme.canvas,
              child: SizedBox(width: width, height: topInset),
            ),
          Expanded(
            child: Material(
              color: Palette.rail,
              child: SafeArea(
                top: false,
                right: rtl,
                left: !rtl,
                child: SizedBox(
                  width: width,
                  child: FocusTraversalGroup(
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: IntrinsicHeight(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Column(
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(
                                      top: 4,
                                      bottom: 24,
                                    ),
                                    child: ExcludeSemantics(
                                      child: Icon(
                                        Icons.coffee_outlined,
                                        color: Palette.railLogo,
                                        size: 30,
                                      ),
                                    ),
                                  ),
                                  for (final (section, label, icon, activeIcon)
                                      in _primaryDestinations) ...[
                                    _RailDestination(
                                      key: Key('nav-${section.name}'),
                                      label: label,
                                      icon: selected == section
                                          ? activeIcon
                                          : icon,
                                      selected: selected == section,
                                      onTap: () => onSelected(section),
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  const Spacer(),
                                  _RailDestination(
                                    key: Key(
                                      'nav-${_bottomDestination.$1.name}',
                                    ),
                                    label: _bottomDestination.$2,
                                    icon: selected == _bottomDestination.$1
                                        ? _bottomDestination.$4
                                        : _bottomDestination.$3,
                                    selected: selected == _bottomDestination.$1,
                                    onTap: () =>
                                        onSelected(_bottomDestination.$1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailDestination extends StatefulWidget {
  const _RailDestination({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_RailDestination> createState() => _RailDestinationState();
}

class _RailDestinationState extends State<_RailDestination> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.selected)
            const PositionedDirectional(
              start: 0,
              top: 6,
              bottom: 6,
              width: 4,
              child: DecoratedBox(
                key: ValueKey('rail-active-indicator'),
                decoration: BoxDecoration(
                  color: Palette.railIconActive,
                  borderRadius: BorderRadiusDirectional.horizontal(
                    end: Radius.circular(6),
                  ),
                ),
              ),
            ),
          Semantics(
            selected: widget.selected,
            button: true,
            label: widget.label,
            onTap: widget.onTap,
            excludeSemantics: true,
            child: Tooltip(
              message: widget.label,
              child: PaymentPressScale(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: widget.onTap,
                    onFocusChange: (focused) {
                      if (_focused != focused) {
                        setState(() => _focused = focused);
                      }
                    },
                    borderRadius: theme.controlBorderRadius,
                    focusColor: Palette.railIconActive.withValues(alpha: 0.16),
                    hoverColor: Palette.railIconActive.withValues(alpha: 0.08),
                    splashColor: Palette.railIconActive.withValues(alpha: 0.14),
                    highlightColor: Palette.railIconActive.withValues(
                      alpha: 0.08,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: theme.controlBorderRadius,
                        border: _focused
                            ? Border.all(
                                color: Palette.railIconActive,
                                width: 2,
                              )
                            : null,
                      ),
                      child: SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: Icon(
                            widget.icon,
                            size: 22,
                            color: widget.selected
                                ? Palette.railIconActive
                                : Palette.railIcon,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomNavBar extends StatelessWidget {
  const _BottomNavBar({required this.selected, required this.onSelected});

  final RegisterSection selected;
  final ValueChanged<RegisterSection> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final l10n = PaymentLocalizations.of(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.navigation,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.surface,
          border: Border(top: BorderSide(color: theme.outline)),
        ),
        child: SafeArea(
          top: false,
          child: FocusTraversalGroup(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: theme.space(PaymentSpace.inline),
                vertical: theme.space(PaymentSpace.inline),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (section, label, icon, activeIcon)
                      in _allDestinations)
                    Expanded(
                      child: _BottomNavDestination(
                        key: Key('nav-${section.name}'),
                        label: label,
                        icon: selected == section ? activeIcon : icon,
                        selected: selected == section,
                        onTap: () => onSelected(section),
                        type: type,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomNavDestination extends StatelessWidget {
  const _BottomNavDestination({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.type,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final PaymentType type;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    final foreground = selected ? theme.accent : theme.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: PaymentPressScale(
        child: Material(
          type: MaterialType.transparency,
          borderRadius: theme.controlBorderRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: theme.space(PaymentSpace.inline),
                  vertical: theme.space(PaymentSpace.inline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 32,
                      decoration: BoxDecoration(
                        color: selected
                            ? Palette.actionTint
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Center(
                        child: Icon(icon, size: 22, color: foreground),
                      ),
                    ),
                    SizedBox(height: theme.space(PaymentSpace.inline)),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.6),
                      style: (selected ? type.heading : type.label).copyWith(
                        fontSize: 13,
                        height: 18 / 13,
                        color: foreground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.section, required this.searchKey});

  final RegisterSection section;
  final GlobalKey searchKey;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final large = PaymentType.isLarge(context);
    final tablet = isTablet(context);
    final short = isShort(context);
    final hPad = theme.space(
      tablet && !short ? PaymentSpace.section : PaymentSpace.group,
    );
    final vPad = theme.space(PaymentSpace.related);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.canvas,
        border: Border(bottom: BorderSide(color: theme.outline)),
      ),
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final showOperatorAvatar = width >= 600 && !large;
            final showOperatorDetails = width >= 820 && !large;
            final stackTopBar = large && width < 480;
            final primary = section == RegisterSection.menu
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: KeyedSubtree(
                      key: searchKey,
                      child: Theme(
                        data: searchFieldTheme(context),
                        child: PaymentTextField.search(
                          key: const Key('menu-search'),
                          query: register.searchQuery,
                          onChanged: register.setSearchQuery,
                          label: 'Cari menu',
                          hiddenElements: const {PaymentFieldPart.label},
                        ),
                      ),
                    ),
                  )
                : Text(
                    section == RegisterSection.history ? 'Riwayat' : 'Demo',
                    style: PosText.panelTitle(tablet: armsLength(context)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  );
            return ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: tablet && !short ? 68 : 60,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
                child: stackTopBar
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: SyncStatus(edgePadding: false),
                          ),
                          SizedBox(height: theme.space(PaymentSpace.related)),
                          primary,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: primary,
                            ),
                          ),
                          SizedBox(width: theme.space(PaymentSpace.block)),
                          const SyncStatus(edgePadding: false),
                          if (showOperatorAvatar) ...[
                            SizedBox(width: theme.space(PaymentSpace.block)),
                            _OperatorBadge(showDetails: showOperatorDetails),
                          ],
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _OperatorBadge extends StatelessWidget {
  const _OperatorBadge({required this.showDetails});

  final bool showDetails;

  @override
  Widget build(BuildContext context) {
    final type = PaymentType.of(context);
    final theme = PaymentTheme.of(context);
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Palette.actionTint,
              borderRadius: theme.controlBorderRadius,
            ),
            alignment: Alignment.center,
            child: Text(
              'KT',
              style: type.caption.copyWith(
                color: Palette.onActionTint,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (showDetails) ...[
            SizedBox(width: theme.space(PaymentSpace.block)),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kasir tamu',
                  style: type.label.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    height: 18 / 14,
                  ),
                ),
                Text(
                  'Coffeeshop',
                  style: type.caption.copyWith(fontSize: 12, height: 16 / 12),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Top-bar connection and queued sales, as Rakit's connection badge. Opens
/// the sync sheet.
class SyncStatus extends StatelessWidget {
  const SyncStatus({super.key, this.edgePadding = true});

  final bool edgePadding;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final pending = register.pendingSales.length;
    // On a phone, or at large text, the badge keeps only the essentials so
    // the search bar still fits; Rakit keeps the full spoken label.
    final compact =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        560;
    Widget wrap(Widget child) => edgePadding
        ? Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: child,
          )
        : child;
    if (register.syncIssue != null) {
      void open() => showSyncSheet(context);
      return wrap(
        Semantics(
          button: true,
          label: 'Sinkronisasi berhenti',
          excludeSemantics: true,
          onTap: open,
          child: PaymentSyncBadge(
            PaymentSyncState.needsAttention,
            key: const Key('sync-status'),
            label: compact ? 'Berhenti' : 'Sinkronisasi berhenti',
            onPressed: open,
          ),
        ),
      );
    }
    final short = !compact
        ? null
        : switch ((register.online, register.syncing)) {
            (_, true) => 'Sinkron…',
            (false, _) => pending == 0 ? 'Offline' : 'Offline · $pending',
            (true, false) => pending == 0 ? 'Online' : '$pending tertunda',
          };
    return wrap(
      // Local-only: sales stay on this tablet, so the badge says so and
      // makes no connection or sync claim.
      !register.syncEnabled
          ? PaymentSyncBadge(
              PaymentSyncState.savedOnDevice,
              key: const Key('sync-status'),
              label: compact ? 'Di perangkat' : null,
              onPressed: () => showSyncSheet(context),
            )
          : PaymentSyncBadge.connection(
              key: const Key('sync-status'),
              online: register.online,
              pending: pending,
              syncing: register.syncing,
              label: short,
              onPressed: () => showSyncSheet(context),
            ),
    );
  }
}
