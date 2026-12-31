import 'package:firma_movil/core/pkcs12.dart';
import 'package:firma_movil/data/app_lock.dart';
import 'package:firma_movil/data/password_vault.dart';
import 'package:firma_movil/data/services.dart';
import 'package:firma_movil/main.dart';
import 'package:firma_movil/ui/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('bloqueo', () {
    late DateTime now;
    late int prompts;
    late Future<bool> Function() answer;
    late AppLock lock;
    setUp(() {
      now = DateTime(2026);
      prompts = 0;
      answer = () async => true;
      lock = AppLock(
          now: () => now,
          authenticate: () {
            prompts++;
            return answer();
          });
    });

    void leave(WidgetTester t) {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
    }

    void back(WidgetTester t) {
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
    }

    testWidgets('no muestra nada hasta identificarse', (t) async {
      answer = () => throw const LocalAuthException(code: LocalAuthExceptionCode.userCanceled);
      await t.pumpWidget(FirmaMovilApp(lock: lock));
      await t.pump();
      expect(find.text('Elegir PDF'), findsNothing);
      expect(find.text('Puño y Letra está bloqueada'), findsOneWidget);
      expect(prompts, 1);
      expect(await t.binding.handlePopRoute(), isTrue);

      answer = () async => true;
      await t.tap(find.text('Desbloquear'));
      await t.pump();
      expect(find.text('Elegir PDF'), findsOneWidget);
    });

    testWidgets('sin bloqueo de pantalla no se entra', (t) async {
      answer = () => throw const LocalAuthException(code: LocalAuthExceptionCode.noCredentialsSet);
      await t.pumpWidget(FirmaMovilApp(lock: lock));
      await t.pump();
      expect(find.textContaining('no tiene bloqueo de pantalla'), findsOneWidget);
      expect(lock.locked, isTrue);
    });

    testWidgets('se bloquea al volver tarde o con el reloj atrasado, no al volver pronto', (t) async {
      await t.pumpWidget(FirmaMovilApp(lock: lock));
      await t.pump();
      for (final (away, locks) in [
        (const Duration(minutes: 1), false),
        (const Duration(minutes: 3), true),
        (const Duration(hours: -1), true),
      ]) {
        answer = () async => false;
        final before = prompts;
        leave(t);
        expect(lock.hidden, isTrue);
        now = now.add(away);
        back(t);
        await t.pump();
        expect(lock.locked, locks, reason: '$away');
        expect(prompts - before, locks ? 1 : 0);
        answer = () async => true;
        await lock.unlock();
        await t.pump();
      }
    });

    testWidgets('en un computador no se tapa al cambiar de ventana, pero se bloquea', (t) async {
      final lock = AppLock(now: () => now, authenticate: () => answer());
      await t.pumpWidget(FirmaMovilApp(lock: lock));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(lock.hidden, isFalse);
      now = now.add(const Duration(minutes: 6));
      answer = () async => false;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(lock.locked, isTrue);
    }, variant: const TargetPlatformVariant({TargetPlatform.macOS, TargetPlatform.windows}));

    testWidgets('Linux usa polkit, y sin instalar entra sin bloqueo', (t) async {
      const identity = MethodChannel('com.eliomartinezb.punoyletra/identity');
      addTearDown(() => messenger.setMockMethodCallHandler(identity, null));
      String? reply;
      messenger.setMockMethodCallHandler(identity, (_) async => reply);
      final linux = AppLock();
      for (final (r, locked) in [
        ('cancelled', true), ('failed', true), ('noAgent', true), (null, true), ('ok', false),
      ]) {
        reply = r;
        await linux.unlock();
        expect(linux.locked, locked, reason: r);
        if (r == 'noAgent') expect(linux.message, contains('polkit'));
      }
      reply = 'notInstalled';
      await t.pumpWidget(FirmaMovilApp(lock: AppLock()));
      await t.pumpAndSettle();
      expect(find.text('Elegir PDF'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('cancelar no repite el aviso solo', (t) async {
      answer = () async {
        leave(t);
        throw const LocalAuthException(code: LocalAuthExceptionCode.userCanceled);
      };
      await t.pumpWidget(FirmaMovilApp(lock: lock));
      await t.pump();
      back(t);
      await t.pump();
      expect(prompts, 1);
      expect(lock.locked, isTrue);
    });
  });

  group('campo de contraseña', () {
    testWidgets('no se copia, y se borra al salir de la app', (t) async {
      final copied = <Object?>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copied.add(c.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final text = TextEditingController();
      addTearDown(text.dispose);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: PasswordField(controller: text))));
      await t.enterText(find.byType(TextField), 'secreta');
      await t.tap(find.byTooltip('Mostrar contraseña'));
      await t.pump();
      text.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
      await t.pump();
      for (final key in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyX]) {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(key);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
      expect(copied, isEmpty);
      expect(text.text, 'secreta');

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(text.text, 'secreta', reason: 'el aviso biométrico no la borra');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(text.text, isEmpty);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(find.byTooltip('Mostrar contraseña'), findsOneWidget);
    });
  });

  group('contraseña guardada', () {
    const channel = MethodChannel('com.eliomartinezb.punoyletra/password_vault');
    final vault = <String, String>{};
    String? failure;
    setUp(() {
      vault.clear();
      failure = null;
      FlutterSecureStorage.setMockInitialValues({});
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'support') return 'ready';
        if (failure != null && c.method != 'delete') throw PlatformException(code: failure!);
        final id = (c.arguments as Map)['id'] as String;
        switch (c.method) {
          case 'save':
            vault[id] = (c.arguments as Map)['password'] as String;
          case 'delete':
            vault.remove(id);
          case 'read':
            return vault[id];
        }
        return null;
      });
    });

    Future<(CertificateStore, SavedCertificate)> stored() async {
      final store = CertificateStore();
      final p12 = fixture('ana_moderno.p12');
      await store.save(p12, readPkcs12(p12, testPassword).certificate);
      return (store, (await store.list()).single);
    }

    test('sólo se guarda si se pide, y nunca en la lista', () async {
      final (store, c) = await stored();
      expect(c.hasPassword, isFalse);
      expect(vault, isEmpty);
      await store.savePassword(c, 'secreta');
      expect((await store.list()).single.hasPassword, isTrue);
      expect(await store.readPassword(c, 'x'), 'secreta');
      final all = await const FlutterSecureStorage().readAll();
      expect(all.values.join(), isNot(contains('secreta')));
    });

    test('sin almacén de contraseñas (Windows, Linux) el certificado se guarda igual', () async {
      messenger.setMockMethodCallHandler(channel, null);
      expect(await PasswordVault().support(), VaultSupport.unsupported);
      final (store, c) = await stored();
      expect(c.hasPassword, isFalse);
      await store.delete(c);
      expect(await store.list(), isEmpty);
    });

    test('se borra con el certificado, a pedido o al volver a agregarlo', () async {
      final (store, c) = await stored();
      await store.savePassword(c, 'a');
      await store.forgetPassword(c);
      expect(vault, isEmpty);
      expect((await store.list()).single.hasPassword, isFalse);
      await store.savePassword(c, 'a');
      await stored();
      expect(vault, isEmpty);
      await store.savePassword(c, 'a');
      await store.delete(c);
      expect(vault, isEmpty);
    });

    test('si cambió la biometría se olvida; si se cancela, no', () async {
      final (store, c) = await stored();
      await store.savePassword(c, 'a');
      Matcher fails(VaultError e) =>
          throwsA(isA<VaultException>().having((x) => x.error, 'error', e));
      failure = 'cancelled';
      await expectLater(store.readPassword(c, 'x'), fails(VaultError.cancelled));
      expect((await store.list()).single.hasPassword, isTrue);
      failure = 'missing';
      await expectLater(store.readPassword(c, 'x'), fails(VaultError.missing));
      expect((await store.list()).single.hasPassword, isFalse);
      expect(PasswordVault.prompting, isFalse);
    });
  });
}
