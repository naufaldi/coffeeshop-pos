import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:rakit_ui/rakit_ui.dart';

import 'register/register_controller.dart';
import 'services/services.dart';
import 'ui/launch_screen.dart';
import 'ui/register_shell.dart';
import 'ui/theme.dart';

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
    if (register.startup == RegisterStartup.failed) {
      final theme = PaymentTheme.of(context);
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PaymentBanner(
                      tone: StatusTone.danger,
                      announce: true,
                      title: 'Kasir belum bisa dibuka',
                      message:
                          'Menu atau riwayat penjualan belum bisa dimuat. '
                          'Coba lagi tanpa menghapus data.',
                    ),
                    SizedBox(height: theme.space(PaymentSpace.group)),
                    PaymentButton(
                      label: 'Coba lagi',
                      size: PaymentSize.large,
                      onPressed: register.load,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (register.startup != RegisterStartup.ready) {
      return const Scaffold(body: Center(child: PaymentSpinner()));
    }
    return register.guestStarted ? const RegisterShell() : const LaunchScreen();
  }
}
