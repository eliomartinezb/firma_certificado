import 'package:firma_movil/data/crash_reports.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements CrashBackend {
  @override
  bool enabled = false;
  final calls = <String>[];
  @override
  Future<void> setEnabled(bool value) async {
    enabled = value;
    calls.add('enabled $value');
  }

  @override
  Future<void> deletePending() async => calls.add('delete');
  @override
  Future<void> record(String type, StackTrace? stack, {required bool fatal}) async =>
      calls.add('record $type $fatal');
}

void main() {
  test('sólo informa con permiso, y nunca el mensaje', () async {
    final fake = _Fake();
    final reports = CrashReports()..attach(fake);
    const error = FormatException('contrato de Ana.pdf');

    reports.record(error, StackTrace.current);
    expect(fake.calls, isEmpty);

    await reports.choose(true);
    expect(fake.calls, ['delete', 'enabled true'], reason: 'lo anterior al permiso se borra');
    fake.calls.clear();

    reports.record(error, StackTrace.current, fatal: true);
    expect(fake.calls, ['record FormatException true']);
    fake.calls.clear();

    await reports.choose(false);
    expect(fake.calls, ['enabled false', 'delete']);
    fake.calls.clear();
    reports.record(error, StackTrace.current);
    expect(fake.calls, isEmpty);
  });

  test('sin Firebase no está disponible y no falla', () async {
    final reports = CrashReports();
    await reports.choose(true);
    reports.record(StateError('x'), null);
    expect(reports.available, isFalse);
    expect(reports.value, isFalse);
  });
}
