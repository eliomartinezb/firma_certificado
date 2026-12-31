import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'data/app_lock.dart';
import 'data/crash_reports.dart';
import 'data/services.dart';
import 'data/theme_setting.dart';
import 'ui/certificates_page.dart';
import 'ui/common.dart';
import 'ui/lock_page.dart';
import 'ui/sign_page.dart';
import 'ui/verify_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await crashReports.start();
  // Antes de dibujar, para no mostrar un instante el otro tema.
  await themeSetting.load();
  runApp(const FirmaMovilApp());
}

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
    // Por si la app se cerró a mitad de una selección.
    clearPickedFiles();
    // Antes que MaterialApp, para recibir «atrás» primero.
    WidgetsBinding.instance.addObserver(_lock);
    WidgetsBinding.instance.addPostFrameCallback((_) => _lock.unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lock);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: themeSetting,
        builder: (_, mode, _) => MaterialApp(
          title: 'Puño y Letra',
          debugShowCheckedModeBanner: false,
          locale: const Locale('es'),
          supportedLocales: const [Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(colorScheme: lightColors),
          darkTheme: ThemeData(colorScheme: darkColors),
          themeMode: mode,
          builder: (_, child) => LockGate(lock: _lock, child: child!),
          home: const HomePage(),
        ),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _certificates = 2;
  int? _chosen;
  bool _noCertificates = false;

  /// Sin certificados no se puede firmar, así que se empieza por agregarlos.
  int get _tab => _chosen ?? (_noCertificates ? _certificates : 0);

  @override
  void initState() {
    super.initState();
    _chooseStart();
  }

  Future<void> _chooseStart() async {
    try {
      final empty = (await CertificateStore().list()).isEmpty;
      if (mounted) setState(() => _noCertificates = empty);
    } catch (_) {
      // Se queda en Firmar; Certificados muestra el error al abrirla.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: switch (_tab) {
          0 => const SignPage(),
          1 => const VerifyPage(),
          _ => const CertificatesPage(),
        },
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _chosen = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.draw_outlined), label: 'Firmar'),
            NavigationDestination(icon: Icon(Icons.fact_check_outlined), label: 'Verificar'),
            NavigationDestination(icon: Icon(Icons.badge_outlined), label: 'Certificados'),
          ],
        ),
      );
}
