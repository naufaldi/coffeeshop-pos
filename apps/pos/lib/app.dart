import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:rakit_ui/rakit_ui.dart';

import 'register/register_controller.dart';
import 'services/services.dart';
import 'ui/launch_screen.dart';
import 'ui/register_shell.dart';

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
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF6F4E37));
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
        theme: ThemeData(
          colorScheme: scheme,
          extensions: [
            PaymentTheme.fromColorScheme(scheme).copyWith(radius: 12),
          ],
        ),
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
