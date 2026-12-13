import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:rakit_ui/rakit_ui.dart';

import 'register/register_controller.dart';
import 'services/services.dart';
import 'ui/launch_screen.dart';
import 'ui/register_shell.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

class CoffeeshopApp extends StatefulWidget {
  const CoffeeshopApp({super.key, required this.services});

  final RegisterServices services;

  @override
  State<CoffeeshopApp> createState() => _CoffeeshopAppState();
}

class _CoffeeshopAppState extends State<CoffeeshopApp> {
  late final RegisterController controller = RegisterController(widget.services)
    ..load();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RegisterScope(
      controller: controller,
      child: MaterialApp(
        title: 'Coffeeshop POS',
        debugShowCheckedModeBanner: false,
        locale: const Locale('id'),
        localizationsDelegates: const [
          PaymentLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('id'), Locale('en')],
        theme: buildTheme(),
        // Rakit's roles grow 15% on a tablet read from arm's length. Phones
        // and large text keep 1 so 200% still fits (DESIGN.md, Type).
        builder: (context, child) {
          if (!isTablet(context) || PaymentType.isLarge(context)) return child!;
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(
              extensions: [paymentTheme(typeScale: tabletTypeScale)],
            ),
            child: child!,
          );
        },
        home: const _Home(),
      ),
    );
  }
}

class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    if (!register.loaded) {
      return const Scaffold(body: Center(child: PaymentSpinner()));
    }
    return register.guestStarted ? const RegisterShell() : const LaunchScreen();
  }
}
