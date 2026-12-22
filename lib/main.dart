import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/app_lock.dart';
import 'ui/certificates_page.dart';
import 'ui/lock_page.dart';
import 'ui/sign_page.dart';
import 'ui/verify_page.dart';

void main() => runApp(const FirmaMovilApp());

class FirmaMovilApp extends StatefulWidget {
  const FirmaMovilApp({super.key, this.lock});
  final AppLock? lock;
  @override
  State<FirmaMovilApp> createState() => _FirmaMovilAppState();
}

class _FirmaMovilAppState extends State<FirmaMovilApp> {
  late final _lock = widget.lock ?? AppLock();

  @override
  void initState() {
    super.initState();
    // Antes que MaterialApp, para recibir «atrás» primero.
    WidgetsBinding.instance.addObserver(_lock);
    WidgetsBinding.instance.addPostFrameCallback((_) => _lock.unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lock);
    super.dispose();
  }

  ThemeData _theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B5C6B), brightness: b));

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Puño y Letra',
        debugShowCheckedModeBanner: false,
        locale: const Locale('es'),
        supportedLocales: const [Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        builder: (_, child) => LockGate(lock: _lock, child: child!),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: switch (_tab) {
          0 => const SignPage(),
          1 => const VerifyPage(),
          _ => const CertificatesPage(),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.draw_outlined), label: 'Firmar'),
            NavigationDestination(icon: Icon(Icons.fact_check_outlined), label: 'Verificar'),
            NavigationDestination(icon: Icon(Icons.badge_outlined), label: 'Certificados'),
          ],
        ),
      );
}
