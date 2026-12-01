import 'package:flutter/material.dart';

import 'activity_text.dart';
import 'adaptive_layout.dart';
import 'browse_regions.dart';
import 'event_service.dart';
import 'l10n.dart';

const _seoulOffset = Duration(hours: 9);

class ActivityCalendarPage extends StatefulWidget {
  const ActivityCalendarPage({required this.openEvent, super.key});

  final Future<void> Function(BuildContext, String) openEvent;

  @override
  State<ActivityCalendarPage> createState() => _ActivityCalendarPageState();
}

class _ActivityCalendarPageState extends State<ActivityCalendarPage> {
  late DateTime _month;
  BrowseRegion _region = (city: null, district: null, ward: null);
  late Future<List<AdministrativeRegion>> _regions;
  final _events = <String, Map<String, dynamic>>{};
  String? _cursor;
  int _request = 0;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now().toUtc().add(_seoulOffset);
    _month = DateTime.utc(today.year, today.month);
    _regions = RegionService.load();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (append && (_loading || _cursor == null)) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
      if (!append) {
        _events.clear();
        _cursor = null;
      }
    });
    try {
      final page = await EventService.list(
        city: _region.city,
        district: _region.ward ?? _region.district,
        from: _month.subtract(_seoulOffset),
        to: DateTime.utc(
          _month.year,
          _month.month + 1,
        ).subtract(_seoulOffset + const Duration(microseconds: 1)),
        cursor: append ? _cursor : null,
        recommended: true,
      );
      if (!mounted || request != _request) return;
      setState(() {
        for (final item in page.items) {
          if (item['id'] case final String id) _events[id] = item;
        }
        _cursor = page.hasMore ? page.nextCursor : null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _stepMonth(int delta) {
    _month = DateTime.utc(_month.year, _month.month + delta);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final format = MaterialLocalizations.of(context);
    final days =
        <
          DateTime,
          List<({String id, Map<String, dynamic> data, DateTime start})>
        >{};
    for (final entry in _events.entries) {
      final start = DateTime.tryParse(
        entry.value['starts_at']?.toString() ?? '',
      )?.toUtc().add(_seoulOffset);
      if (start == null) continue;
      final day = DateTime.utc(start.year, start.month, start.day);
      days.putIfAbsent(day, () => []).add((
        id: entry.key,
        data: entry.value,
        start: start,
      ));
    }
    final dates = days.keys.toList()..sort();
    return AdaptiveContent(
      child: Scaffold(
        appBar: AppBar(title: Text(context.tr('activityCalendar'))),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => _stepMonth(-1),
                    tooltip: context.tr('calendarPreviousMonth'),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      format.formatMonthYear(_month),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _stepMonth(1),
                    tooltip: context.tr('calendarNextMonth'),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<AdministrativeRegion>>(
                future: _regions,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return TextButton(
                      onPressed: () =>
                          setState(() => _regions = RegionService.load()),
                      child: Text(context.tr('reloadBrowseCatalogs')),
                    );
                  }
                  return BrowseRegionFields(
                    regions: snapshot.data ?? const [],
                    value: _region,
                    onChanged: (region) {
                      _region = region;
                      _load();
                    },
                  );
                },
              ),
              const SizedBox(height: 14),
              Text(
                context.tr('calendarKoreaTime'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final day in dates) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    format.formatFullDate(day),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final item
                    in days[day]!..sort((a, b) => a.start.compareTo(b.start)))
                  Card(
                    child: ListTile(
                      title: Text(
                        activityText(
                          context,
                          item.data,
                          'title',
                          item.data['title']?.toString() ?? '',
                        ),
                      ),
                      subtitle: Text(
                        [
                          format.formatTimeOfDay(
                            TimeOfDay.fromDateTime(item.start),
                          ),
                          if (item.data['district_name'] case final String name)
                            name,
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.openEvent(context, item.id),
                    ),
                  ),
              ],
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_failed || _cursor != null)
                TextButton(
                  onPressed: () => _load(append: _cursor != null),
                  child: Text(context.tr(_failed ? 'retry' : 'loadMore')),
                )
              else if (dates.isEmpty)
                Text(context.tr('calendarEmpty')),
            ],
          ),
        ),
      ),
    );
  }
}
