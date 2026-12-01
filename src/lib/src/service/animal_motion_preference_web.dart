import 'dart:js_interop';

import 'package:flutter/foundation.dart';

@JS('window.matchMedia')
external _MediaQueryList _matchMedia(String query);

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

/// Tracks the browser preference even when Flutter does not forward it through
/// MediaQuery. Callers also honor MediaQuery.disableAnimationsOf(context).
class AnimalMotionPreference extends ValueNotifier<bool> {
  AnimalMotionPreference()
      : this._(_matchMedia('(prefers-reduced-motion: reduce)'));

  AnimalMotionPreference._(this._query) : super(_query.matches) {
    _listener = ((JSAny? event) {
      value = _query.matches;
    }).toJS;
    _query.addEventListener('change', _listener);
  }

  final _MediaQueryList _query;
  late final JSFunction _listener;

  @override
  void dispose() {
    _query.removeEventListener('change', _listener);
    super.dispose();
  }
}
