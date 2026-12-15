import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/data/account_service.dart';
import '../../account/presentation/account_screen.dart';
import '../../annotation/domain/eraser.dart';
import '../../annotation/presentation/tool_state.dart';
import '../../notifications/data/notification_prefs.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../../quran/data/mushaf_assets.dart';
import '../../reading_progress/presentation/goal_sheet.dart';
import '../data/app_settings.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final assets = ref.watch(mushafAssetsProvider).value;
    final account = ref.watch(accountProvider).value;
    final text = Theme.of(context).textTheme;

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: text.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );

    Widget swatches(List<Color> palette, int selected, ValueChanged<int> on) =>
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in palette)
              InkResponse(
                onTap: () => on(c.toARGB32()),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: c,
                  child: c.toARGB32() == selected
                      ? const Icon(Icons.check, size: 18, color: Colors.white)
                      : null,
                ),
              ),
          ],
        );

    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            children: [
              section('المظهر'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('تلقائي'),
                    ),
                    ButtonSegment(value: ThemeMode.light, label: Text('فاتح')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('داكن')),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) =>
                      n.update(s.copyWith(themeMode: v.first)),
                ),
              ),
              section('الوِرد اليومي'),
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('الهدف اليومي'),
                subtitle: Text(
                  s.goalUnit == GoalUnit.juz
                      ? '${s.goalAmount} ${s.goalAmount == 1 ? 'جزء' : 'أجزاء'} يومياً'
                      : '${s.goalAmount} ${s.goalAmount == 1 ? 'صفحة' : 'صفحات'} يومياً',
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => showGoalSheet(context),
              ),
              Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('احتساب الصفحة كمقروءة بعد'),
                    subtitle: const Text(
                      'مدة بقاء الصفحة ظاهرة أثناء القراءة. التقليب السريع لا يُحتسب.',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 16,
                      bottom: 12,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 10, label: Text('10 ث')),
                          ButtonSegment(value: 20, label: Text('20 ث')),
                          ButtonSegment(value: 30, label: Text('30 ث')),
                          ButtonSegment(value: 60, label: Text('دقيقة')),
                        ],
                        selected: {s.minPageSeconds},
                        onSelectionChanged: (v) =>
                            n.update(s.copyWith(minPageSeconds: v.first)),
                      ),
                    ),
                  ),
                ],
              ),
              section('الحساب'),
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: const Text('الحساب'),
                subtitle: Text(
                  account == null
                      ? 'لمزامنة موضع القراءة والقراءة مع الأصدقاء. التطبيق يعمل كاملاً بدونه.'
                      : (account.email ?? 'مسجّل الدخول'),
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AccountScreen(),
                  ),
                ),
              ),
              section('الإشعارات'),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('الإشعارات'),
                subtitle: Text(
                  ref.watch(friendPushReadyProvider)
                      ? 'تذكير الوِرد وأخبار الأصدقاء'
                      : 'التذكير اليومي بالوِرد',
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NotificationsScreen(),
                  ),
                ),
              ),
              section('القلم الافتراضي'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: swatches(
                  kPenPalette,
                  s.penColor,
                  (c) => n.update(s.copyWith(penColor: c)),
                ),
              ),
              ListTile(
                title: const Text('سماكة القلم'),
                subtitle: Slider(
                  value: s.penSize.clamp(kPenSizeRange.$1, kPenSizeRange.$2),
                  min: kPenSizeRange.$1,
                  max: kPenSizeRange.$2,
                  label: s.penSize.toStringAsFixed(0),
                  divisions: 13,
                  onChanged: (v) => n.update(s.copyWith(penSize: v)),
                ),
              ),
              section('قلم التظليل'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: swatches(
                  kHighlighterPalette,
                  s.highlighterColor,
                  (c) => n.update(s.copyWith(highlighterColor: c)),
                ),
              ),
              ListTile(
                title: const Text('سماكة التظليل'),
                subtitle: Slider(
                  value: s.highlighterSize.clamp(
                    kHighlighterSizeRange.$1,
                    kHighlighterSizeRange.$2,
                  ),
                  min: kHighlighterSizeRange.$1,
                  max: kHighlighterSizeRange.$2,
                  onChanged: (v) => n.update(s.copyWith(highlighterSize: v)),
                ),
              ),
              section('التعليقات والقلم'),
              SwitchListTile(
                title: const Text('حساسية الضغط'),
                subtitle: const Text('تغيير سماكة الخط حسب ضغط القلم'),
                value: s.pressureSensitive,
                onChanged: (v) => n.update(s.copyWith(pressureSensitive: v)),
              ),
              SwitchListTile(
                title: const Text('الكتابة بالإصبع'),
                subtitle: const Text(
                  'عند التفعيل يكتب الإصبع بدل تقليب الصفحات أثناء اختيار أداة كتابة. '
                  'يُنصح بإبقائه معطلاً عند استخدام S Pen.',
                ),
                value: s.allowFingerDrawing,
                onChanged: (v) => n.update(s.copyWith(allowFingerDrawing: v)),
              ),
              SwitchListTile(
                title: const Text('إظهار التعليقات'),
                value: s.annotationsVisible,
                onChanged: (v) => n.update(s.copyWith(annotationsVisible: v)),
              ),
              section('تحديد حر (يختفي تلقائياً)'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'خطوط مؤقتة للإشارة أثناء القراءة أو الشرح، تختفي من تلقاء '
                  'نفسها ولا تُحفظ.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: swatches(
                  kPenPalette,
                  s.markerColor,
                  (c) => n.update(s.copyWith(markerColor: c)),
                ),
              ),
              ListTile(
                title: Text('السماكة: ${s.markerSize.toStringAsFixed(0)}'),
                subtitle: Slider(
                  value: s.markerSize.clamp(
                    kMarkerSizeRange.$1,
                    kMarkerSizeRange.$2,
                  ),
                  min: kMarkerSizeRange.$1,
                  max: kMarkerSizeRange.$2,
                  onChanged: (v) => n.update(s.copyWith(markerSize: v)),
                ),
              ),
              ListTile(
                title: Text('يختفي بعد ${s.markerSeconds} ثانية'),
                subtitle: Slider(
                  value: s.markerSeconds
                      .clamp(kMarkerSecondsRange.$1, kMarkerSecondsRange.$2)
                      .toDouble(),
                  min: kMarkerSecondsRange.$1.toDouble(),
                  max: kMarkerSecondsRange.$2.toDouble(),
                  divisions: kMarkerSecondsRange.$2 - kMarkerSecondsRange.$1,
                  label: '${s.markerSeconds} ث',
                  onChanged: (v) =>
                      n.update(s.copyWith(markerSeconds: v.round())),
                ),
              ),
              Column(
                children: [
                  ListTile(title: const Text('وضع الممحاة')),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 16,
                      bottom: 12,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<EraserMode>(
                        segments: const [
                          ButtonSegment(
                            value: EraserMode.partial,
                            label: Text('جزئي'),
                          ),
                          ButtonSegment(
                            value: EraserMode.stroke,
                            label: Text('خط كامل'),
                          ),
                        ],
                        selected: {s.eraserMode},
                        onSelectionChanged: (v) =>
                            n.update(s.copyWith(eraserMode: v.first)),
                      ),
                    ),
                  ),
                ],
              ),
              section('عرض الصفحة'),
              Column(
                children: [
                  ListTile(title: const Text('ملاءمة الصفحة')),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 16,
                      bottom: 12,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<PageFitMode>(
                        segments: const [
                          ButtonSegment(
                            value: PageFitMode.page,
                            label: Text('الصفحة كاملة'),
                          ),
                          ButtonSegment(
                            value: PageFitMode.width,
                            label: Text('عرض الشاشة'),
                          ),
                          ButtonSegment(
                            value: PageFitMode.text,
                            label: Text('النص فقط'),
                          ),
                        ],
                        selected: {s.fitMode},
                        onSelectionChanged: (v) =>
                            n.update(s.copyWith(fitMode: v.first)),
                      ),
                    ),
                  ),
                ],
              ),
              Column(
                children: [
                  ListTile(title: const Text('تقليب الصفحات')),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 16,
                      bottom: 12,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<PageTransitionStyle>(
                        segments: const [
                          ButtonSegment(
                            value: PageTransitionStyle.stack,
                            label: Text('كتاب'),
                          ),
                          ButtonSegment(
                            value: PageTransitionStyle.slide,
                            label: Text('انزلاق'),
                          ),
                        ],
                        selected: {s.pageTransition},
                        onSelectionChanged: (v) =>
                            n.update(s.copyWith(pageTransition: v.first)),
                      ),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                title: const Text('شريط تقدم القراءة'),
                value: s.showReadingProgress,
                onChanged: (v) => n.update(s.copyWith(showReadingProgress: v)),
              ),
              section('حول التطبيق'),
              ListTile(
                leading: Image.asset('assets/icons/app_logo.png', width: 40),
                title: const Text('Quran Pen — قلم القرآن'),
                subtitle: Text(
                  'قارئ مصحف المدينة (604 صفحات، رواية حفص) مع الكتابة بقلم S Pen.\n'
                  'تُحفظ التعليقات محلياً في طبقة مستقلة ولا تُعدّل صفحات المصحف.\n'
                  'صفحات المصحف المضمّنة: ${assets?.bundledCount ?? 0} من 604'
                  '${(assets?.bundledCount ?? 0) == 0 ? ' — تُعرض صفحات تجريبية واضحة التسمية بدلاً منها.' : ''}',
                ),
              ),
              const ListTile(
                leading: Icon(Icons.menu_book_outlined),
                title: Text('مصدر صفحات المصحف'),
                subtitle: Text(
                  'مصحف المدينة النبوية برواية حفص — مجمع الملك فهد لطباعة المصحف الشريف، '
                  'النسخة الرقمية المجانية (dm.qurancomplex.gov.sa). '
                  'الصفحات معروضة كما نشرها المجمع دون أي تعديل.',
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}
