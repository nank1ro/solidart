@TestOn('vm')
library;

import 'dart:ffi';

import 'package:solidart/solidart.dart';
import 'package:test/test.dart';

final class _NativeMap extends Struct implements Map<String, int> {
  @Int32()
  external int tag;

  @override
  Map<K, V> cast<K, V>() => <K, V>{};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('MapSignal.cast delegates to a custom FFI map', () {
    final signal = MapSignal(Struct.create<_NativeMap>());
    addTearDown(signal.dispose);

    final cast = signal.cast<int, int>() as MapSignal<int, int>;
    addTearDown(cast.dispose);

    expect(cast, isEmpty);
  });
}
