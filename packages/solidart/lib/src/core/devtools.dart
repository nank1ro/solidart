part of 'core.dart';

// coverage:ignore-start

/// The type of the event emitted to the devtools
enum DevToolsEventType {
  /// The signal was created
  created,

  /// The signal was updated
  updated,

  /// The signal was disposed
  disposed,
}

// Event construction can run user code while reading values and metadata.
// Keep direct reads from disposing dependency-free computeds.
var _devToolsEventDepth = 0;

bool get _isBuildingDevToolsEvent => _devToolsEventDepth > 0;

// Events are built only while a DevTools client listens to the Extension
// stream, because `postEvent` drops them otherwise. On the web, DDC reports
// a listener while a debugger is attached; dart2js never has one.
bool get _devToolsListening =>
    SolidartConfig.devToolsEnabled && dev.extensionStreamHasListener;

String _toJson(Object? obj) {
  try {
    return jsonEncode(obj);
  } catch (e) {
    if (obj is List) {
      return obj.map(_toJson).toList().toString();
    }
    if (obj is Set) {
      return obj.map(_toJson).toList().toString();
    }
    if (obj is Map) {
      // Distinct keys can encode to the same text, so build the text from
      // the entries instead of a map with the encoded keys.
      final entries = <String>[];
      final keys = <String>{};
      var isJsonObject = true;
      for (final MapEntry(:key, :value) in obj.entries) {
        final encodedKey = _toJson(key);
        isJsonObject =
            isJsonObject && encodedKey.startsWith('"') && keys.add(encodedKey);
        entries.add('$encodedKey: ${_toJson(value)}');
      }
      final text = '{${entries.join(', ')}}';
      // A JSON object needs unique string keys. Otherwise send the text.
      return isJsonObject ? text : jsonEncode(text);
    }
    return jsonEncode(obj.toString());
  }
}

/// Extension for the devtools
extension DevToolsExt<T> on SignalBase<T> {
  void _notifySignalCreation() {
    for (final obs in SolidartConfig.observers) {
      obs.didCreateSignal(this);
    }
    _notifyDevToolsAboutSignal(this, eventType: DevToolsEventType.created);
  }

  // Each observer and the DevTools event is its own step of [errors], so a
  // throwing observer does not skip the others.
  void _notifySignalUpdate(_FirstError errors) {
    final observers = SolidartConfig.observers;
    if (observers.isNotEmpty) {
      // Registration changes apply to later updates.
      for (final obs in observers.toList(growable: false)) {
        errors.run(() => obs.didUpdateSignal(this));
      }
    }
    if (!_devToolsListening) return;
    errors.run(
      () => _notifyDevToolsAboutSignal(
        this,
        eventType: DevToolsEventType.updated,
      ),
    );
  }

  // Like [_notifySignalUpdate].
  void _notifySignalDisposal(_FirstError errors) {
    for (final obs in SolidartConfig.observers) {
      errors.run(() => obs.didDisposeSignal(this));
    }
    if (!_devToolsListening) return;
    errors.run(
      () => _notifyDevToolsAboutSignal(
        this,
        eventType: DevToolsEventType.disposed,
      ),
    );
  }
}

void _notifyDevToolsAboutSignal(
  SignalBase<dynamic> signal, {
  required DevToolsEventType eventType,
}) {
  if (!_devToolsListening) return;
  // Keep event reads out of the active effect or computed.
  _devToolsEventDepth++;
  try {
    untracked(() {
      if (signal.trackInDevTools) {
        _postSignalEvent(signal, eventType: eventType);
      }
    });
  } finally {
    _devToolsEventDepth--;
  }
}

void _postSignalEvent(
  SignalBase<dynamic> signal, {
  required DevToolsEventType eventType,
}) {
  final eventName = 'ext.solidart.signal.${eventType.name}';
  Object? value;
  Object? previousValue;
  if (signal is Resource) {
    value = signal._untrackedValue.asReady?.value;
    previousValue = signal._previousValue?.asReady?.value;
  } else if (signal is Computed) {
    if (signal._initialized) {
      value = signal._untrackedValue;
      previousValue = signal._previousValue;
    }
  } else if (signal.untrackedHasValue) {
    value = signal.value;
    previousValue = signal.previousValue;
  }
  final hasPreviousValue = signal.untrackedHasPreviousValue;
  final jsonValue = _toJson(value);
  final jsonPreviousValue = _toJson(previousValue);

  dev.postEvent(eventName, {
    '_id': signal._id,
    'name': signal.name,
    'value': jsonValue,
    'previousValue': jsonPreviousValue,
    'hasPreviousValue': hasPreviousValue,
    'type': switch (signal) {
      Resource() => 'Resource',
      ListSignal() => 'ListSignal',
      MapSignal() => 'MapSignal',
      SetSignal() => 'SetSignal',
      Signal() => 'Signal',
      Computed() => 'Computed',
      ReadableSignal() => 'ReadSignal',
      _ => 'Unknown',
    },
    'valueType': value.runtimeType.toString(),
    if (hasPreviousValue)
      'previousValueType': previousValue.runtimeType.toString(),
    'disposed': signal.disposed,
    'autoDispose': signal.autoDispose,
    'listenerCount': signal.listenerCount,
    'lastUpdate': DateTime.now().toIso8601String(),
  });
}

// coverage:ignore-end
