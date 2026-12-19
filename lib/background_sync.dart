import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'calendar_data.dart';
import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'local_date.dart';
import 'mail_data.dart';
import 'planetary_data.dart';
import 'queue_tools.dart';

const _channel = MethodChannel('eve_capsuleer/background');
final _changes = ValueNotifier<int>(0);

Future<Map<String, Object>> queueBatch(
  CharacterRoster roster, {
  bool headless = false,
  Map<int, Future<List<Training>?>>? published,
}) async {
  final planets = <Pilot, PlanetaryReport?>{};
  final mail = <Pilot, MailPage?>{};
  final calendars = <Pilot, List<CalendarEvent>?>{};
  final rows = await withCacheMode(
    CacheMode.sync,
    () => roster.refreshQueues(
      headless: headless,
      planetUpdates: planets,
      mailUpdates: mail,
      calendarUpdates: calendars,
    ),
  );
  if (rows == null) return {'busy': true};
  for (final pilot in rows.keys) {
    final request = roster.summaries[pilot.id]?.queue;
    if (request != null) published?[pilot.id] = request;
  }
  return {
    'total': roster.pilots.length,
    'queues': [for (final row in rows.entries) queueUpdate(row.key, row.value)],
    'mailTotal': mail.length,
    'calendarTotal': calendars.length,
    'calendars': [
      for (final row in calendars.entries)
        if (row.value case final events?)
          {
            'id': row.key.id.toString(),
            'name': row.key.name,
            'schedule': calendarSchedule(events),
          },
    ],
    'mail': [
      for (final row in mail.entries)
        if (row.value case final page?) page.alertData(row.key.id),
    ],
    'planetTotal': planets.length,
    'planetUpdated': planets.values
        .where(
          (r) => r != null && r.colonies.every((c) => c.extractors != null),
        )
        .length,
    'planets': [
      for (final row in planets.entries)
        if (row.value case final report?)
          {
            'id': row.key.id.toString(),
            'name': row.key.name,
            'schedule': report.schedule,
          },
    ],
  };
}

Future<void> attachSync(
  CharacterRoster roster,
  Map<int, Future<List<Training>?>> published,
) {
  if (!Platform.isAndroid) return roster.load();
  _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'run':
        return queueBatch(roster, published: published);
      case 'cancel':
        roster.cancelQueueSync();
        return null;
      case 'changed':
        _changes.value++;
        return null;
      default:
        throw MissingPluginException();
    }
  });
  // Stay busy while a cold worker finishes saving rotated refresh tokens.
  return roster.load(beforeRead: _channel.invokeMethod<void>('ready'));
}

void detachSync() => _channel.setMethodCallHandler(null);

Future<void> runWorker(CharacterRoster roster) async {
  Map<String, Object> result;
  try {
    await roster.load(queuesOnly: true);
    result = roster.ready
        ? await queueBatch(roster, headless: true)
        : {'failed': true};
  } catch (_) {
    result = {'failed': true};
  }
  await _channel.invokeMethod<void>('complete', result);
}

class SyncSettings extends StatefulWidget {
  const SyncSettings({super.key});

  @override
  State<SyncSettings> createState() => _SyncSettingsState();
}

class _SyncSettingsState extends State<SyncSettings>
    with WidgetsBindingObserver {
  Map<String, dynamic>? settings;
  bool saving = false;
  bool failed = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changes.addListener(read);
    read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.removeListener(read);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) read();
  }

  void read() => update();

  Future<void> update({int? minutes, bool? wifiOnly}) async {
    if (saving) return;
    final request = ++generation;
    final write = minutes != null || wifiOnly != null;
    if (write) setState(() => saving = true);
    try {
      final reply = await _channel.invokeMapMethod<String, dynamic>(
        write ? 'configure' : 'settings',
        write
            ? {
                'minutes': minutes ?? settings!['minutes'],
                'wifiOnly': wifiOnly ?? settings!['wifiOnly'],
              }
            : null,
      );
      if (request != generation) return;
      settings = reply;
      failed = reply == null;
    } on PlatformException {
      failed = true;
    } on MissingPluginException {
      failed = true;
    } finally {
      if (mounted && request == generation) setState(() => saving = false);
    }
  }

  String status(Map<String, dynamic> data) {
    if (data['pilots'] == 0) return 'Sign in a pilot to start syncing.';
    if (data['scheduled'] != true) {
      return 'Could not schedule sync. Try saving the interval again.';
    }
    if (data['running'] == true) {
      return 'Updating queues, colonies, calendars and mail…';
    }
    final at = data['lastAttempt'] as int;
    if (at == 0) return 'Waiting for the first background sync.';
    final time = TimeMode.of(context)
        .timestamp(DateTime.fromMillisecondsSinceEpoch(at));
    final updated = data['updated'] as int;
    final total = data['total'] as int;
    final count = total == 1 ? '1 pilot' : '$total pilots';
    final planetTotal = data['planetTotal'] as int? ?? 0;
    final planetUpdated = data['planetUpdated'] as int? ?? 0;
    final mailTotal = data['mailTotal'] as int? ?? 0;
    final mailUpdated = data['mailUpdated'] as int? ?? 0;
    final calendarTotal = data['calendarTotal'] as int? ?? 0;
    final calendarUpdated = data['calendarUpdated'] as int? ?? 0;
    return [
      'Last run · $time',
      'Training queues · $updated of $count updated.',
      if (mailTotal > 0) 'EVE Mail · $mailUpdated of $mailTotal checked.',
      if (calendarTotal > 0)
        'Calendar · $calendarUpdated of $calendarTotal checked.',
      if (planetTotal > 0)
        'Planetary Industry · $planetUpdated of $planetTotal fully updated.',
      if (updated < total ||
          planetUpdated < planetTotal ||
          calendarUpdated < calendarTotal)
        'Previous schedules kept for unavailable data.',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final data = settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        Text('Background sync', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text(
          'Refresh training queues, authorized planetary colonies, calendars and mail headers, including widget and alert schedules.',
        ),
        if (data != null) ...[
          const SizedBox(height: 16),
          const Text('Refresh interval'),
          DropdownButton<int>(
            isExpanded: true,
            value: data['minutes'] as int,
            items: [
              for (final option in const {
                15: '15 minutes',
                30: '30 minutes',
                60: '1 hour',
                360: '6 hours',
              }.entries)
                DropdownMenuItem(value: option.key, child: Text(option.value)),
            ],
            onChanged: saving ? null : (value) => update(minutes: value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Wi-Fi only'),
            subtitle: const Text('Applies to automatic updates only.'),
            value: data['wifiOnly'] as bool,
            onChanged: saving ? null : (value) => update(wifiOnly: value),
          ),
          Text(status(data), style: const TextStyle(color: Color(0xff88e5f3))),
          const SizedBox(height: 8),
          const Text(
            'Android may delay updates to save battery or wait for a connection.',
            style: TextStyle(color: Color(0xffb4c5d9)),
          ),
        ],
        if (failed)
          TextButton(
            onPressed: read,
            child: const Text('Sync settings unavailable. Retry'),
          ),
      ],
    );
  }
}
