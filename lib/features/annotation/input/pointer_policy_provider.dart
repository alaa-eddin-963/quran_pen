import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/app_settings.dart';
import 'pointer_policy.dart';

/// One policy instance shared by the zoom viewer and the drawing layer so
/// both agree on whether the stylus is currently active.
final pointerPolicyProvider = Provider<PointerPolicy>((ref) {
  final policy = PointerPolicy(
    allowFingerDrawing: ref.read(settingsProvider).allowFingerDrawing,
  );
  ref.listen(settingsProvider, (_, s) {
    policy.allowFingerDrawing = s.allowFingerDrawing;
  });
  return policy;
});
