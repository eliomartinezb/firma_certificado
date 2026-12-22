import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_lock.dart';
import 'common.dart';

/// Oculta [child] mientras la app está bloqueada, sin perder lo que se hacía.
class LockGate extends StatelessWidget {
  const LockGate({super.key, required this.lock, required this.child});
  final AppLock lock;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: lock,
        builder: (context, _) => Stack(fit: StackFit.expand, children: [
          Offstage(
              offstage: lock.hidden,
              child: ExcludeFocus(excluding: lock.locked, child: child)),
          if (lock.hidden) _LockPage(lock: lock),
        ]),
      );
}

class _LockPage extends StatelessWidget {
  const _LockPage({required this.lock});
  final AppLock lock;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    // Sin AppBar, nadie más ajusta los iconos de la barra de estado al tema.
    return AnnotatedRegion(
      value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: brightness,
          statusBarIconBrightness:
              brightness == Brightness.dark ? Brightness.light : Brightness.dark),
      child: Scaffold(
        body: SafeArea(
          child: lock.locked
              ? EmptyState(
                  icon: Icons.lock_outline,
                  title: 'Puño y Letra está bloqueada',
                  text: lock.message ?? 'Confirme que es el dueño de este dispositivo para entrar.',
                  action: FilledButton.icon(
                      onPressed: lock.busy ? null : lock.unlock,
                      icon: const Icon(Icons.lock_open),
                      label: const Text('Desbloquear')))
              : const Center(child: Icon(Icons.draw_outlined, size: 56)),
        ),
      ),
    );
  }
}
