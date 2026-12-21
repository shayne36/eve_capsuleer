import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';
import 'skill_groups.dart';

const _channel = MethodChannel('eve_capsuleer/queue');

String queueSnapshot(List<Training> queue) => jsonEncode([
  for (final s in queue)
    {
      'title':
          '${skillCatalog[s.id]?.name ?? 'Skill #${s.id}'} · Level ${s.level}',
      'start': s.start?.millisecondsSinceEpoch,
      'end': s.finish?.millisecondsSinceEpoch,
    },
]);

Map<String, String> queueUpdate(Pilot pilot, List<Training> rows) => {
  'id': pilot.id.toString(),
  'name': pilot.name,
  'queue': queueSnapshot(rows),
};

Future<void> syncQueueTools(
  CharacterRoster roster, {
  Map<int, Future<List<Training>?>>? published,
}) async {
  if (!roster.ready || roster.busy || roster.syncingQueues) return;
  final active = roster.active;
  final pilots = roster.pilots.toList();
  Future<List<Training>?>? request(Pilot pilot) => pilot == roster.active
      ? roster.training
      : roster.summaries[pilot.id]?.queue;
  final pending = {for (final pilot in pilots) pilot: request(pilot)};
  published?.removeWhere((id, _) => !pilots.any((p) => p.id == id));
  try {
    await _channel.invokeMethod<void>('roster', {
      'ids': pilots.map((p) => p.id.toString()).toList(),
      'active': active?.id.toString(),
    });
    await Future.wait(
      pilots.map((pilot) async {
        final future = pending[pilot];
        if (future == null || published?[pilot.id] == future) return;
        final rows = await future;
        if (roster.esi.cache?.stale(pilot.id, 'skillqueue') == true) return;
        // Ignore requests superseded by a refresh, removal or pilot switch.
        if (rows == null ||
            request(pilot) != future ||
            (pilot == active && roster.active != active) ||
            published?[pilot.id] == future) {
          return;
        }
        published?[pilot.id] = future;
        try {
          await _channel.invokeMethod<void>('sync', queueUpdate(pilot, rows));
        } catch (_) {
          // Allow retry without clearing a newer request for this pilot.
          if (published?[pilot.id] == future) published?.remove(pilot.id);
          rethrow;
        }
      }),
    );
  } on MissingPluginException {
    // Flutter widget tests have no Android host.
  } on PlatformException {
    // Android companion features must not interrupt ESI refreshes.
  }
}

class QueueTools extends StatefulWidget {
  const QueueTools(this.roster, {super.key});
  final CharacterRoster roster;
  @override
  State<QueueTools> createState() => _QueueToolsState();
}

class _QueueToolsState extends State<QueueTools> {
  int minutes = 0;
  bool completion = false, busy = false;
  String? message;
  String? get id => widget.roster.active?.id.toString();
  @override
  void initState() {
    super.initState();
    if (id != null) update('settings');
  }

  Future<void> update(String method, {int? lead, bool? each}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final reply = await _channel.invokeMapMethod<String, dynamic>(method, {
        'id': id,
        'minutes': lead ?? minutes,
        'completion': each ?? completion,
      });
      if (!mounted || reply == null) return;
      minutes = reply['minutes'] as int? ?? minutes;
      completion = reply['completion'] as bool? ?? completion;
      message = reply['message'] as String?;
    } on PlatformException {
      message = 'Could not update Android settings. Please retry.';
    } on MissingPluginException {
      message = 'This feature requires the Android app.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        widget.roster.active?.name ?? 'Sign in to set alerts',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (id != null) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Skill completed'),
          subtitle: const Text('Notify me when each queued level finishes.'),
          value: completion,
          onChanged: busy ? null : (value) => update('configure', each: value),
        ),
        const Text('Remind me before the queue ends'),
        DropdownButton<int>(
          value: minutes,
          isExpanded: true,
          items: [
            for (final item in const {
              0: 'Off',
              15: '15 minutes',
              60: '1 hour',
              360: '6 hours',
              1440: '1 day',
            }.entries)
              DropdownMenuItem(value: item.key, child: Text(item.value)),
          ],
          onChanged: busy ? null : (value) => update('configure', lead: value),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : () => update('test'),
          icon: const Icon(Icons.notifications_outlined),
          label: const Text('Send test notification'),
        ),
        const SizedBox(height: 12),
      ],
      const Text(
        'Alerts and the widget use the last synced schedule. Adjust background sync in Settings on Home or refresh after editing in EVE. Android may delay delivery.',
      ),
      const Divider(height: 32),
      Text('Home-screen widget', style: Theme.of(context).textTheme.titleLarge),
      const Text(
        'Show the active pilot, current skill and countdown on your Android home screen. Tap the widget to open Capsuleer.',
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        icon: const Icon(Icons.widgets_outlined),
        label: const Text('Add widget'),
        onPressed: busy ? null : () => update('pin'),
      ),
      if (message != null) Text(message!),
    ],
  );
}
