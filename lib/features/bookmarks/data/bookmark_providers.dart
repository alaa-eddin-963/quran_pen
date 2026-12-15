import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/quran_metadata.dart';
import '../../../core/database/app_database.dart';
import '../../annotation/data/annotation_providers.dart';

final bookmarksProvider = StreamProvider<List<Bookmark>>(
  (ref) => ref.watch(databaseProvider).watchBookmarks(),
);

final isBookmarkedProvider = Provider.family<bool, int>(
  (ref, page) =>
      ref.watch(bookmarksProvider).value?.any((b) => b.pageNumber == page) ??
      false,
);

Future<void> toggleBookmark(WidgetRef ref, int page) async {
  final db = ref.read(databaseProvider);
  if (ref.read(isBookmarkedProvider(page))) {
    await db.removeBookmark(page);
  } else {
    await db.addBookmark(page, 'سورة ${surahForPage(page).nameAr}');
  }
}
