import 'package:firma_movil/data/app_lock.dart';
import 'package:firma_movil/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('la política de privacidad se lee desde Ajustes', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    await t.pumpWidget(FirmaMovilApp(lock: AppLock(authenticate: () async => true)));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Ajustes'));
    await t.pumpAndSettle();
    await t.tap(find.text('Política de privacidad'));
    await t.pumpAndSettle();
    expect(find.text('Lo que se queda en su dispositivo'), findsOneWidget);
    expect(find.textContaining('#'), findsNothing);
    expect(find.textContaining('PENDIENTE'), findsNothing);
  });
}
