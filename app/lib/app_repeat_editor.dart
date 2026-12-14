import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'l10n.dart';

DateTime _koreanTime(DateTime value) =>
    value.toUtc().add(const Duration(hours: 9));

DateTime _addMonths(DateTime date, int months) {
  final month = DateTime.utc(date.year, date.month + months);
  final lastDay = DateTime.utc(month.year, month.month + 1, 0).day;
  return DateTime.utc(
    month.year,
    month.month,
    math.min(date.day, lastDay),
    date.hour,
    date.minute,
    date.second,
    date.millisecond,
    date.microsecond,
  );
}

String _koreanDate(DateTime date) => date.toIso8601String().split('T').first;

class AppRepeat {
  const AppRepeat({this.frequency, this.count = 1, this.dates = const []});
  final String? frequency;
  // Repeats after the original activity. The API counts the original as a slot.
  final int count;
  final List<DateTime> dates;

  bool get enabled => frequency != null;
  bool get custom => frequency == 'custom';
  int? get occurrenceCount => custom || !enabled ? null : count + 1;
  List<String>? get requestedDates =>
      custom ? dates.map(_koreanDate).toList() : null;

  List<DateTime> slots(DateTime start) {
    final first = _koreanTime(start);
    if (!enabled) return [first];
    if (custom) {
      return [
        first,
        for (final date in dates)
          DateTime.utc(
            date.year,
            date.month,
            date.day,
            first.hour,
            first.minute,
            first.second,
            first.millisecond,
            first.microsecond,
          ),
      ]..sort();
    }
    final days = switch (frequency) {
      'daily' => 1,
      'weekly' => 7,
      'biweekly' => 14,
      _ => null,
    };
    if (days != null) {
      return List.generate(
        count + 1,
        (index) => first.add(Duration(days: index * days)),
      );
    }
    final monthly = [first];
    for (var month = 1; monthly.length <= count && month <= 24; month++) {
      final date = _addMonths(first, month);
      if (date.day == first.day) monthly.add(date);
    }
    return monthly;
  }

  bool fits(DateTime start, DateTime end, int levelLimit) {
    if (!enabled) return true;
    final first = _koreanTime(start);
    final duration = end.difference(start);
    final planned = slots(start);
    if (!start.isAfter(DateTime.now()) ||
        duration <= Duration.zero ||
        duration > const Duration(days: 7) ||
        planned.length < 2 ||
        planned.length > levelLimit ||
        planned.length > (custom ? 5 : 9) ||
        planned.first != first ||
        planned.last.add(duration).isAfter(_addMonths(first, 2))) {
      return false;
    }
    for (var index = 1; index < planned.length; index++) {
      if (_koreanDate(planned[index]) == _koreanDate(first) ||
          planned[index].difference(planned[index - 1]) < duration) {
        return false;
      }
    }
    return true;
  }
}

class AppRepeatEditor extends StatelessWidget {
  const AppRepeatEditor({
    required this.value,
    required this.start,
    required this.end,
    required this.levelLimit,
    required this.onChanged,
    super.key,
  });

  final AppRepeat value;
  final DateTime start;
  final DateTime end;
  final int levelLimit;
  final ValueChanged<AppRepeat> onChanged;

  static const _frequencies = <String?, String>{
    null: 'appRepeatNone',
    'daily': 'appRepeatDaily',
    'weekly': 'appRepeatWeekly',
    'biweekly': 'appRepeatBiweekly',
    'monthly': 'appRepeatMonthly',
    'custom': 'appRepeatCustom',
  };

  List<DateTime> _availableDates() {
    final first = _koreanTime(start);
    final startDay = DateTime.utc(first.year, first.month, first.day);
    return [
          for (var index = 1; index <= 62; index++)
            startDay.add(Duration(days: index)),
        ]
        .where(
          (date) =>
              !value.dates.contains(date) &&
              AppRepeat(
                frequency: 'custom',
                dates: [...value.dates, date],
              ).fits(start, end, levelLimit),
        )
        .toList();
  }

  Future<void> _pickDate(BuildContext context, List<DateTime> available) async {
    final selected = await showDatePicker(
      context: context,
      firstDate: available.first,
      lastDate: available.last,
      initialDate: available.first,
      selectableDayPredicate: (day) =>
          available.contains(DateTime.utc(day.year, day.month, day.day)),
    );
    if (selected != null && context.mounted) {
      final picked = DateTime.utc(selected.year, selected.month, selected.day);
      onChanged(
        AppRepeat(frequency: 'custom', dates: [...value.dates, picked]..sort()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final remaining = math.max(0, math.min(8, levelLimit - 1));
    final available = value.custom ? _availableDates() : const <DateTime>[];
    final counts = [
      for (var count = 1; count <= remaining; count++)
        if (AppRepeat(
          frequency: value.frequency,
          count: count,
        ).fits(start, end, levelLimit))
          count,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('appRepeatTitle'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 7),
        if (remaining == 0) ...[
          Text(context.tr('appRepeatLocked')),
          if (value.enabled)
            TextButton(
              onPressed: () => onChanged(const AppRepeat()),
              child: Text(context.tr('appRepeatNone')),
            ),
        ]
        else ...[
          Wrap(
            spacing: 7,
            runSpacing: 4,
            children: [
              for (final entry in _frequencies.entries)
                ChoiceChip(
                  label: Text(context.tr(entry.value)),
                  selected: value.frequency == entry.key,
                  onSelected: (_) {
                    if (value.frequency != entry.key) {
                      onChanged(AppRepeat(frequency: entry.key));
                    }
                  },
                ),
            ],
          ),
          if (value.enabled) ...[
            const SizedBox(height: 5),
            Text(
              context.tr('appRepeatLimit').replaceAll('{count}', '$remaining'),
            ),
            if (value.custom) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final day in value.dates)
                    InputChip(
                      label: Text(_koreanDate(day)),
                      onDeleted: () => onChanged(
                        AppRepeat(
                          frequency: 'custom',
                          dates: value.dates
                              .where((date) => date != day)
                              .toList(),
                        ),
                      ),
                    ),
                ],
              ),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(context.tr('appRepeatAddDate')),
                onPressed: available.isEmpty
                    ? null
                    : () => _pickDate(context, available),
              ),
            ] else if (counts.isNotEmpty)
              Wrap(
                spacing: 7,
                children: [
                  for (final count in counts)
                    ChoiceChip(
                      label: Text(
                        context
                            .tr('appRepeatCount')
                            .replaceAll('{count}', '$count'),
                      ),
                      selected: value.count == count,
                      onSelected: (_) => onChanged(
                        AppRepeat(frequency: value.frequency, count: count),
                      ),
                    ),
                ],
              ),
            if (!value.fits(start, end, levelLimit))
              Text(
                context.tr(
                  value.custom && value.dates.isEmpty
                      ? 'appRepeatPickDates'
                      : 'appRepeatInvalid',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ],
      ],
    );
  }
}
