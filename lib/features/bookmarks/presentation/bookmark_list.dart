import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../../annotation/data/annotation_providers.dart';
import '../data/bookmark_providers.dart';

class BookmarkList extends ConsumerWidget {
  const BookmarkList({super.key, required this.onSelect});
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return ref
        .watch(bookmarksProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('تعذّر تحميل العلامات: $e')),
          data: (items) {
            if (items.isEmpty) {
              return Center(
                child: Text(
                  'لا توجد علامات بعد.\nاضغط على أيقونة العلامة أثناء القراءة لحفظ الصفحة.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              );
            }
            return ListView.builder(
              itemCount: items.length,
              itemBuilder: (context, i) {
                final b = items[i];
                return ListTile(
                  leading: const Icon(Icons.bookmark, color: Color(0xFFC5A253)),
                  title: Text(
                    b.title.isEmpty ? 'صفحة ${b.pageNumber}' : b.title,
                  ),
                  subtitle: Text(
                    'صفحة ${b.pageNumber} • الجزء ${juzForPage(b.pageNumber).number}',
                  ),
                  trailing: IconButton(
                    tooltip: 'حذف العلامة',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () =>
                        ref.read(databaseProvider).removeBookmark(b.pageNumber),
                  ),
                  onTap: () => onSelect(b.pageNumber),
                );
              },
            );
          },
        );
  }
}
