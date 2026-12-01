import 'package:flutter/foundation.dart';

/// Native fallback. Callers OR this with MediaQuery.disableAnimationsOf(context).
class AnimalMotionPreference extends ValueNotifier<bool> {
  AnimalMotionPreference() : super(false);
}
