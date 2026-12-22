import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Tema elegido por el usuario; mientras no elija, el del sistema.
class ThemeSetting extends ValueNotifier<ThemeMode> {
  ThemeSetting({Future<Directory> Function()? folder})
      : _folder = folder ?? getApplicationSupportDirectory,
        super(ThemeMode.system);

  final Future<Directory> Function() _folder;

  Future<File> _file() async => File('${(await _folder()).path}/tema.txt');

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) value = ThemeMode.values.byName((await f.readAsString()).trim());
    } catch (_) {
      // Sin una preferencia legible se sigue al sistema.
    }
  }

  Future<void> choose(ThemeMode mode) async {
    value = mode;
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(mode.name, flush: true);
    } catch (_) {
      // El tema cambia igual; sólo no se recordará.
    }
  }
}

final themeSetting = ThemeSetting();
