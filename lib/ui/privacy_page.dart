import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Muestra `PRIVACIDAD.md`, el mismo texto que se publica en la web. Sólo
/// entiende lo que ese archivo usa: títulos (`#`, `##`), listas (`-`) y párrafos.
class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});
  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  final _text = rootBundle.loadString('PRIVACIDAD.md');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Política de privacidad')),
        body: SafeArea(
          child: FutureBuilder(
            future: _text,
            builder: (context, s) => SelectionArea(
              child: ListView(padding: const EdgeInsets.all(20), children: [
                for (final line in (s.data ?? '').split('\n'))
                  if (line.isNotEmpty && !line.startsWith('# ')) _line(context, line),
              ]),
            ),
          ),
        ),
      );

  Widget _line(BuildContext context, String line) {
    final t = Theme.of(context).textTheme;
    if (line.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Semantics(header: true, child: Text(line.substring(3), style: t.titleMedium)),
      );
    }
    if (line.startsWith('- ')) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('•  ', style: t.bodyMedium),
          Expanded(child: Text(line.substring(2), style: t.bodyMedium)),
        ]),
      );
    }
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4), child: Text(line, style: t.bodyMedium));
  }
}
