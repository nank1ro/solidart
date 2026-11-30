import 'dart:collection';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:solidart/solidart.dart';
import 'package:test/test.dart';

class _ReadCountingList extends DelegatingList<Object?> {
  _ReadCountingList(super.base);

  int indexedReads = 0;

  @override
  Object? operator [](int index) {
    indexedReads++;
    return super[index];
  }
}

class _LookupCountingMap extends MapView<String, int?> {
  _LookupCountingMap(super.map);

  int lookups = 0;

  @override
  int? operator [](Object? key) {
    lookups++;
    return super[key];
  }
}

class _ReactiveElement {
  _ReactiveElement(this.matches);

  final Signal<bool> matches;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => identical(this, other) || matches.value;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => 0;
}

class _HashKey {
  _HashKey(this.hash);

  final int Function() hash;

  @override
  // ignore: hash_and_equals, avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => hash();
}

class _User {
  _User(this.id);

  final int id;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => other is _User && other.id == id;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => id.hashCode;
}

class _Admin extends _User {
  _Admin(super.id);
}

void main() {
  group('ListSignal reads', () {
    test('contains uses the backing list search', () {
      final backing = _ReadCountingList([1, null]);
      final list = ListSignal<Object?>([])..value = backing;
      addTearDown(list.dispose);

      expect(list.contains(null), isTrue);
      expect(list.contains('missing'), isFalse);
      expect(backing.indexedReads, 0);
    });

    test('indexOf reads the backing list once', () {
      final backing = _ReadCountingList([null, 1, null]);
      final list = ListSignal<Object?>([])..value = backing;
      addTearDown(list.dispose);

      expect(list.indexOf(null, -1), 0);
      expect(list.indexOf(null, 1), 2);
      expect(list.indexOf(null, 3), -1);
      expect(backing.indexedReads, 0);
    });

    test('indexOf accepts a wider query than its typed backing', () {
      final list = ListSignal<num>([])..value = Uint8List.fromList([1, 2, 1]);
      addTearDown(list.dispose);

      expect(list.indexOf(1.0), 0);
      expect(list.indexOf(1.0, 1), 2);
      expect(list.indexOf('missing'), -1);
    });

    test('contains and indexOf use the equality of a custom class', () {
      final list = ListSignal([_User(1), _User(2)]);
      addTearDown(list.dispose);

      expect(list.contains(_User(2)), isTrue);
      expect(list.indexOf(_User(2)), 1);
      expect(list.contains(_User(3)), isFalse);
    });

    for (final (name, search) in <(String, bool Function(ListSignal<Object>))>[
      ('contains', (list) => list.contains('needle')),
      ('indexOf', (list) => list.indexOf('needle') == 0),
    ]) {
      test('$name tracks the list and reads in element equality', () {
        final matches = Signal(false);
        final list = ListSignal<Object>([_ReactiveElement(matches)]);
        final results = <bool>[];
        final effect = Effect(() => results.add(search(list)));
        addTearDown(matches.dispose);
        addTearDown(list.dispose);
        addTearDown(effect.dispose);

        matches.value = true;
        list.clear();

        expect(results, [false, true, false]);
      });
    }
  });

  test(
    'MapSignal.forEach uses backing traversal and tracks callback reads',
    () {
      final backing = _LookupCountingMap({'b': null, 'a': 2});
      final map = MapSignal(backing);
      final offset = Signal(0);
      final results = <List<(String, int)>>[];
      final effect = Effect(() {
        final entries = <(String, int)>[];
        map.forEach(
          (key, value) => entries.add((key, (value ?? 0) + offset.value)),
        );
        results.add(entries);
      });
      addTearDown(offset.dispose);
      addTearDown(map.dispose);
      addTearDown(effect.dispose);

      offset.value = 1;
      map.value = {'c': 3};

      expect(results, [
        [('b', 0), ('a', 2)],
        [('b', 1), ('a', 3)],
        [('c', 4)],
      ]);
      expect(backing.lookups, 0);
    },
  );

  group('equality comparison', () {
    test('sets with different lengths do not hash the old elements', () {
      var hashes = 0;
      final keys = List.generate(100, (_) => _HashKey(() => hashes++));
      final s = SetSignal(keys, equals: true);
      addTearDown(s.dispose);
      final seen = <int>[];
      final effect = Effect(() => seen.add(s.length));
      addTearDown(effect.dispose);
      hashes = 0;

      s.value = {};

      expect(seen, [100, 0]);
      expect(hashes, 0);
    });

    test('equal custom-class contents in another order do not notify', () {
      final set = SetSignal({_User(1), _User(2)}, equals: true);
      final map = MapSignal({_User(1): 'a', _User(2): 'b'}, equals: true);
      addTearDown(set.dispose);
      addTearDown(map.dispose);
      var runs = 0;
      final effect = Effect(() {
        set.value;
        map.value;
        runs++;
      });
      addTearDown(effect.dispose);

      set.value = {_User(2), _User(1)};
      map.value = {_User(2): 'b', _User(1): 'a'};
      expect(runs, 1);

      map.value = {_User(2): 'b', _User(1): 'c'};
      expect(runs, 2);
    });
  });

  group('the ListSignal constructor', () {
    for (final history in [false, true]) {
      test(
        'copies a narrower list into the declared type, history $history',
        () {
          final first = _User(1);
          final input = <_Admin>[_Admin(0)];
          final signal = ListSignal<_User?>(input, trackPreviousValue: history)
            ..add(first)
            ..add(null);
          addTearDown(signal.dispose);

          expect(signal.untrackedValue, [_Admin(0), first, null]);
          expect(
            signal.untrackedPreviousValue,
            history ? [_Admin(0), first] : null,
          );
          expect(input, [_Admin(0)]);
        },
      );
    }
  });

  group('the SetSignal constructor', () {
    for (final (name, input) in <(String, Iterable<_User>)>[
      ('set', <_Admin>{_Admin(0)}),
      ('list', <_Admin>[_Admin(0)]),
    ]) {
      test('copies a narrower $name into the declared type', () {
        final signal = SetSignal<_User?>(input)
          ..add(_User(1))
          ..add(null);
        addTearDown(signal.dispose);

        expect(signal.untrackedValue, {_Admin(0), _User(1), null});
        expect(signal.untrackedPreviousValue, {_Admin(0), _User(1)});
        expect(input, [_Admin(0)]);
      });
    }

    test('copies a const set into the declared type', () {
      final signal = SetSignal<num>(const <int>{1})..add(1.5);
      addTearDown(signal.dispose);

      expect(signal.untrackedValue, {1, 1.5});
    });

    for (final (name, input) in <(String, Iterable<_User>)>[
      ('unmodifiable set', Set<_Admin>.unmodifiable({_Admin(0)})),
    ]) {
      test('copies a narrower $name into the declared type', () {
        final signal = SetSignal<_User?>(input)..add(_User(1));
        addTearDown(signal.dispose);

        expect(signal.untrackedValue, {_Admin(0), _User(1)});
      });
    }

    test('keeps the equality of an identity set', () {
      final first = _User(1);
      final signal = SetSignal<_User>(Set.identity()..add(first));
      addTearDown(signal.dispose);

      expect(signal.add(_User(1)), isTrue);
      expect(signal.add(first), isFalse);
      expect(signal.length, 2);
    });

    test('keeps the order of a sorted set', () {
      final signal = SetSignal<int>(SplayTreeSet.of([3, 1]));
      addTearDown(signal.dispose);

      signal.add(2);

      expect(signal.toList(), [1, 2, 3]);
    });
  });
}
