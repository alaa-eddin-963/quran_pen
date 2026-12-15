import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../account/data/account_service.dart';
import '../../account/presentation/account_screen.dart';
import '../../notifications/data/notification_prefs.dart';
import '../../notifications/data/push_sender.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../../reading_progress/data/reading_providers.dart';
import '../../reading_progress/presentation/progress_format.dart';
import '../../reading_progress/presentation/widgets/progress_widgets.dart';
import '../data/friends_providers.dart';
import '../data/friends_store.dart';
import '../domain/friend_summary.dart';
import 'challenges_section.dart';
import 'friends_format.dart';

/// Reading friends: share your daily wird and streak with people you
/// invite, follow theirs, and encourage one another.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  bool _busy = false;

  FriendsStore get _store => ref.read(friendsStoreProvider);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs [body] with a busy indicator and turns failures into a message.
  Future<void> _run(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await body();
    } on FriendsException catch (e) {
      _snack(friendsErrorText(e.error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _uid => ref.read(accountServiceProvider).current!.uid;

  Future<void> _refresh() async {
    ref.invalidate(friendSummaryProvider);
    await ref.read(friendsPublisherProvider).publishNow();
  }

  Future<void> _addFriend(FriendsProfile me) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const _CodeDialog(),
    );
    if (code == null) return;
    await _run(() async {
      final result = await _store.addByCode(_uid, me.name, code);
      _snack(switch (result) {
        AddFriendResult.requested =>
          'أُرسل الطلب. سيرى كلٌّ منكما وِرد الآخر بعد أن يقبله صديقك.',
        AddFriendResult.accepted => 'كان صديقك قد أرسل طلباً، فأصبحتما صديقين.',
        AddFriendResult.alreadyFriends => 'أنتما صديقان بالفعل.',
        AddFriendResult.alreadyRequested =>
          'أرسلت طلباً لهذا الصديق من قبل، وهو بانتظار قبوله.',
      });
    });
  }

  Future<void> _remove(Friendship f) async {
    final name = f.friendName.isEmpty ? 'صديقك' : f.friendName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إزالة $name؟'),
        content: const Text(
          'لن يرى أحدكما وِرد الآخر بعد الآن. يمكنكما أن تصبحا صديقين من جديد برمز الدعوة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إزالة'),
          ),
        ],
      ),
    );
    if (ok == true) await _run(() => _store.remove(_uid, f));
  }

  Future<void> _nudge(
    FriendsProfile me,
    Friendship f,
    String name,
    NudgeKind kind,
  ) => _run(() async {
    await _store.sendNudge(_uid, me.name, f.friendUid, kind);
    unawaited(ref.read(pushSenderProvider).nudge(f.friendUid));
    _snack(nudgeSentText(kind, name));
  });

  Future<void> _openSettings(FriendsProfile me) async {
    final next = await showModalBottomSheet<FriendsProfile>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PrivacySheet(profile: me),
    );
    if (next == null) return;
    await _run(() => ref.read(friendsProfileProvider.notifier).save(next));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountServiceProvider);
    final account = ref.watch(accountProvider).value;
    final profile = ref.watch(friendsProfileProvider);
    final me = profile.value;

    final Widget body;
    if (!accounts.available || account == null) {
      body = _Message(
        icon: Icons.group_outlined,
        title: 'تشجّعوا على الوِرد معاً',
        text: accounts.available
            ? 'سجّل الدخول لتشارك وِردك اليومي وأيامك المتتالية مع أصدقائك، '
                  'وتتابع وِردهم وتشجّعهم. لا تُشارَك علاماتك ولا كتابتك على المصحف.'
            : 'متابعة الأصدقاء غير متاحة في هذه النسخة من التطبيق.',
        action: accounts.available
            ? FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const AccountScreen(),
                  ),
                ),
                child: const Text('تسجيل الدخول'),
              )
            : null,
      );
    } else if (profile.hasError && me == null) {
      body = _Message(
        icon: Icons.cloud_off_outlined,
        title: 'تعذّر التحميل',
        text: 'تحقّق من الاتصال ثم حاول مرة أخرى.',
        action: FilledButton(
          onPressed: () => ref.invalidate(friendsProfileProvider),
          child: const Text('إعادة المحاولة'),
        ),
      );
    } else if (me == null) {
      body = profile.isLoading
          ? const Center(child: CircularProgressIndicator())
          : _Setup(
              busy: _busy,
              onStart: (name) => _run(
                () => ref.read(friendsProfileProvider.notifier).create(name),
              ),
            );
    } else {
      body = _FriendsList(
        me: me,
        busy: _busy,
        onRefresh: _refresh,
        onAdd: () => _addFriend(me),
        onAccept: (f) => _run(() => _store.accept(_uid, me.name, f)),
        onRemove: _remove,
        onSettings: () => _openSettings(me),
        onNudge: (f, name, kind) => _nudge(me, f, name, kind),
        onDismiss: (n) => _run(() => _store.markNudgeSeen(n)),
        uid: _uid,
        run: _run,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('أصدقاء الوِرد'),
        actions: [
          if (me != null) ...[
            if (ref.watch(friendPushReadyProvider))
              IconButton(
                tooltip: 'الإشعارات',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const NotificationsScreen(),
                  ),
                ),
                icon: const Icon(Icons.notifications_outlined),
              ),
            IconButton(
              tooltip: 'إضافة صديق',
              onPressed: _busy ? null : () => _addFriend(me),
              icon: const Icon(Icons.person_add_alt_1_outlined),
            ),
            IconButton(
              tooltip: 'الخصوصية',
              onPressed: _busy ? null : () => _openSettings(me),
              icon: const Icon(Icons.tune),
            ),
          ],
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: body,
        ),
      ),
    );
  }
}

String friendsErrorText(FriendsError e) => switch (e) {
  FriendsError.codeNotFound =>
    'لا يوجد قارئ بهذا الرمز. تأكّد منه أو اطلب من صديقك رمزه الحالي.',
  FriendsError.ownCode => 'هذا رمزك أنت. أدخل رمز صديقك.',
  FriendsError.tooSoon =>
    'أرسلت لهذا الصديق قبل قليل. يمكن الإرسال لكل صديق مرة كل 6 ساعات.',
  FriendsError.network => 'لا يوجد اتصال. حاول مرة أخرى.',
  FriendsError.unknown => 'حدث خطأ. حاول مرة أخرى.',
};

// ---------------------------------------------------------------------------

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
      children: [
        Icon(icon, size: 56, color: AppColors.gold),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
        if (action != null) ...[
          const SizedBox(height: 24),
          Center(child: action),
        ],
      ],
    );
  }
}

/// First use: pick the name friends will see.
class _Setup extends StatefulWidget {
  const _Setup({required this.busy, required this.onStart});
  final bool busy;
  final ValueChanged<String> onStart;

  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _start() {
    if (_name.text.trim().isEmpty) return;
    widget.onStart(_name.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
      children: [
        const Icon(Icons.group_outlined, size: 56, color: AppColors.gold),
        const SizedBox(height: 16),
        Text(
          'تشجّعوا على الوِرد معاً',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          'يرى أصدقاؤك عدد صفحات وِردك اليوم وهدفك وأيامك المتتالية فقط. '
          'لا تُشارَك علاماتك ولا كتابتك على المصحف أبداً.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _name,
          maxLength: kMaxNameLength,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _start(),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'الاسم الذي يراه أصدقاؤك',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: widget.busy || _name.text.trim().isEmpty ? null : _start,
          child: const Text('ابدأ'),
        ),
      ],
    );
  }
}

class _FriendsList extends ConsumerWidget {
  const _FriendsList({
    required this.me,
    required this.busy,
    required this.onRefresh,
    required this.onAdd,
    required this.onAccept,
    required this.onRemove,
    required this.onSettings,
    required this.onNudge,
    required this.onDismiss,
    required this.uid,
    required this.run,
  });

  final FriendsProfile me;
  final bool busy;
  final Future<void> Function() onRefresh;
  final VoidCallback onAdd;
  final ValueChanged<Friendship> onAccept;
  final ValueChanged<Friendship> onRemove;
  final VoidCallback onSettings;
  final void Function(Friendship f, String name, NudgeKind kind) onNudge;
  final ValueChanged<Nudge> onDismiss;
  final String uid;
  final Future<void> Function(Future<void> Function() body) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(friendshipsProvider).value ?? const <Friendship>[];
    final nudges = ref.watch(unseenNudgesProvider);
    final incoming = [
      for (final f in all)
        if (f.incoming) f,
    ];
    final outgoing = [
      for (final f in all)
        if (f.status == FriendshipStatus.pending && !f.incoming) f,
    ];
    final friends = [
      for (final f in all)
        if (f.status == FriendshipStatus.accepted) f,
    ]..sort((a, b) => a.friendName.compareTo(b.friendName));

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          _CodeCard(me: me, onAdd: busy ? null : onAdd),
          if (!me.sharing)
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('المشاركة متوقفة'),
                subtitle: const Text('لا يرى أصدقاؤك وِردك الآن.'),
                trailing: TextButton(
                  onPressed: busy ? null : onSettings,
                  child: const Text('تغيير'),
                ),
              ),
            ),
          if (nudges.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('من أصدقائك'),
            for (final n in nudges)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: Icon(nudgeIcon(n.kind), color: AppColors.gold),
                  title: Text(nudgeMessage(n)),
                  subtitle: n.sentAt == null
                      ? null
                      : Text(agoText(n.sentAt!, DateTime.now())),
                  trailing: IconButton(
                    tooltip: 'إخفاء',
                    onPressed: busy ? null : () => onDismiss(n),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
          ],
          if (incoming.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('طلبات الصداقة'),
            for (final f in incoming)
              _RequestCard(
                name: friendNameOf(f),
                onAccept: busy ? null : () => onAccept(f),
                onDecline: busy ? null : () => onRemove(f),
              ),
          ],
          ChallengesSection(
            uid: uid,
            myName: me.name,
            friends: friends,
            busy: busy,
            run: run,
          ),
          const SizedBox(height: 16),
          const SectionTitle('أصدقائي'),
          if (friends.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                'لا أصدقاء بعد. أرسل رمزك لصديق، أو أدخل رمزه بزر «إضافة صديق».',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          for (final f in friends)
            _FriendCard(
              friendship: f,
              name: friendNameOf(f),
              onRemove: busy ? null : () => onRemove(f),
              onNudge: busy
                  ? null
                  : (kind) => onNudge(f, friendNameOf(f), kind),
            ),
          if (outgoing.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('بانتظار القبول'),
            for (final f in outgoing)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: const Icon(Icons.hourglass_empty),
                  title: Text(
                    friendNameOf(f),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TextButton(
                    onPressed: busy ? null : () => onRemove(f),
                    child: const Text('إلغاء الطلب'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String friendNameOf(Friendship f) =>
    f.friendName.isEmpty ? 'صديق' : f.friendName;

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.name,
    required this.onAccept,
    required this.onDecline,
  });

  final String name;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.person_outline),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        'يودّ أن تتابعا وِردكما معاً.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: onDecline, child: const Text('رفض')),
                  FilledButton(onPressed: onAccept, child: const Text('قبول')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.me, required this.onAdd});
  final FriendsProfile me;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = formatInviteCode(me.code);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'رمز الدعوة الخاص بك',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      code,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'نسخ',
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('نُسخ الرمز.')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'أرسل هذا الرمز لصديقك ليضيفك، أو أدخل رمزه أنت.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onAdd,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('إضافة صديق'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FriendCard extends ConsumerWidget {
  const _FriendCard({
    required this.friendship,
    required this.name,
    required this.onRemove,
    required this.onNudge,
  });

  final Friendship friendship;
  final String name;
  final VoidCallback? onRemove;
  final ValueChanged<NudgeKind>? onNudge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(friendSummaryProvider(friendship.friendUid));
    final today = ref.watch(todayProvider);
    final theme = Theme.of(context);
    final s = summary.value;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final Widget details;
    if (summary.isLoading && s == null) {
      details = const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    } else if (s == null) {
      details = Text(
        summary.hasError
            ? 'تعذّر التحميل. اسحب للتحديث.'
            : 'لا يشارك وِرده الآن.',
        style: muted,
      );
    } else {
      final pages = s.pagesOn(today);
      final streak = s.streakOn(today);
      final goal = s.goalPages;
      final met = goal > 0 && pages >= goal;
      details = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            met
                ? 'أتمّ وِرد اليوم ($pages من $goal)'
                : 'وِرد اليوم: $pages من $goal',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 2),
          Text(
            'متتالية: ${daysText(streak)} · الأطول: ${daysText(s.longestStreak)}',
            style: muted,
          ),
        ],
      );
    }

    final pages = s?.pagesOn(today) ?? 0;
    final goal = s?.goalPages ?? 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 4, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProgressRing(
              value: goal > 0 ? pages / goal : 0,
              size: 56,
              stroke: 5,
              child: Text(
                '$pages',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if ((s?.streakOn(today) ?? 0) > 0) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.local_florist_outlined,
                          size: 18,
                          color: AppColors.gold,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  details,
                  const SizedBox(height: 4),
                  Builder(
                    builder: (context) {
                      // Wait for the summary: it decides nudge or cheer.
                      final loading = summary.isLoading && s == null;
                      final kind = nudgeKindFor(s, today);
                      return TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: onNudge == null || loading
                            ? null
                            : () => onNudge!(kind),
                        icon: Icon(nudgeIcon(kind), size: 18),
                        label: Text(nudgeButtonLabel(kind)),
                      );
                    },
                  ),
                ],
              ),
            ),
            PopupMenuButton<void>(
              tooltip: 'خيارات',
              enabled: onRemove != null,
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  onTap: onRemove,
                  child: const Text('إزالة الصديق'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog();

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = normalizeInviteCode(_ctl.text);
    return AlertDialog(
      title: const Text('إضافة صديق'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('أدخل رمز الدعوة الذي أرسله لك صديقك.'),
          const SizedBox(height: 12),
          Directionality(
            textDirection: TextDirection.ltr,
            child: TextField(
              controller: _ctl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (code != null) Navigator.pop(context, code);
              },
              decoration: const InputDecoration(
                hintText: 'ABCD-2345',
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: code == null ? null : () => Navigator.pop(context, code),
          child: const Text('إرسال الطلب'),
        ),
      ],
    );
  }
}

/// Name, whether friends see the wird, and a new invite code.
class _PrivacySheet extends ConsumerStatefulWidget {
  const _PrivacySheet({required this.profile});
  final FriendsProfile profile;

  @override
  ConsumerState<_PrivacySheet> createState() => _PrivacySheetState();
}

class _PrivacySheetState extends ConsumerState<_PrivacySheet> {
  late final _name = TextEditingController(text: widget.profile.name);
  late bool _sharing = widget.profile.sharing;
  bool _renewing = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _newCode() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رمز جديد؟'),
        content: const Text(
          'يتوقف الرمز الحالي عن العمل، ويبقى أصدقاؤك الحاليون كما هم.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('رمز جديد'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _renewing = true);
    try {
      await ref.read(friendsProfileProvider.notifier).newCode();
      if (mounted) Navigator.pop(context);
    } on FriendsException catch (e) {
      if (!mounted) return;
      setState(() => _renewing = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendsErrorText(e.error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = _name.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الخصوصية', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              maxLength: kMaxNameLength,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'الاسم الذي يراه أصدقاؤك',
                border: OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _sharing,
              onChanged: (v) => setState(() => _sharing = v),
              title: const Text('مشاركة وِردي'),
              subtitle: const Text(
                'صفحات اليوم والهدف والأيام المتتالية. إيقافها يحذف ما شاركته.',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _renewing ? null : _newCode,
              icon: const Icon(Icons.autorenew),
              label: const Text('رمز دعوة جديد'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: valid && !_renewing
                  ? () => Navigator.pop(
                      context,
                      widget.profile.copyWith(
                        name: _name.text.trim(),
                        sharing: _sharing,
                      ),
                    )
                  : null,
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}
