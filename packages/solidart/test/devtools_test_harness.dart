import 'dart:async';
import 'dart:developer' as dev;

import 'package:solidart/solidart.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

/// Runs [body] as a test with the DevTools event stream enabled.
///
/// The tests need the VM service. `dart test` provides it. `flutter test`
/// provides it only with `--coverage` or `--enable-vmservice`. Without it,
/// the tests are skipped.
void testWithDevTools(
  String description,
  FutureOr<void> Function() body,
) {
  test(description, () async {
    final info = await dev.Service.controlWebServer(
      enable: true,
      silenceOutput: true,
    );
    final uri = info.serverWebSocketUri;
    if (uri == null) {
      markTestSkipped('The VM service is unavailable.');
      return;
    }

    final service = await vmServiceConnectUri(uri.toString());
    addTearDown(service.dispose);
    await service.streamListen(EventStreams.kExtension);

    final wasEnabled = SolidartConfig.devToolsEnabled;
    SolidartConfig.devToolsEnabled = true;
    addTearDown(() => SolidartConfig.devToolsEnabled = wasEnabled);
    await body();
  }, testOn: 'vm');
}
