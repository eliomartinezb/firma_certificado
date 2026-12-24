import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import '../core/pdf_signer.dart';
import '../data/password_vault.dart';
import '../data/services.dart';
import 'certificates_page.dart';
import 'common.dart';

class SignPage extends StatelessWidget {
  const SignPage({super.key});

  Future<void> _pick(BuildContext context) async {
    try {
      final f = await pickPdf();
      if (f == null || !context.mounted) return;
      await Navigator.push(
          context, MaterialPageRoute<void>(builder: (_) => PlaceStampPage(document: f)));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Firmar'), actions: const [SettingsButton()]),
        body: EmptyState(
          icon: Icons.draw_outlined,
          title: 'Firme un documento PDF',
          text: 'El documento y su certificado se procesan en este dispositivo; no se envían a ningún servidor.',
          action: FilledButton.icon(
              onPressed: () => _pick(context),
              icon: const Icon(Icons.folder_open),
              label: const Text('Elegir PDF')),
        ),
      );
}

/// Muestra el documento y permite elegir la página y el lugar del sello.
class PlaceStampPage extends StatefulWidget {
  const PlaceStampPage({super.key, required this.document});
  final PickedDocument document;
  @override
  State<PlaceStampPage> createState() => _PlaceStampPageState();
}

class _PlaceStampPageState extends State<PlaceStampPage> {
  PdfDocument? _pdf;
  bool _failed = false;
  int _page = 0;
  Offset _position = const Offset(.5, .85);

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final d = await PdfDocument.openData(widget.document.bytes);
      if (!mounted) return d.dispose();
      setState(() {
        _pdf = d;
        _page = d.pages.length - 1; // Lo habitual es firmar al final.
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _pdf?.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final result = await showModalBottomSheet<SignResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SignSheet(
          name: widget.document.name, pdf: widget.document.bytes, page: _page, position: _position),
    );
    if (result == null || !mounted) return;
    await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
            builder: (_) => SignedPage(result: result, originalName: widget.document.name)));
  }

  @override
  Widget build(BuildContext context) {
    final pdf = _pdf;
    return Scaffold(
      appBar: AppBar(title: Text(widget.document.name, overflow: TextOverflow.ellipsis)),
      body: _failed
          ? const EmptyState(
              icon: Icons.error_outline,
              title: 'No se pudo abrir el PDF',
              text: 'Puede estar dañado o protegido con contraseña.')
          : pdf == null
              ? const Center(child: CircularProgressIndicator())
              : SafeArea(
                  child: Column(children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text('Toque o arrastre para ubicar la firma'),
                    ),
                    Expanded(
                        child: Padding(padding: const EdgeInsets.all(12), child: _preview(pdf))),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 16, 12),
                      child: Row(children: [
                        IconButton(
                            tooltip: 'Página anterior',
                            onPressed: _page > 0 ? () => setState(() => _page--) : null,
                            icon: const Icon(Icons.chevron_left)),
                        Text('${_page + 1} de ${pdf.pages.length}'),
                        IconButton(
                            tooltip: 'Página siguiente',
                            onPressed: _page < pdf.pages.length - 1
                                ? () => setState(() => _page++)
                                : null,
                            icon: const Icon(Icons.chevron_right)),
                        const Spacer(),
                        FilledButton(onPressed: _continue, child: const Text('Continuar')),
                      ]),
                    ),
                  ]),
                ),
    );
  }

  Widget _preview(PdfDocument pdf) {
    final page = pdf.pages[_page];
    return Center(
      child: AspectRatio(
        aspectRatio: page.width / page.height,
        child: LayoutBuilder(builder: (context, box) {
          final scale = box.maxWidth / page.width;
          final w = stampSize.width * scale, h = stampSize.height * scale;
          final freeW = box.maxWidth - w, freeH = box.maxHeight - h;
          void moveTo(Offset p) => setState(() => _position = Offset(
              freeW <= 0 ? 0 : ((p.dx - w / 2) / freeW).clamp(0, 1),
              freeH <= 0 ? 0 : ((p.dy - h / 2) / freeH).clamp(0, 1)));
          // La hoja es blanca también en modo oscuro.
          final color = lightColors.primary;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => moveTo(d.localPosition),
            onPanUpdate: (d) => moveTo(d.localPosition),
            child: Stack(children: [
              Positioned.fill(child: PdfPageView(document: pdf, pageNumber: _page + 1)),
              Positioned(
                left: freeW * _position.dx,
                top: freeH * _position.dy,
                width: w,
                height: h,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: .15),
                      border: Border.all(color: color, width: 2)),
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Row(children: [
                        Icon(Icons.qr_code_2, color: color),
                        const SizedBox(width: 4),
                        Text('Su firma', style: TextStyle(color: color)),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          );
        }),
      ),
    );
  }
}

class _SignSheet extends StatefulWidget {
  const _SignSheet({required this.name, required this.pdf, required this.page, required this.position});
  final String name;
  final Uint8List pdf;
  final int page;
  final Offset position;
  @override
  State<_SignSheet> createState() => _SignSheetState();
}

class _SignSheetState extends State<_SignSheet> {
  final _store = CertificateStore();
  final _password = TextEditingController(),
      _reason = TextEditingController(),
      _location = TextEditingController();
  List<SavedCertificate>? _certs;
  SavedCertificate? _selected;
  bool _busy = false, _remember = false, _typing = false;
  String? _error;

  /// Firmar con la contraseña guardada, tras comprobar la biometría.
  bool get _useSaved => !_typing && (_selected?.hasPassword ?? false);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await _store.list();
      if (!mounted) return;
      setState(() {
        _certs = l;
        _selected = l.where((c) => c.id == _selected?.id).firstOrNull ??
            l.where((c) => !c.isExpired).lastOrNull ??
            l.lastOrNull;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _certs = [];
          _error = errorText(e);
        });
      }
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _reason.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _sign() async {
    final cert = _selected;
    if (cert == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final saved = _useSaved;
    try {
      // Se pide en cada firma, aunque se acabe de entrar a la app.
      final password = saved
          ? await _store.readPassword(cert, 'Firmar «${widget.name}» como ${cert.name}')
          : _password.text;
      final r = await signDocument(
        widget.pdf,
        await _store.read(cert),
        password,
        SignRequest(
            page: widget.page,
            position: widget.position,
            reason: _reason.text.trim(),
            location: _location.text.trim()),
      );
      if (!saved && _remember && mounted) await rememberPassword(context, cert, password);
      if (mounted) Navigator.pop(context, r);
    } on VaultException catch (e) {
      final cancelled = e.error == VaultError.cancelled;
      if (!cancelled) await _load();
      if (mounted) {
        setState(() {
          _busy = false;
          _typing = !cancelled;
          _error = cancelled ? null : e.toString();
        });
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
  Widget build(BuildContext context) {
    final certs = _certs;
    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 24, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: certs == null
            ? const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()))
            : certs.isEmpty
                ? EmptyState(
                    icon: Icons.badge_outlined,
                    title: 'Falta su certificado',
                    text: _error ?? 'Agregue el archivo .p12 o .pfx con el que va a firmar.',
                    action: FilledButton(
                        onPressed: () async {
                          if (await addCertificate(context)) await _load();
                        },
                        child: const Text('Agregar certificado')))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
                    Text('Firmar documento', style: Theme.of(context).textTheme.titleLarge),
                    Text(widget.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    DropdownButtonFormField<SavedCertificate>(
                      key: ValueKey(_selected),
                      initialValue: _selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Certificado', border: OutlineInputBorder()),
                      items: [
                        for (final c in certs)
                          DropdownMenuItem(
                              value: c,
                              child: Text('${c.name}${c.isExpired ? ' (caducado)' : ''}',
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: _busy
                          ? null
                          : (c) => setState(() {
                                _selected = c;
                                _typing = false;
                                _remember = false;
                                _error = null;
                                _password.clear();
                              }),
                    ),
                    if (!_useSaved)
                      PasswordField(controller: _password, onSubmitted: _sign, error: _error)
                    else if (_error != null)
                      StatusLine(Tone.bad, _error!),
                    if (!_selected!.hasPassword)
                      RememberPassword(
                          value: _remember,
                          onChanged: _busy ? null : (v) => setState(() => _remember = v)),
                    TextField(
                        controller: _reason,
                        maxLength: 100,
                        decoration: const InputDecoration(
                            labelText: 'Razón (opcional)', border: OutlineInputBorder(), counterText: '')),
                    TextField(
                        controller: _location,
                        maxLength: 60,
                        decoration: const InputDecoration(
                            labelText: 'Lugar (opcional)', border: OutlineInputBorder(), counterText: '')),
                    FilledButton(
                        onPressed: _busy ? null : _sign,
                        child: Text(_busy
                            ? 'Firmando…'
                            : _useSaved
                                ? 'Firmar con $biometricName'
                                : 'Firmar')),
                    if (_useSaved)
                      TextButton(
                          onPressed: _busy ? null : () => setState(() => _typing = true),
                          child: const Text('Escribir la contraseña')),
                  ]),
      ),
    );
  }
}

class SignedPage extends StatelessWidget {
  const SignedPage({super.key, required this.result, required this.originalName});
  final SignResult result;
  final String originalName;

  String get _fileName =>
      '${originalName.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')}-firmado.pdf';

  /// En un computador se elige dónde guardar; Linux ni siquiera puede compartir.
  Future<void> _save(BuildContext context) async {
    try {
      final saved = await FilePicker.saveFile(
          fileName: _fileName, bytes: result.pdf, mimeType: 'application/pdf');
      if (saved != null && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('El documento se guardó.')));
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      final dir = await (await getTemporaryDirectory()).createTemp('firma');
      final file = File('${dir.path}/$_fileName');
      await file.writeAsBytes(result.pdf, flush: true);
      await SharePlus.instance.share(ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')], sharePositionOrigin: origin));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final leave = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('¿Salir?'),
              content: const Text('Si no guardó o compartió el documento firmado, se perderá.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false), child: const Text('Quedarme')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true), child: const Text('Salir')),
              ],
            ),
          );
          if (leave == true && context.mounted) Navigator.pop(context);
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('Documento firmado')),
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [
                  const StatusLine(Tone.good, 'La firma se aplicó y se comprobó.'),
                  if (!result.revocationChecked)
                    const StatusLine(Tone.warning,
                        'No se pudo consultar si su certificado está revocado.'),
                ]),
              ),
              Expanded(child: PdfViewer.data(result.pdf,
                  sourceName: _fileName,
                  params: PdfViewerParams(
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest))),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: Builder(
                    builder: (context) => FilledButton.icon(
                        onPressed: () => isDesktop ? _save(context) : _share(context),
                        icon: Icon(isDesktop ? Icons.save_alt : Icons.ios_share),
                        label: Text(isDesktop ? 'Guardar' : 'Guardar o compartir')),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}
