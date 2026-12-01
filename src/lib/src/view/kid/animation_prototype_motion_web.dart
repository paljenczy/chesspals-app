// The installed Flutter/Wasm build did not forward Chrome's CSS reduced-motion
// preference to MediaQuery in browser validation. Honor it explicitly for the POC.
import 'dart:js_interop';
import 'package:flutter/foundation.dart';

@JS('window.matchMedia')
external _MediaQueryList _matchMedia(String query);

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

class PrototypeMotionPreference extends ValueNotifier<bool> {
  PrototypeMotionPreference()
      : this._(_matchMedia('(prefers-reduced-motion: reduce)'));

  PrototypeMotionPreference._(this._query) : super(_query.matches) {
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
