import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../reading_progress/data/reading_providers.dart';
import '../../reading_progress/domain/reading_day.dart';
import '../../reading_progress/presentation/progress_format.dart';
import '../../reading_progress/presentation/widgets/progress_widgets.dart';
import '../data/friends_providers.dart';
import '../data/friends_store.dart';
import '../domain/challenge.dart';
import '../domain/friend_summary.dart';
import 'friends_format.dart';

/// Shared challenges on the Friends screen: invitations, the challenges the
/// reader is in, and starting a new one.
class ChallengesSection extends ConsumerWidget {
  const ChallengesSection({
    super.key,
    required this.uid,
    required this.myName,
    required this.friends,
    required this.busy,
    required this.run,
  });

  final String uid;
  final String myName;

  /// Accepted friends (the ones who can be invited).
  final List<Friendship> friends;
  final bool busy;

  /// Runs an action with the screen's busy indicator and error messages.
  final Future<void> Function(Future<void> Function() body) run;

  FriendsStore _store(WidgetRef ref) => ref.read(friendsStoreProvider);

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final plan = await showModalBottomSheet<_ChallengePlan>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _NewChallengeSheet(
        friends: friends,
        defaultGoal: ref
            .read(dailyGoalPagesProvider)
            .clamp(1, kChallengeMaxGoal),
        today: ref.read(todayProvider),
      ),
    );
    if (plan == null) return;
    await run(
      () => _store(ref).createChallenge(
        uid,
        myName,
        goalPages: plan.goalPages,
        startDay: plan.startDay,
        days: plan.days,
        friends: plan.friends,
      ),
    );
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, Challenge c) async {
    final ends = c.creator == uid;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ends ? 'حذف التحدي؟' : 'مغادرة التحدي؟'),
        content: Text(
          ends
              ? 'أنت من بدأ هذا التحدي، فحذفه ينهيه للجميع.'
              : 'تُحذف صفحاتك من التحدي ويكمل الآخرون بدونك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ends ? 'حذف' : 'مغادرة'),
          ),
        ],
      ),
    );
    if (ok == true) await run(() => _store(ref).leaveChallenge(uid, c));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final all = ref.watch(challengesProvider).value ?? const <Challenge>[];
    final invites = ref.watch(challengeInvitesProvider);
    // Active first, then upcoming, then finished.
    int rank(Challenge c) => switch (c.phaseOn(today)) {
      ChallengePhase.active => 0,
      ChallengePhase.upcoming => 1,
      ChallengePhase.finished => 2,
    };
    final mine =
        [
          for (final c in all)
            if (c.joined.contains(uid) && c.visibleOn(today)) c,
        ]..sort((a, b) {
          final r = rank(a).compareTo(rank(b));
          return r != 0 ? r : a.startDay.compareTo(b.startDay);
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SectionTitle(
          'تحديات الوِرد',
          trailing: TextButton.icon(
            onPressed: busy || friends.isEmpty
                ? null
                : () => _create(context, ref),
            icon: const Icon(Icons.add),
            label: const Text('تحدٍّ جديد'),
          ),
        ),
        for (final c in invites)
          _InviteCard(
            challenge: c,
            today: today,
            onJoin: busy
                ? null
                : () => run(() => _store(ref).joinChallenge(uid, myName, c)),
            onDecline: busy
                ? null
                : () => run(() => _store(ref).leaveChallenge(uid, c)),
          ),
        if (mine.isEmpty && invites.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              friends.isEmpty
                  ? 'أضف صديقاً أولاً، ثم تحدّيا معاً: عدد من الصفحات كل يوم لأيام معدودة.'
                  : 'ادعُ أصدقاءك إلى تحدٍّ: عدد من الصفحات كل يوم لأيام معدودة، معاً.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        for (final c in mine)
          _ChallengeCard(
            challenge: c,
            uid: uid,
            today: today,
            onLeave: busy ? null : () => _leave(context, ref, c),
          ),
      ],
    );
  }
}

/// "10 صفحات يومياً · 7 أيام".
String challengeTitle(Challenge c) =>
    '${pagesText(c.goalPages)} يومياً · ${daysText(c.days)}';

class _InviteCard extends StatelessWidget {
  const _InviteCard({
    required this.challenge,
    required this.today,
    required this.onJoin,
    required this.onDecline,
  });

  final Challenge challenge;
  final String today;
  final VoidCallback? onJoin;
  final VoidCallback? onDecline;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final theme = Theme.of(context);
    final from = c.nameOf(c.creator).isEmpty ? 'صديقك' : c.nameOf(c.creator);
    final when = c.phaseOn(today) == ChallengePhase.upcoming
        ? 'يبدأ ${shortDate(c.startDay)}'
        : 'بدأ ${shortDate(c.startDay)}، وينتهي ${shortDate(c.endDay)}';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.emoji_events_outlined, color: AppColors.gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$from يدعوك إلى تحدٍّ',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(challengeTitle(c)),
            Text(when, style: theme.textTheme.bodySmall),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: onDecline, child: const Text('رفض')),
                  FilledButton(onPressed: onJoin, child: const Text('انضمام')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({
    required this.challenge,
    required this.uid,
    required this.today,
    required this.onLeave,
  });

  final Challenge challenge;
  final String uid;
  final String today;
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final phase = c.phaseOn(today);
    final status = switch (phase) {
      ChallengePhase.upcoming => 'يبدأ ${shortDate(c.startDay)}',
      ChallengePhase.active =>
        'اليوم ${c.dayNumberOn(today)} من ${c.days} · ينتهي ${shortDate(c.endDay)}',
      ChallengePhase.finished => 'انتهى ${shortDate(c.endDay)}',
    };
    // The reader first, then the others who joined.
    final players = [
      if (c.joined.contains(uid)) uid,
      for (final m in c.members)
        if (m != uid && c.joined.contains(m)) m,
    ];
    final waiting = [
      for (final m in c.members)
        if (!c.joined.contains(m)) c.nameOf(m),
    ].where((n) => n.isNotEmpty).toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  phase == ChallengePhase.finished
                      ? Icons.flag_outlined
                      : Icons.emoji_events_outlined,
                  color: AppColors.gold,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        challengeTitle(c),
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(status, style: muted),
                    ],
                  ),
                ),
                PopupMenuButton<void>(
                  tooltip: 'خيارات التحدي',
                  enabled: onLeave != null,
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      onTap: onLeave,
                      child: Text(
                        c.creator == uid ? 'حذف التحدي' : 'مغادرة التحدي',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final p in players)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12, bottom: 10),
                child: _PlayerRow(
                  challenge: c,
                  uid: p,
                  name: p == uid
                      ? 'أنت'
                      : (c.nameOf(p).isEmpty ? 'صديق' : c.nameOf(p)),
                  today: today,
                ),
              ),
            if (waiting.isNotEmpty && phase != ChallengePhase.finished)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Text('بانتظار: ${waiting.join('، ')}', style: muted),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.challenge,
    required this.uid,
    required this.name,
    required this.today,
  });

  final Challenge challenge;
  final String uid;
  final String name;
  final String today;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final theme = Theme.of(context);
    final colors = ProgressColors.of(context);
    final met = c.daysMet(uid);
    final done =
        c.phaseOn(today) == ChallengePhase.finished && c.completedBy(uid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (done) ...[
              Icon(Icons.emoji_events, size: 16, color: colors.complete),
              const SizedBox(width: 4),
            ],
            Text('أتمّ $met من ${c.days}', style: theme.textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final d in c.dayKeys)
              _DayDot(
                state: c.stateOf(uid, d, today),
                tooltip: '${shortDate(d)}: ${pagesText(c.pagesOf(uid, d))}',
              ),
          ],
        ),
      ],
    );
  }
}

/// One challenge day. Like the reading calendar, state is never colour
/// only: met is a filled disc, partial a smaller disc, today a ring.
class _DayDot extends StatelessWidget {
  const _DayDot({required this.state, required this.tooltip});
  final ChallengeDayState state;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = ProgressColors.of(context);
    final (fill, border) = switch (state) {
      ChallengeDayState.met => (colors.complete, colors.complete),
      ChallengeDayState.partial => (colors.partial, colors.partial),
      ChallengeDayState.missed => (
        scheme.surfaceContainerHighest,
        scheme.surfaceContainerHighest,
      ),
      ChallengeDayState.today => (Colors.transparent, colors.complete),
      ChallengeDayState.future => (Colors.transparent, scheme.outlineVariant),
    };
    final inner = state == ChallengeDayState.partial ? 8.0 : 14.0;
    return Tooltip(
      message: tooltip,
      child: SizedBox.square(
        dimension: 14,
        child: Center(
          child: Container(
            width: inner,
            height: inner,
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: Border.all(color: border, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _ChallengePlan = ({
  int goalPages,
  int days,
  String startDay,
  Map<String, String> friends,
});

class _NewChallengeSheet extends StatefulWidget {
  const _NewChallengeSheet({
    required this.friends,
    required this.defaultGoal,
    required this.today,
  });

  final List<Friendship> friends;
  final int defaultGoal;
  final String today;

  @override
  State<_NewChallengeSheet> createState() => _NewChallengeSheetState();
}

class _NewChallengeSheetState extends State<_NewChallengeSheet> {
  late final _goal = TextEditingController(text: '${widget.defaultGoal}');
  int _days = 7;
  bool _tomorrow = false;
  final _picked = <String>{};

  @override
  void dispose() {
    _goal.dispose();
    super.dispose();
  }

  int? get _goalPages {
    final n = int.tryParse(_goal.text.trim());
    return n == null || n < 1 || n > kChallengeMaxGoal ? null : n;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final goal = _goalPages;
    final full = _picked.length >= kChallengeMaxMembers - 1;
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
            Text('تحدٍّ جديد', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _goal,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'صفحات كل يوم',
                border: const OutlineInputBorder(),
                errorText: goal == null ? 'من 1 إلى $kChallengeMaxGoal' : null,
              ),
            ),
            const SizedBox(height: 16),
            Text('المدة', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final d in kChallengeLengths)
                  ChoiceChip(
                    label: Text(daysText(d)),
                    selected: _days == d,
                    onSelected: (_) => setState(() => _days = d),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('البداية', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('اليوم'),
                  selected: !_tomorrow,
                  onSelected: (_) => setState(() => _tomorrow = false),
                ),
                ChoiceChip(
                  label: const Text('غداً'),
                  selected: _tomorrow,
                  onSelected: (_) => setState(() => _tomorrow = true),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'مع من؟ (حتى ${kChallengeMaxMembers - 1} أصدقاء)',
              style: theme.textTheme.labelLarge,
            ),
            for (final f in widget.friends)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _picked.contains(f.friendUid),
                onChanged: !_picked.contains(f.friendUid) && full
                    ? null
                    : (v) => setState(
                        () => v == true
                            ? _picked.add(f.friendUid)
                            : _picked.remove(f.friendUid),
                      ),
                title: Text(
                  f.friendName.isEmpty ? 'صديق' : f.friendName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: goal == null || _picked.isEmpty
                  ? null
                  : () => Navigator.pop<_ChallengePlan>(context, (
                      goalPages: goal,
                      days: _days,
                      startDay: _tomorrow
                          ? addDays(widget.today, 1)
                          : widget.today,
                      friends: {
                        for (final f in widget.friends)
                          if (_picked.contains(f.friendUid))
                            f.friendUid: f.friendName,
                      },
                    )),
              child: const Text('ابدأ التحدي'),
            ),
          ],
        ),
      ),
    );
  }
}
