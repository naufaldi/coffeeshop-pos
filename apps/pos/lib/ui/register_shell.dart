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

/// Keep the catalog wide enough for two products beside the ticket.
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
    final title = switch (register.section) {
      RegisterSection.menu => const Text('Coffeeshop', style: PosText.brand),
      RegisterSection.history => const Text('Riwayat'),
      RegisterSection.demo => const Text('Demo'),
    };
    return AdaptiveNavShell(
      title: title,
      // Keep the labeled compact navigation even on the widest tablets.
      breakpoint: double.infinity,
      splitBreakpoint: splitBreakpoint,
      appBarPlacement: AdaptiveNavAppBarPlacement.content,
      compactNavigation: AdaptiveNavCompactNavigation.bar,
      railBreakpoint: railBreakpoint,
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
