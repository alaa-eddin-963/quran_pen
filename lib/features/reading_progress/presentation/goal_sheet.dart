import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/app_settings.dart';
import '../domain/reading_tracker.dart';
import 'progress_format.dart';

Future<void> showGoalSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (_) => const _GoalSheet(),
);

class _GoalSheet extends ConsumerStatefulWidget {
  const _GoalSheet();

  @override
  ConsumerState<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends ConsumerState<_GoalSheet> {
  static const _pagePresets = [1, 2, 5, 10, 20];
  static const _juzPresets = [1, 2, 3, 5];

  late GoalUnit _unit;
  late int _amount;
  bool _custom = false;
  final _customCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _unit = s.goalUnit;
    _amount = s.goalAmount;
    _custom = !_presets.contains(_amount);
    if (_custom) _customCtl.text = '$_amount';
  }

  @override
  void dispose() {
    _customCtl.dispose();
    super.dispose();
  }

  List<int> get _presets => _unit == GoalUnit.juz ? _juzPresets : _pagePresets;
  int get _max => _unit == GoalUnit.juz ? 30 : 604;

  int? get _value {
    if (!_custom) return _amount;
    final v = int.tryParse(_customCtl.text.trim());
    return v == null || v < 1 || v > _max ? null : v;
  }

  String _label(int n) => _unit == GoalUnit.juz
      ? (n == 1 ? 'جزء' : '$n أجزاء')
      : (n == 1 ? 'صفحة' : '$n صفحات');

  void _save() {
    final v = _value;
    if (v == null) return;
    final s = ref.read(settingsProvider);
    ref
        .read(settingsProvider.notifier)
        .update(s.copyWith(goalUnit: _unit, goalAmount: v));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final v = _value;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('وِردك اليومي', style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            'اختر مقداراً يناسبك، ويمكنك تغييره متى شئت.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          SegmentedButton<GoalUnit>(
            segments: const [
              ButtonSegment(value: GoalUnit.pages, label: Text('صفحات يومياً')),
              ButtonSegment(value: GoalUnit.juz, label: Text('أجزاء يومياً')),
            ],
            selected: {_unit},
            onSelectionChanged: (u) => setState(() {
              _unit = u.first;
              _custom = false;
              _amount = _presets.first;
            }),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _presets)
                ChoiceChip(
                  label: Text(_label(p)),
                  selected: !_custom && _amount == p,
                  onSelected: (_) => setState(() {
                    _custom = false;
                    _amount = p;
                  }),
                ),
              ChoiceChip(
                label: const Text('مقدار آخر'),
                selected: _custom,
                onSelected: (_) => setState(() => _custom = true),
              ),
            ],
          ),
          if (_custom) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _customCtl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: _unit == GoalUnit.juz
                    ? 'عدد الأجزاء (1–30)'
                    : 'عدد الصفحات (1–604)',
                errorText: _customCtl.text.isNotEmpty && v == null
                    ? 'أدخل رقماً بين 1 و $_max'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
          ],
          const SizedBox(height: 12),
          if (v != null)
            Text(
              _unit == GoalUnit.juz
                  ? 'يعادل نحو ${pagesText(goalToPages(v, juz: true))} '
                        '(الجزء ≈ $kPagesPerJuz صفحة في مصحف المدينة)'
                  : 'إتمام المصحف في نحو ${(604 / v).ceil()} يوماً',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: v == null ? null : _save,
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}
