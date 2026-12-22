import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/pdf_signer.dart';
import '../core/pkcs12.dart';
import '../data/password_vault.dart';

String formatDate(DateTime d) => DateFormat('dd/MM/yyyy').format(d.toLocal());
String formatDateTime(DateTime d) => DateFormat('dd/MM/yyyy HH:mm').format(d.toLocal());

/// Mensaje para el usuario; los errores inesperados no muestran detalles técnicos.
String errorText(Object e) => switch (e) {
      SigningError() || WrongPassword() || InvalidCertificateFile() || VaultException() => e.toString(),
      // En Linux el llavero es un programa aparte, que puede faltar o estar cerrado.
      PlatformException() when defaultTargetPlatform == TargetPlatform.linux =>
        'No se pudo usar el llavero del sistema. Compruebe que GNOME Keyring o KWallet esté '
            'instalado y desbloqueado.',
      _ => 'Ocurrió un error inesperado. Inténtelo de nuevo.',
    };

void showError(BuildContext context, Object e) {
  debugPrint('Error: ${e.runtimeType}');
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(errorText(e))));
}

class PickedDocument {
  PickedDocument(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

Future<PickedDocument?> pickPdf() async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
  return f == null ? null : PickedDocument(f.name, await f.readAsBytes());
}

/// Android no reconoce bien el tipo .p12, así que se permite cualquier archivo
/// y se valida el contenido al abrirlo.
Future<PickedDocument?> pickCertificate() async {
  final f = await FilePicker.pickFile();
  return f == null ? null : PickedDocument(f.name, await f.readAsBytes());
}

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, this.onSubmitted, this.error});
  final TextEditingController controller;
  final VoidCallback? onSubmitted;
  final String? error;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: _hidden,
        autocorrect: false,
        enableSuggestions: false,
        onSubmitted: (_) => widget.onSubmitted?.call(),
        decoration: InputDecoration(
          labelText: 'Contraseña del certificado',
          errorText: widget.error,
          errorMaxLines: 4,
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            tooltip: _hidden ? 'Mostrar contraseña' : 'Ocultar contraseña',
            icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
      );
}

String get biometricName =>
    switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'Face ID o Touch ID',
      TargetPlatform.macOS => 'Touch ID',
      _ => 'huella o rostro',
    };

bool get isDesktop => switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };

/// Casilla para guardar la contraseña; explica a qué se expone el usuario.
class RememberPassword extends StatefulWidget {
  const RememberPassword({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  State<RememberPassword> createState() => _RememberPasswordState();
}

class _RememberPasswordState extends State<RememberPassword> {
  late final _support = PasswordVault().support();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _support,
        builder: (context, s) => switch (s.data) {
          VaultSupport.ready => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: widget.value,
              onChanged: widget.onChanged == null ? null : (v) => widget.onChanged!(v ?? false),
              title: const Text('Guardar la contraseña en este dispositivo'),
              subtitle: Text(widget.value
                  ? 'Cualquier persona con su cara o huella registrada en este dispositivo '
                      'podrá firmar por usted, y esas firmas tienen valor legal.'
                  : 'Para firmar con $biometricName sin volver a escribirla.'),
            ),
          VaultSupport.notEnrolled => Text(
              'Para no escribir la contraseña cada vez, active $biometricName en los '
              'ajustes del dispositivo.',
              style: Theme.of(context).textTheme.bodySmall),
          _ => const SizedBox.shrink(),
        },
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.text, this.action});
  final IconData icon;
  final String title, text;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(children: [
            Icon(icon, size: 56, color: t.colorScheme.primary),
            const SizedBox(height: 20),
            Text(title, style: t.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(text,
                textAlign: TextAlign.center,
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ]),
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key});
  final String label;
  final String? value;
  @override
  Widget build(BuildContext context) {
    if (value == null || value!.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 96,
            child: Text(label,
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant))),
        Expanded(child: Text(value!, style: t.textTheme.bodyMedium)),
      ]),
    );
  }
}

enum Tone { good, warning, bad }

/// Color, icono y texto juntos: el estado no depende sólo del color.
class StatusLine extends StatelessWidget {
  const StatusLine(this.tone, this.text, {super.key, this.large = false});
  final Tone tone;
  final String text;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final (icon, color) = switch (tone) {
      Tone.good => (Icons.check_circle, dark ? const Color(0xFF7BD88F) : const Color(0xFF1B7F3B)),
      Tone.warning => (Icons.error, dark ? const Color(0xFFFFC56B) : const Color(0xFF9A5B00)),
      Tone.bad => (Icons.cancel, t.colorScheme.error),
    };
    final style = large
        ? t.textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w600)
        : t.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: large ? 24 : 18),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: style)),
      ]),
    );
  }
}
