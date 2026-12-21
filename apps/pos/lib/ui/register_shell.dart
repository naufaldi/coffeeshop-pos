import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'demo_screen.dart';
import 'history_screen.dart';
import 'menu_screen.dart';
import 'sync_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

const _destinations = [
  (
    RegisterSection.menu,
    'Kasir',
    Icons.point_of_sale_outlined,
    Icons.point_of_sale,
  ),
  (
    RegisterSection.history,
    'Riwayat',
    Icons.receipt_long_outlined,
    Icons.receipt_long,
  ),
  (RegisterSection.demo, 'Demo', Icons.tune_outlined, Icons.tune),
];

/// Rakit's shell everywhere: the full-height sidebar on a tablet, a bottom
/// bar on a phone and a rail on a phone held on its side.
class RegisterShell extends StatelessWidget {
  const RegisterShell({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final body = switch (register.section) {
      RegisterSection.menu => const MenuScreen(),
      RegisterSection.history => const HistoryScreen(),
      RegisterSection.demo => const DemoScreen(),
    };
    final title = Text(switch (register.section) {
      // The tablet sidebar already carries the brand.
      RegisterSection.menu => isWide(context) ? 'Kasir' : 'Coffeeshop',
      RegisterSection.history => 'Riwayat',
      RegisterSection.demo => 'Demo',
    });
    return AdaptiveNavShell(
      title: title,
      breakpoint: wideBreakpoint,
      splitBreakpoint: splitBreakpoint,
      // The sidebar runs full height with the brand on top; the bar with
      // the section name and sync status sits over the content only.
      appBarPlacement: AdaptiveNavAppBarPlacement.content,
      compactNavigation: AdaptiveNavCompactNavigation.bar,
      // An upright tablet keeps the bottom bar; only short windows get the
      // rail.
      railBreakpoint: wideBreakpoint,
      sidebarWidth: 248,
      sidebarHeader: const _Brand(),
      selectedId: register.section.name,
      onSelected: (item) =>
          register.showSection(RegisterSection.values.byName(item.id)),
      sections: [
        PaymentNavSection(
          items: [
            for (final (section, label, icon, selected) in _destinations)
              PaymentNavItem(
                id: section.name,
                label: label,
                icon: icon,
                selectedIcon: selected,
              ),
          ],
        ),
      ],
      actions: const [SyncStatus()],
      body: body,
    );
  }
}

/// App-bar connection and queued sales, as Rakit's connection badge. Opens
/// the sync sheet.
class SyncStatus extends StatelessWidget {
  const SyncStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final pending = register.pendingSales.length;
    // On a phone, or at large text, the badge keeps only the essentials so
    // the app bar title still fits; Rakit keeps the full spoken label.
    final compact =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        480;
    if (register.syncIssue != null) {
      void open() => showSyncSheet(context);
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Semantics(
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
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      // Local-only: sales stay on this tablet, so the badge says so and
      // makes no connection or sync claim.
      child: !register.syncEnabled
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

/// The shop's mark at the top of the tablet sidebar.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        theme.space(PaymentSpace.group),
        theme.space(PaymentSpace.block),
        theme.space(PaymentSpace.group),
        theme.space(PaymentSpace.group),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Palette.action,
              borderRadius: theme.controlBorderRadius,
            ),
            child: const Icon(Icons.coffee, color: Palette.onAction),
          ),
          SizedBox(width: theme.space(PaymentSpace.block)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The name never breaks mid-word; at large text it shrinks.
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Coffeeshop', style: PosText.brand),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Kasir · mode tamu', style: type.caption),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
