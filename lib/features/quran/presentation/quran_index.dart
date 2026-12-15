import 'package:flutter/material.dart';

import '../../../core/constants/quran_metadata.dart';

class SurahList extends StatelessWidget {
  const SurahList({super.key, required this.onSelect, this.currentPage});
  final ValueChanged<int> onSelect;
  final int? currentPage;

  @override
  Widget build(BuildContext context) {
    final current = currentPage == null ? null : surahForPage(currentPage!);
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: kSurahs.length,
      itemBuilder: (context, i) {
        final s = kSurahs[i];
        return ListTile(
          selected: current?.number == s.number,
          leading: _NumberBadge(s.number, scheme),
          title: Text('سورة ${s.nameAr}'),
          trailing: Text(
            'صفحة ${s.startPage}',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          onTap: () => onSelect(s.startPage),
        );
      },
    );
  }
}

class JuzList extends StatelessWidget {
  const JuzList({super.key, required this.onSelect, this.currentPage});
  final ValueChanged<int> onSelect;
  final int? currentPage;

  @override
  Widget build(BuildContext context) {
    final current = currentPage == null ? null : juzForPage(currentPage!);
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: kJuzList.length,
      itemBuilder: (context, i) {
        final j = kJuzList[i];
        return ListTile(
          selected: current?.number == j.number,
          leading: _NumberBadge(j.number, scheme),
          title: Text('الجزء ${j.number}'),
          subtitle: Text('يبدأ في سورة ${surahForPage(j.startPage).nameAr}'),
          trailing: Text(
            'صفحة ${j.startPage}',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          onTap: () => onSelect(j.startPage),
        );
      },
    );
  }
}

class _NumberBadge extends StatelessWidget {
  const _NumberBadge(this.n, this.scheme);
  final int n;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0xFFC5A253), width: 1.4),
    ),
    child: Text('$n', style: TextStyle(color: scheme.primary)),
  );
}

/// Bottom sheet with surah and juz tabs. Returns the chosen page.
Future<int?> showQuranIndexSheet(BuildContext context, int currentPage) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.75,
      child: DefaultTabController(
        length: 2,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: 'السور'),
                Tab(text: 'الأجزاء'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  SurahList(
                    currentPage: currentPage,
                    onSelect: (p) => Navigator.pop(ctx, p),
                  ),
                  JuzList(
                    currentPage: currentPage,
                    onSelect: (p) => Navigator.pop(ctx, p),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<int?> showGoToPageDialog(BuildContext context, int currentPage) {
  final ctl = TextEditingController(text: '$currentPage');
  String? error;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void submit() {
          final p = int.tryParse(ctl.text.trim());
          if (p == null || p < 1 || p > kPageCount) {
            setState(() => error = 'أدخل رقماً بين 1 و $kPageCount');
            return;
          }
          Navigator.pop(ctx, p);
        }

        return AlertDialog(
          title: const Text('الانتقال إلى صفحة'),
          content: TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'رقم الصفحة (1–$kPageCount)',
              errorText: error,
            ),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(onPressed: submit, child: const Text('انتقال')),
          ],
        );
      },
    ),
  );
}
