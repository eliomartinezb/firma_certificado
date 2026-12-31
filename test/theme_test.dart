import 'dart:io';

import 'package:firma_movil/data/app_lock.dart';
import 'package:firma_movil/data/theme_setting.dart';
import 'package:firma_movil/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recuerda el tema elegido y tolera un archivo dañado', () async {
    final dir = await Directory.systemTemp.createTemp('tema');
    addTearDown(() => dir.delete(recursive: true));
    ThemeSetting setting() => ThemeSetting(folder: () async => dir);

    final first = setting();
    await first.load();
    expect(first.value, ThemeMode.system);
    await first.choose(ThemeMode.dark);

    final second = setting();
    await second.load();
    expect(second.value, ThemeMode.dark);

    await File('${dir.path}/tema.txt').writeAsString('???');
    final third = setting();
    await third.load();
    expect(third.value, ThemeMode.system);
  });

  testWidgets('sigue al sistema hasta que se elige otro tema', (t) async {
    addTearDown(() => themeSetting.value = ThemeMode.system);
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    Brightness shown() => Theme.of(t.element(find.text('Elegir PDF'))).brightness;

    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.pumpWidget(FirmaMovilApp(lock: AppLock(authenticate: () async => true)));
    await t.pumpAndSettle();
    expect(shown(), Brightness.dark);

    await t.tap(find.byTooltip('Ajustes'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(CheckedPopupMenuItem<VoidCallback>, 'Tema claro'));
    await t.pumpAndSettle();
    expect(shown(), Brightness.light);
  });
}
