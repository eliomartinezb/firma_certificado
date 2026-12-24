import 'package:firma_movil/core/pkcs12.dart';
import 'package:firma_movil/data/app_lock.dart';
import 'package:firma_movil/data/services.dart';
import 'package:firma_movil/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(FirmaMovilApp(lock: AppLock(authenticate: () async => true)));
    await t.pumpAndSettle();
  }

  testWidgets('sin certificados abre en Certificados, y se puede ir a otra pestaña', (t) async {
    await open(t);
    expect(find.text('Agregue su certificado'), findsOneWidget);
    await t.tap(find.text('Firmar'));
    await t.pumpAndSettle();
    expect(find.text('Elegir PDF'), findsOneWidget);
  });

  testWidgets('con un certificado guardado abre en Firmar', (t) async {
    final p12 = fixture('ana_moderno.p12');
    // Fuera del reloj simulado, donde el canal nativo ausente nunca responde.
    await t.runAsync(
        () => CertificateStore().save(p12, readPkcs12(p12, testPassword).certificate));
    await open(t);
    expect(find.text('Elegir PDF'), findsOneWidget);
  });
}
