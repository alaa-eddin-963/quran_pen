import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Expected location of authentic Madinah Mushaf page images:
/// `assets/mushaf/page_001.png` … `page_604.png` (`.webp` / `.jpg` also
/// accepted). The app ships WITHOUT these images; see README.md.
String _base(int page) =>
    'assets/mushaf/page_${page.toString().padLeft(3, '0')}';
const _extensions = ['.webp', '.png', '.jpg'];

class MushafAssets {
  const MushafAssets(this._available);
  final Set<String> _available;

  /// Asset path for [page], or null when the authentic image is not bundled.
  String? pathFor(int page) {
    final base = _base(page);
    for (final ext in _extensions) {
      if (_available.contains('$base$ext')) return '$base$ext';
    }
    return null;
  }

  int get bundledCount => _available.length;
}

final mushafAssetsProvider = FutureProvider<MushafAssets>((ref) async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  return MushafAssets({
    for (final a in manifest.listAssets())
      if (a.startsWith('assets/mushaf/page_')) a,
  });
});
