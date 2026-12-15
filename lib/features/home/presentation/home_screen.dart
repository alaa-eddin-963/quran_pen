import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../../../core/theme/app_theme.dart';
import '../../bookmarks/presentation/bookmark_list.dart';
import '../../friends/presentation/friends_button.dart';
import '../../quran/presentation/quran_index.dart';
import '../../quran/presentation/reader_screen.dart';
import '../../reading_progress/presentation/widgets/today_goal_card.dart';
import '../../settings/data/app_settings.dart';
import '../../settings/presentation/settings_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static void openReader(BuildContext context, int page) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => ReaderScreen(initialPage: page)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lastPage = ref.watch(settingsProvider.select((s) => s.lastReadPage));
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final side = _SidePanel(lastPage: lastPage);
    final lists = Card(
      clipBehavior: Clip.antiAlias,
      child: DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: 'السور'),
                Tab(text: 'الأجزاء'),
                Tab(text: 'العلامات'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  SurahList(onSelect: (p) => openReader(context, p)),
                  JuzList(onSelect: (p) => openReader(context, p)),
                  BookmarkList(onSelect: (p) => openReader(context, p)),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 380, child: side),
                    const SizedBox(width: 24),
                    Expanded(child: lists),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    side,
                    const SizedBox(height: 16),
                    Expanded(child: lists),
                  ],
                ),
        ),
      ),
    );
  }
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({required this.lastPage});
  final int lastPage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final surah = surahForPage(lastPage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const _Logo(),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'قلم القرآن',
                    style: text.headlineSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Quran Pen',
                    style: text.bodySmall?.copyWith(color: AppColors.gold),
                  ),
                ],
              ),
            ),
            const FriendsButton(),
            IconButton(
              tooltip: 'الإعدادات',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Card(
          color: scheme.primary,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => HomeScreen.openReader(context, lastPage),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'متابعة القراءة',
                          style: text.titleLarge?.copyWith(
                            color: scheme.onPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'سورة ${surah.nameAr} • صفحة $lastPage • الجزء ${juzForPage(lastPage).number}',
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onPrimary.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: 14),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: lastPage / kPageCount,
                            minHeight: 4,
                            color: AppColors.gold,
                            backgroundColor: scheme.onPrimary.withValues(
                              alpha: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(Icons.arrow_back, color: scheme.onPrimary),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const TodayGoalCard(),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final p = await showGoToPageDialog(context, lastPage);
            if (p != null && context.mounted) HomeScreen.openReader(context, p);
          },
          icon: const Icon(Icons.numbers),
          label: const Text('الانتقال إلى صفحة'),
        ),
      ],
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icons/app_logo.png',
    width: 64,
    height: 64,
    filterQuality: FilterQuality.medium,
    semanticLabel: 'Quran Pen',
  );
}
