import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/friends_providers.dart';
import 'friends_screen.dart';

/// Opens reading friends. Shown next to the reader's own progress (home
/// header and the daily-wird dashboard). The badge counts what is waiting
/// there: unseen nudges and challenge invitations.
class FriendsButton extends ConsumerWidget {
  const FriendsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(friendsBadgeProvider);
    return IconButton(
      tooltip: waiting == 0 ? 'أصدقاء الوِرد' : 'أصدقاء الوِرد ($waiting)',
      icon: Badge(
        isLabelVisible: waiting > 0,
        label: Text('$waiting'),
        child: const Icon(Icons.group_outlined),
      ),
      onPressed: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const FriendsScreen())),
    );
  }
}
