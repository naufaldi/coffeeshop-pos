import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'demo_screen.dart';
import 'history_screen.dart';
import 'menu_screen.dart';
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
      RegisterSection.menu => 'Coffeeshop',
      RegisterSection.history => 'Riwayat',
      RegisterSection.demo => 'Demo',
    });
    if (isWide(context)) {
      return AdaptiveNavShell(
        title: title,
        breakpoint: wideBreakpoint,
        sidebarWidth: 240,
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
