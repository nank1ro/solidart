@TestOn('vm')
library;

import 'dart:convert';
import 'dart:developer' as dev;

import 'package:solidart/solidart.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

class _SameTextKey {
  String toJson() => 'same';
}

class _User {
  _User(this.id);

  final int id;

  @override
  String toString() => 'User';
}

/// Connects to this isolate's VM service and enables DevTools events.
///
/// Returns null and skips the test when the VM service is unavailable, as in
/// `flutter test` without `--coverage` or `--enable-vmservice`.
Future<VmService?> _connect() async {
  final info = await dev.Service.controlWebServer(
    enable: true,
    silenceOutput: true,
  );
  final uri = info.serverWebSocketUri;
  if (uri == null) {
    markTestSkipped('The VM service is unavailable.');
    return null;
  }
  final service = await vmServiceConnectUri(uri.toString());
  addTearDown(service.dispose);
  await service.streamListen(EventStreams.kExtension);

  final wasEnabled = SolidartConfig.devToolsEnabled;
  SolidartConfig.devToolsEnabled = true;
  addTearDown(() => SolidartConfig.devToolsEnabled = wasEnabled);
  return service;
}

/// The data of the next update event of the signal named [name].
Future<Map<String, dynamic>> _nextUpdate(VmService service, String name) {
  return service.onExtensionEvent
      .firstWhere(
        (event) =>
            event.extensionKind == 'ext.solidart.signal.updated' &&
            event.extensionData?.data['name'] == name,
      )
      .then((event) => event.extensionData!.data);
}

void main() {
  for (final (keyText, firstKey, secondKey) in [
    ('[1]', [1], [1]),
    ('"same"', _SameTextKey(), _SameTextKey()),
    ('"User"', _User(1), _User(2)),
  ]) {
    test('a map event keeps both entries with key text $keyText', () async {
      final name = 'map with colliding key text $keyText';
      final service = await _connect();
      if (service == null) return;
      final updated = _nextUpdate(service, name);
      final map = MapSignal<Object, int>({
        firstKey: 10,
        secondKey: 20,
      }, name: name);
      addTearDown(map.dispose);

      map['added'] = 30;

      final data = await updated;
      expect(
        jsonDecode(data['previousValue'] as String),
        '{$keyText: 10, $keyText: 20}',
      );
      expect(
        jsonDecode(data['value'] as String),
        '{$keyText: 10, $keyText: 20, "added": 30}',
      );
    });
  }

  test('a map event keeps unique string keys in a JSON object', () async {
    const name = 'map with string keys';
    final service = await _connect();
    if (service == null) return;
    final updated = _nextUpdate(service, name);
    final map = MapSignal<String, Object>({'count': 1}, name: name);
    addTearDown(map.dispose);

    final date = DateTime.utc(2026);
    map['date'] = date;

    final data = await updated;
    expect(jsonDecode(data['previousValue'] as String), {'count': 1});
    expect(jsonDecode(data['value'] as String), {
      'count': 1,
      'date': date.toString(),
    });
  });
}
