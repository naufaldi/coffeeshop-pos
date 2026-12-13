import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'demo_screen.dart';
import 'history_screen.dart';
import 'menu_screen.dart';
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

/// Phone: app bar and bottom navigation. Tablet: Rakit's sidebar shell.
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
    if (isWide(context)) {
      return AdaptiveNavShell(
        title: title,
        breakpoint: wideBreakpoint,
        splitBreakpoint: splitBreakpoint,
        // The sidebar runs full height with the brand on top; the bar with
        // the section name and sync status sits over the content only.
        appBarPlacement: AdaptiveNavAppBarPlacement.content,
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
        actions: const [SyncStatusButton()],
        body: body,
      );
    }
    // A phone on its side has little height: the rail moves navigation to
    // the side so the menu keeps the vertical space.
    if (isShort(context)) {
      return Scaffold(
        appBar: AppBar(title: title, actions: const [SyncStatusButton()]),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: register.section.index,
                labelType: NavigationRailLabelType.all,
                onDestinationSelected: (i) =>
                    register.showSection(RegisterSection.values[i]),
                destinations: [
                  for (final (_, label, icon, selected) in _destinations)
                    NavigationRailDestination(
                      icon: Icon(icon),
                      selectedIcon: Icon(selected),
                      label: Text(label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: title, actions: const [SyncStatusButton()]),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: register.section.index,
        onDestinationSelected: (i) =>
            register.showSection(RegisterSection.values[i]),
        destinations: [
          for (final (_, label, icon, selected) in _destinations)
            NavigationDestination(
              icon: Icon(icon),
              selectedIcon: Icon(selected),
              label: label,
            ),
        ],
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
