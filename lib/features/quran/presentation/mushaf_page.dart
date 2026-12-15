import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../data/mushaf_assets.dart';

/// The static page layer: the authentic page image when bundled, otherwise a
/// clearly labelled placeholder that contains NO Quranic text.
class MushafPage extends ConsumerWidget {
  const MushafPage({super.key, required this.page});
  final int page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(mushafAssetsProvider).value?.pathFor(page);
    if (path == null) return PlaceholderPage(page: page);
    // Bundled pages are 1700 px wide (≈ the Tab S8+ screen width in
    // portrait), so they are decoded as-is: ~16 MB each, and only the
    // visible page and its neighbours are decoded at any time.
    return Image.asset(
      path,
      // The page box already has the page's aspect ratio; fill keeps the
      // image exactly coincident with the annotation coordinate space.
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => PlaceholderPage(page: page),
    );
  }
}

class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.page});
  final int page;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _PlaceholderPainter(page));
  }
}

class _PlaceholderPainter extends CustomPainter {
  _PlaceholderPainter(this.page);
  final int page;

  static const _paper = Color(0xFFFBF7EE);
  static const _gold = Color(0xFFC5A253);
  static const _guide = Color(0xFFE8DFC9);
  static const _ink = Color(0xFF8A7F68);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = _paper);

    final frame = Rect.fromLTWH(w * 0.06, h * 0.05, w * 0.88, h * 0.9);
    canvas.drawRect(
      frame,
      Paint()
        ..color = _gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.004,
    );
    canvas.drawRect(
      frame.deflate(w * 0.012),
      Paint()
        ..color = _gold.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.0015,
    );

    // 15 empty writing guides, matching the Madinah Mushaf line count.
    final inner = frame.deflate(w * 0.04);
    final guide = Paint()
      ..color = _guide
      ..strokeWidth = w * 0.002;
    for (var i = 1; i <= 15; i++) {
      final y = inner.top + inner.height * i / 16;
      canvas.drawLine(Offset(inner.left, y), Offset(inner.right, y), guide);
    }

    final surah = surahForPage(page);
    _text(
      canvas,
      'صفحة تجريبية — لا تحتوي على نص قرآني',
      Offset(w / 2, h * 0.33),
      w * 0.042,
      w * 0.8,
      bold: true,
    );
    _text(
      canvas,
      'PLACEHOLDER — not Quran content',
      Offset(w / 2, h * 0.39),
      w * 0.034,
      w * 0.8,
    );
    _text(
      canvas,
      'صفحة $page • سورة ${surah.nameAr} • الجزء ${juzForPage(page).number}',
      Offset(w / 2, h * 0.5),
      w * 0.036,
      w * 0.8,
    );
    _text(
      canvas,
      'Required asset: assets/mushaf/page_${page.toString().padLeft(3, '0')}.png',
      Offset(w / 2, h * 0.6),
      w * 0.026,
      w * 0.8,
    );
    _text(canvas, '$page', Offset(w / 2, h * 0.975), w * 0.03, w * 0.3);
  }

  void _text(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize,
    double maxWidth, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: _ink,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) => old.page != page;
}
