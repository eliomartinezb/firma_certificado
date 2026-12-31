import 'package:flutter/material.dart';

import '../core/revocation.dart';
import '../core/x509.dart';
import '../data/password_vault.dart';
import '../data/services.dart';
import 'common.dart';

final _store = CertificateStore();

/// Pide un archivo y su contraseña, y lo guarda. Devuelve true si se agregó.
Future<bool> addCertificate(BuildContext context) async {
  try {
    final file = await pickCertificate();
    if (file == null || !context.mounted) return false;
    final opened = await askPassword(context, file.name, (p) => openCertificate(file.bytes, p));
    if (opened == null) return false;
    final saved = await _store.save(file.bytes, opened.identity.certificate);
    if (opened.remember && context.mounted) {
      await rememberPassword(context, saved, opened.password);
    }
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// Guarda la contraseña. Si no se puede, avisa y todo lo demás sigue igual.
Future<void> rememberPassword(BuildContext context, SavedCertificate c, String password) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await _store.savePassword(c, password);
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('La contraseña no se guardó.')));
  }
}

typedef OpenedCertificate = ({PublicIdentity identity, String password, bool remember});

Future<OpenedCertificate?> askPassword(BuildContext context, String name,
        Future<PublicIdentity> Function(String) open) =>
    showDialog<OpenedCertificate>(
        context: context, builder: (_) => _PasswordDialog(name: name, open: open));

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.name, required this.open});
  final String name;
  final Future<PublicIdentity> Function(String) open;
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false, _remember = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await widget.open(_password.text);
      if (mounted) {
        Navigator.pop(
            context, (identity: id, password: _password.text, remember: _remember));
      }
    } catch (e, s) {
      reportUnexpected(e, s);
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Abrir certificado'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.name),
          const SizedBox(height: 16),
          PasswordField(controller: _password, onSubmitted: _submit, error: _error),
          const SizedBox(height: 8),
          RememberPassword(
              value: _remember, onChanged: _busy ? null : (v) => setState(() => _remember = v)),
        ]),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Abriendo…' : 'Abrir')),
        ],
      );
}

class CertificatesPage extends StatefulWidget {
  const CertificatesPage({super.key});
  @override
  State<CertificatesPage> createState() => _CertificatesPageState();
}

class _CertificatesPageState extends State<CertificatesPage> {
  List<SavedCertificate>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await _store.list();
      if (mounted) setState(() => _items = l);
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = []);
      showError(context, e);
    }
  }

  Future<void> _add() async {
    if (await addCertificate(context)) await _load();
  }

  Future<void> _validate(SavedCertificate c) async {
    PublicIdentity? id;
    if (c.hasPassword) {
      try {
        final p = await _store.readPassword(c, 'Revisar el certificado de ${c.name}');
        id = await openCertificate(await _store.read(c), p);
      } on VaultException catch (e) {
        if (e.error == VaultError.cancelled || !mounted) return;
        showError(context, e);
      } catch (e) {
        if (mounted) showError(context, e);
        return;
      }
    }
    if (!mounted) return;
    if (id == null) {
      final opened = await askPassword(
          context, c.name, (p) async => openCertificate(await _store.read(c), p));
      if (opened == null) return _load();
      id = opened.identity;
      if (opened.remember && mounted) await rememberPassword(context, c, opened.password);
      await _load();
    }
    if (!mounted) return;
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => CertificateDetailPage(identity: id!)));
  }

  Future<void> _forget(SavedCertificate c) async {
    try {
      await _store.forgetPassword(c);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Se borró la contraseña guardada.')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
    await _load();
  }

  Future<void> _delete(SavedCertificate c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Quitar certificado?'),
        content: Text('Se quitará el certificado de ${c.name} de este dispositivo. '
            'Conserve su archivo original para poder agregarlo de nuevo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Quitar')),
        ],
      ),
    );
    if (ok != true) return;
    await _store.delete(c);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Certificados'), actions: const [SettingsButton()]),
      floatingActionButton: items == null || items.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _add, icon: const Icon(Icons.add), label: const Text('Agregar')),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? EmptyState(
                  icon: Icons.badge_outlined,
                  title: 'Agregue su certificado',
                  text: 'Use el archivo .p12 o .pfx de su entidad de certificación. '
                      'Se guarda cifrado en este dispositivo.',
                  action: FilledButton.icon(
                      onPressed: _add, icon: const Icon(Icons.add), label: const Text('Agregar certificado')),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                  for (final c in items)
                    Card(
                      child: ListTile(
                        title: Text(c.name),
                        subtitle: Text('${c.issuer}\n'
                            '${c.isExpired ? 'Caducó' : 'Válido hasta'} el ${formatDate(c.notAfter)}'
                            '${c.hasPassword ? '\nContraseña guardada' : ''}'),
                        isThreeLine: true,
                        onTap: () => _validate(c),
                        trailing: PopupMenuButton<VoidCallback>(
                          tooltip: 'Opciones',
                          onSelected: (action) => action(),
                          itemBuilder: (_) => [
                            if (c.hasPassword)
                              PopupMenuItem(
                                  value: () => _forget(c),
                                  child: const Text('Borrar contraseña guardada')),
                            PopupMenuItem(
                                value: () => _delete(c), child: const Text('Quitar certificado')),
                          ],
                        ),
                      ),
                    ),
                ]),
    );
  }
}

class CertificateDetailPage extends StatefulWidget {
  const CertificateDetailPage({super.key, required this.identity});
  final PublicIdentity identity;
  @override
  State<CertificateDetailPage> createState() => _CertificateDetailPageState();
}

class _CertificateDetailPageState extends State<CertificateDetailPage> {
  late final _report = validateCertificate(widget.identity);

  @override
  Widget build(BuildContext context) {
    final c = widget.identity.certificate;
    return Scaffold(
      appBar: AppBar(title: const Text('Validar certificado')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(c.commonName, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        InfoRow('Identificación', c.idNumber),
        InfoRow('Organización', c.organization),
        InfoRow('Emisor', c.issuerName),
        InfoRow('Desde', formatDateTime(c.notBefore)),
        InfoRow('Hasta', formatDateTime(c.notAfter)),
        InfoRow('Serie', c.serial.toRadixString(16).toUpperCase()),
        const Divider(height: 32),
        FutureBuilder(
          future: _report,
          builder: (context, s) {
            if (s.hasError) return StatusLine(Tone.bad, errorText(s.error!));
            final r = s.data;
            if (r == null) {
              return const Row(children: [
                SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 12),
                Text('Consultando al emisor…'),
              ]);
            }
            final valid = c.isValidAt(DateTime.now().toUtc());
            return Column(children: [
              valid
                  ? const StatusLine(Tone.good, 'Está dentro de su período de validez.')
                  : const StatusLine(Tone.bad, 'Está fuera de su período de validez.'),
              r.chain.trust == Trust.trusted
                  ? const StatusLine(Tone.good, 'Lo emitió una entidad de confianza.')
                  : const StatusLine(Tone.warning,
                      'El emisor no está en la lista de entidades de confianza de la app.'),
              switch (r.revocation.status) {
                Revocation.good =>
                  StatusLine(Tone.good, 'No está revocado (${r.revocation.source}).'),
                Revocation.revoked => StatusLine(Tone.bad,
                    'Fue revocado${r.revocation.revokedAt == null ? '' : ' el ${formatDate(r.revocation.revokedAt!)}'}.'),
                Revocation.unknown => const StatusLine(
                    Tone.warning, 'No se pudo consultar si fue revocado.'),
              },
            ]);
          },
        ),
      ]),
    );
  }
}
