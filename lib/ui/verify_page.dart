import 'package:flutter/material.dart';

import '../core/pdf_verifier.dart';
import '../data/services.dart';
import 'common.dart';

class VerifyPage extends StatefulWidget {
  const VerifyPage({super.key});
  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  String? _name;
  List<SignatureReport>? _reports;
  bool _busy = false;

  Future<void> _pick() async {
    try {
      final f = await pickPdf();
      if (f == null || !mounted) return;
      setState(() {
        _name = f.name;
        _reports = null;
        _busy = true;
      });
      final r = await verifyDocument(f.bytes);
      if (mounted) setState(() => _reports = r);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = _reports;
    return Scaffold(
      appBar: AppBar(title: const Text('Verificar'), actions: const [SettingsButton()]),
      floatingActionButton: reports == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _pick, icon: const Icon(Icons.folder_open), label: const Text('Otro PDF')),
      body: _busy
          ? const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Verificando firmas…'),
              ]),
            )
          : reports == null
              ? EmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'Verifique un documento firmado',
                  text: 'Compruebe quién lo firmó, cuándo, y si fue alterado después.',
                  action: FilledButton.icon(
                      onPressed: _pick,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Elegir PDF')),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: Text(_name ?? '', style: Theme.of(context).textTheme.titleMedium),
                  ),
                  if (reports.isEmpty)
                    const StatusLine(Tone.warning, 'Este PDF no tiene firmas electrónicas.'),
                  for (final r in reports) SignatureCard(r),
                ]),
    );
  }
}

class SignatureCard extends StatelessWidget {
  const SignatureCard(this.report, {super.key});
  final SignatureReport report;
  @override
  Widget build(BuildContext context) {
    final r = report;
    final (tone, title) = switch (r.verdict) {
      Verdict.valid => (Tone.good, 'Firma válida'),
      Verdict.indeterminate => (Tone.warning, 'Íntegra, pero no se pudo confirmar todo'),
      Verdict.invalid => (Tone.bad, 'Firma no válida'),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StatusLine(tone, title, large: true),
          const SizedBox(height: 8),
          InfoRow(r.isDocumentTimestamp ? 'Sellado por' : 'Firmante', r.signer?.commonName),
          InfoRow('Identificación', r.signer?.idNumber),
          InfoRow('Emisor', r.signer?.issuerName),
          InfoRow('Fecha', r.time == null ? null : formatDateTime(r.time!)),
          InfoRow('Algoritmo', r.digest),
          if (r.notes.isNotEmpty) const SizedBox(height: 8),
          for (final n in r.notes)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(n, style: Theme.of(context).textTheme.bodySmall),
            ),
        ]),
      ),
    );
  }
}
