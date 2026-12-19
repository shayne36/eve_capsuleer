import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'calendar_data.dart';
import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'local_date.dart';
import 'mail_body.dart';
import 'pilot_access_prompt.dart';

const _cyan = Color(0xff83e7f3);
const _muted = Color(0xffb4c5d9);
const _panel = Color(0xff142338);
const _leads = {
  0: 'Off',
  15: '15 minutes',
  30: '30 minutes',
  60: '1 hour',
  1440: '1 day',
};
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

// Calendar keys represent civil dates in the display zone, independent of DST.
DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
String _month(DateTime d) => '${_months[d.month - 1]} ${d.year}';

class CalendarScreen extends StatelessWidget {
  const CalendarScreen(
    this.roster,
    this.pilot, {
    super.key,
    this.now = DateTime.now,
  });
  final CharacterRoster roster;
  final Pilot pilot;
  final DateTime Function() now;

  Widget prompt({
    String? error,
    VoidCallback? retry,
    VoidCallback? authorize,
  }) => PilotAccessPrompt(
    roster: roster,
    access: const {PilotAccess.calendar},
    icon: Icons.calendar_month_outlined,
    title: 'View upcoming events',
    description:
        'Select ${pilot.name} in EVE to read calendar invitations and event details. Your existing permissions are included. Reminders start off.',
    authorize: authorize ?? () => roster.connectCalendar(pilot),
    error: error,
    retry: retry,
  );

  @override
  Widget build(BuildContext context) =>
      roster.canRead(pilot, PilotAccess.calendar)
      ? _Calendar(this, key: ValueKey(pilot.id))
      : prompt();
}

class _Calendar extends StatefulWidget {
  const _Calendar(this.screen, {super.key});
  final CalendarScreen screen;
  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  static const channel = MethodChannel('eve_capsuleer/queue');
  CharacterRoster get roster => widget.screen.roster;
  Pilot get pilot => widget.screen.pilot;
  List<CalendarEvent>? get events => roster.calendars[pilot.id];
  bool get stale =>
      roster.esi.cache?.staleCategory(pilot.id, 'Calendar') == true;
  bool loading = false, saving = false, reconnect = false, agenda = false;
  DateTime? month, selected;
  int minutes = 0;
  String? error, warning;
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await reminders('calendarSettings');
      if (mounted) await refresh();
    });
    timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> reminders(
    String method, {
    int? lead,
    List<CalendarEvent>? data,
  }) async {
    if (lead != null) setState(() => saving = true);
    try {
      final reply = await channel.invokeMapMethod<String, dynamic>(method, {
        'id': pilot.id.toString(),
        'name': pilot.name,
        'minutes': ?lead,
        if (data != null) 'schedule': calendarSchedule(data),
      });
      if (!mounted || reply == null) return;
      minutes = reply['minutes'] as int? ?? minutes;
      warning = reply['message'] as String?;
    } on PlatformException {
      warning = 'Could not update reminders.';
    } on MissingPluginException {
      warning = 'Reminders require Android.';
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> refresh() async {
    if (loading || roster.busy || saving) return;
    setState(() {
      loading = true;
      error = null;
      reconnect = false;
    });
    try {
      final data = await roster.calendar(pilot);
      if (mounted && !stale) await reminders('calendarSync', data: data);
    } on SignInFailure catch (failure) {
      error = failure.message;
      reconnect = true;
    } catch (_) {
      error = events == null
          ? 'Could not load events.'
          : 'Refresh failed. Showing previous events.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void changeMonth(DateTime? target) => setState(() {
    month = target;
    selected = null;
  });

  @override
  Widget build(BuildContext context) {
    if (reconnect) {
      return widget.screen.prompt(
        error: error,
        retry: refresh,
        authorize: () async {
          await roster.connectCalendar(pilot);
          if (mounted && roster.error == null) await refresh();
        },
      );
    }
    final time = TimeMode.of(context);
    final now = widget.screen.now();
    final today = _day(time.convert(now));
    final current = DateTime.utc(today.year, today.month);
    final first = month ?? current;
    final groups = <DateTime, List<CalendarEvent>>{};
    final marked = <int>{};
    for (final event in events ?? const <CalendarEvent>[]) {
      if (!event.start.isAfter(now)) continue;
      final day = _day(time.convert(event.start));
      final sameMonth = day.month == first.month && day.year == first.year;
      if (sameMonth) marked.add(day.day);
      if (agenda || (sameMonth && (selected == null || day == selected))) {
        (groups[day] ??= []).add(event);
      }
    }
    final busy = loading || saving || roster.busy;
    final ready = events != null && !stale && error == null;
    return RefreshIndicator(
      onRefresh: refreshNow(refresh),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
        children: [
          Row(
            children: [
              for (final mode in [false, true])
                TextButton(
                  onPressed: () => setState(() {
                    agenda = mode;
                    selected = null;
                  }),
                  style: TextButton.styleFrom(
                    foregroundColor: mode == agenda ? _cyan : _muted,
                    backgroundColor: mode == agenda ? _panel : null,
                  ),
                  child: Text(mode ? 'Agenda' : 'Month'),
                ),
              const Spacer(),
              IconButton(
                tooltip: 'Refresh calendar',
                onPressed: busy ? null : refreshNow(refresh),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          Row(
            children: [
              Icon(
                minutes == 0
                    ? Icons.notifications_none
                    : Icons.notifications_active_outlined,
                color: _cyan,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(child: Text('Remind me')),
              DropdownButton<int>(
                value: minutes,
                items: [
                  for (final entry in _leads.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      enabled: ready || entry.key == 0,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: busy || (!ready && minutes == 0)
                    ? null
                    : (value) {
                        if (value != null) {
                          reminders(
                            'calendarConfigure',
                            lead: value,
                            data: events ?? [],
                          );
                        }
                      },
              ),
            ],
          ),
          Text(
            '${time.label}${minutes == 0 ? "" : " · Declined events excluded"}',
            style: const TextStyle(color: _muted, fontSize: 13),
          ),
          if (warning != null) Text(warning!),
          if (error != null) ...[
            Text(error!),
            TextButton(
              onPressed: busy ? null : refreshNow(refresh),
              child: const Text('Retry'),
            ),
          ],
          if (events != null) ...[
            if (!agenda)
              _MonthGrid(
                first: first,
                today: today,
                selected: selected,
                marked: marked,
                previous: first.isAfter(current)
                    ? () =>
                          changeMonth(DateTime.utc(first.year, first.month - 1))
                    : null,
                next: () =>
                    changeMonth(DateTime.utc(first.year, first.month + 1)),
                reset: () => changeMonth(null),
                select: (date) =>
                    setState(() => selected = selected == date ? null : date),
              ),
            const SizedBox(height: 12),
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  agenda
                      ? 'No upcoming events.'
                      : selected == null
                      ? 'No upcoming events this month.'
                      : 'No upcoming events on this day.',
                  style: const TextStyle(color: _muted),
                  textAlign: TextAlign.center,
                ),
              ),
            for (final group in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '${time.calendar(group.value.first.start)} ${group.key.year}',
                  style: const TextStyle(
                    color: _cyan,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final event in group.value)
                Card(
                  color: _panel,
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: Text(
                      time.clock(event.start),
                      style: const TextStyle(color: _cyan, fontSize: 15),
                    ),
                    title: Text(event.title),
                    subtitle: Text(
                      '${event.important ? "Important · " : ""}${event.status}',
                      style: const TextStyle(color: _muted),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: roster.busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _EventPage(roster, pilot, event),
                            ),
                          ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.first,
    required this.today,
    required this.selected,
    required this.marked,
    required this.previous,
    required this.next,
    required this.reset,
    required this.select,
  });
  final DateTime first, today;
  final DateTime? selected;
  final Set<int> marked;
  final VoidCallback? previous;
  final VoidCallback next, reset;
  final ValueChanged<DateTime> select;

  @override
  Widget build(BuildContext context) {
    final offset = first.weekday - 1;
    final count = DateTime.utc(first.year, first.month + 1, 0).day;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: previous,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                _month(first),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: next,
              icon: const Icon(Icons.chevron_right),
            ),
            TextButton(onPressed: reset, child: const Text('Today')),
          ],
        ),
        Material(
          color: _panel,
          borderRadius: BorderRadius.circular(12),
          child: Table(
            children: [
              TableRow(
                children: [
                  for (final name in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ),
                ],
              ),
              for (int i = 1 - offset; i <= count; i += 7)
                TableRow(
                  children: [
                    for (int day = i; day < i + 7; day++)
                      if (day < 1 || day > count)
                        const SizedBox.shrink()
                      else
                        cell(DateTime.utc(first.year, first.month, day)),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget cell(DateTime date) {
    final active = date == selected;
    final past = date.isBefore(today);
    final hasEvents = marked.contains(date.day);
    final color = active
        ? _panel
        : past
        ? Colors.white38
        : hasEvents
        ? _cyan
        : Colors.white;
    return Semantics(
      label: '${date.day} ${_month(date)}${hasEvents ? ", events" : ""}',
      button: true,
      selected: active,
      enabled: !past,
      child: InkWell(
        onTap: past ? null : () => select(date),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          decoration: BoxDecoration(
            color: active ? _cyan : null,
            borderRadius: BorderRadius.circular(12),
            border: date == today ? Border.all(color: _cyan) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: Text(
                  '${date.day}',
                  style: TextStyle(
                    color: color,
                    fontWeight: hasEvents ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: hasEvents ? color : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventPage extends StatefulWidget {
  const _EventPage(this.roster, this.pilot, this.event);
  final CharacterRoster roster;
  final Pilot pilot;
  final CalendarEvent event;
  @override
  State<_EventPage> createState() => _EventPageState();
}

class _EventPageState extends State<_EventPage> {
  Future<CalendarDetail> load() =>
      widget.roster.calendarDetail(widget.pilot, widget.event.id);
  late Future<CalendarDetail> detail = load();

  @override
  Widget build(BuildContext context) {
    final time = TimeMode.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Event details')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.roster,
          builder: (context, _) {
            if (widget.roster.active?.id != widget.pilot.id ||
                !widget.roster.canRead(widget.pilot, PilotAccess.calendar)) {
              return const Center(child: Text('Pilot unavailable.'));
            }
            return FutureBuilder(
              future: detail,
              builder: (context, snapshot) {
                final info = snapshot.data;
                final event = info ?? widget.event;
                return ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    Text(
                      widget.pilot.name,
                      style: const TextStyle(color: _muted),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      event.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 16),
                    Text(time.label, style: const TextStyle(color: _muted)),
                    Text(
                      time.timestamp(event.start),
                      style: const TextStyle(color: _cyan, fontSize: 18),
                    ),
                    if (info != null) ...[
                      Text(
                        'Ends ${time.timestamp(info.start.add(info.duration))} · ${info.duration.inMinutes} min',
                      ),
                      const SizedBox(height: 12),
                      Text('Organizer · ${info.owner}'),
                    ],
                    Text('Response · ${event.status}'),
                    const Divider(height: 32),
                    if (info != null)
                      if (info.description.trim().isEmpty)
                        const Text('No description.')
                      else
                        MailBody(info.description)
                    else if (snapshot.hasError) ...[
                      Text(
                        snapshot.error is SignInFailure
                            ? 'Refresh Calendar to reconnect this pilot.'
                            : 'Event details unavailable. The event may have changed.',
                      ),
                      TextButton(
                        onPressed: widget.roster.busy
                            ? null
                            : () => setState(() => detail = load()),
                        child: const Text('Retry'),
                      ),
                    ] else
                      const LinearProgressIndicator(),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
