import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';
import 'skill_level_boxes.dart';

final _demoStart = DateTime.now().toUtc().subtract(const Duration(hours: 132));
final _demoQueue = <Training>[
  (
    id: 11207,
    level: 5,
    position: 0,
    start: _demoStart,
    finish: _demoStart.add(const Duration(hours: 194)),
  ),
  (
    id: 3413,
    level: 4,
    position: 1,
    start: _demoStart.add(const Duration(hours: 194)),
    finish: _demoStart.add(const Duration(hours: 210)),
  ),
];

String countdown(Duration remaining) {
  final seconds = (remaining.inMilliseconds / 1000).ceil();
  String pad(int n) => n.toString().padLeft(2, '0');
  final days = seconds ~/ 86400;
  final time =
      '${pad(seconds ~/ 3600 % 24)}:${pad(seconds ~/ 60 % 60)}:${pad(seconds % 60)}';
  return days == 0 ? time : '${days}d $time';
}

double? trainingProgress(Training item, DateTime now) {
  final start = item.start;
  final finish = item.finish;
  if (start == null || finish == null || !finish.isAfter(start)) return null;
  return (now.difference(start).inMicroseconds /
          finish.difference(start).inMicroseconds)
      .clamp(0.0, 1.0);
}

String localSchedule(DateTime time) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final d = time.toLocal();
  String pad(int value) => value.toString().padLeft(2, '0');
  return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]} ${pad(d.hour)}:${pad(d.minute)}';
}

class TrainingCard extends StatelessWidget {
  const TrainingCard(
    this.roster, {
    this.compact = false,
    this.initiallyExpanded = false,
    super.key,
  });
  final bool initiallyExpanded;
  final bool compact;
  final CharacterRoster roster;

  @override
  Widget build(BuildContext context) {
    if (roster.busy) return const SizedBox.shrink();
    if (roster.active == null) {
      return _TrainingList(_demoQueue, const {
        11207: 'Advanced Weapon Upgrades',
        3413: 'Power Grid Management',
      });
    }
    final request = roster.training;
    if (request == null) {
      if (roster.sheet == null) return const SizedBox.shrink();
      return Card(
        child: ListTile(
          title: const Text('Training queue'),
          subtitle: Text(
            'Sign in again as ${roster.active!.name} to grant read-only access to the training queue.',
          ),
          trailing: TextButton(
            onPressed: roster.reconnect,
            child: const Text('Sign in'),
          ),
        ),
      );
    }
    return FutureBuilder<List<Training>?>(
      key: ObjectKey(request),
      future: request,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        final queue = snapshot.data;
        if (queue == null) {
          return Card(
            child: ListTile(
              title: const Text('Training queue unavailable'),
              trailing: TextButton(
                onPressed: roster.reload,
                child: const Text('Retry'),
              ),
            ),
          );
        }
        if (queue.isEmpty) {
          return const Card(
            child: ListTile(title: Text('Training queue is empty')),
          );
        }
        return _NamedQueue(
          roster.esi,
          queue,
          roster.sheet?.skills,
          compact,
          initiallyExpanded,
        );
      },
    );
  }
}

class _NamedQueue extends StatefulWidget {
  const _NamedQueue(
    this.esi,
    this.queue,
    this.skills,
    this.compact,
    this.initiallyExpanded,
  );
  final bool initiallyExpanded;
  final bool compact;
  final Esi esi;
  final List<Training> queue;
  final List<Skill>? skills;

  @override
  State<_NamedQueue> createState() => _NamedQueueState();
}

class _NamedQueueState extends State<_NamedQueue> {
  late final names = widget.esi.skillNames(widget.queue.map((s) => s.id));
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<int, String>>(
    future: names,
    builder: (context, snapshot) => _TrainingList(
      widget.queue,
      snapshot.data ?? const {},
      skills: widget.skills,
      compact: widget.compact,
      initiallyExpanded: widget.initiallyExpanded,
    ),
  );
}

class _TrainingList extends StatefulWidget {
  const _TrainingList(
    this.queue,
    this.names, {
    this.skills,
    this.compact = false,
    this.initiallyExpanded = false,
  });
  final bool initiallyExpanded;
  final bool compact;
  final List<Training> queue;
  final Map<int, String> names;
  final List<Skill>? skills;

  @override
  State<_TrainingList> createState() => _TrainingListState();
}

class _TrainingListState extends State<_TrainingList> {
  Timer? timer;
  late bool expanded = widget.initiallyExpanded;
  bool bright = true;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (tick) {
      final now = DateTime.now().toUtc();
      if (!widget.queue.any((s) => s.finish?.isAfter(now) ?? false)) {
        tick.cancel();
      }
      setState(() => bright = !bright);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  String title(Training s) =>
      '${widget.names[s.id] ?? 'Skill #${s.id}'} · Level ${s.level}';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc();
    final pending = widget.queue
        .where((s) => s.finish?.isAfter(now) ?? true)
        .toList();
    if (pending.isEmpty) {
      return const Card(
        child: ListTile(
          title: Text('Training complete'),
          subtitle: Text('Refresh to check the queue.'),
        ),
      );
    }
    final first = pending.first;
    final start = first.start;
    final finish = first.finish;
    final upcoming = start != null && start.isAfter(now);
    final progress = trainingProgress(first, now);
    final end = pending.last.finish;
    final levels = <int, int>{};
    final known = {for (final s in widget.skills ?? const <Skill>[]) s.id: s};
    for (final item in widget.queue) {
      // Repeated queue entries are targets, not levels already earned.
      levels.putIfAbsent(
        item.id,
        () => known[item.id]?.trained ?? item.level - 1,
      );
      if (item.finish != null &&
          !item.finish!.isAfter(now) &&
          item.level > levels[item.id]!) {
        levels[item.id] = item.level;
      }
    }
    Widget boxes(Training item) {
      final skill = known[item.id];
      final level = levels[item.id]!;
      final active = item == first && !upcoming && progress != null;
      final partial = skill != null && skill.trained == level
          ? nextLevelProgress(skill)
          : 0.0;
      return SkillLevelBoxes(
        level,
        target: item.level,
        training: active,
        bright: bright,
        progress: active && item.level == level + 1 && progress > partial
            ? progress
            : partial,
      );
    }

    if (widget.compact) {
      return ExpansionTile(
        initiallyExpanded: widget.initiallyExpanded,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        showTrailingIcon: false,
        onExpansionChanged: (value) => setState(() => expanded = value),
        title: Row(
          children: [
            Expanded(
              child: Text(
                title(first),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
            Icon(
              expanded ? Icons.keyboard_arrow_down : Icons.arrow_forward,
              size: 20,
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (finish == null)
                  const Text('Training paused or unscheduled')
                else if (upcoming)
                  Text('Starts ${localSchedule(start)}')
                else
                  Text('Ends ${localSchedule(finish)}'),
                boxes(first),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: LinearProgressIndicator(
                value: progress ?? 0,
                minHeight: 4,
                color: const Color(0xff6ce9f4),
                backgroundColor: Colors.white24,
                semanticsLabel: 'Training time elapsed',
              ),
            ),
            if (end != null)
              Text(
                'Queue ends ${localSchedule(end)} (${countdown(end.difference(now))})',
              )
            else
              const Text('Queue finish time unavailable'),
            Text(
              'Training queue (${pending.length}) · ${widget.queue.length - pending.length} finished',
            ),
          ],
        ),
        children: [
          if (expanded)
            for (final s in pending)
              ListTile(
                dense: true,
                title: Text(title(s)),
                trailing: boxes(s),
                subtitle: Text(
                  s.finish == null
                      ? 'Unscheduled'
                      : 'Ends ${localSchedule(s.finish!)}',
                ),
              ),
        ],
      );
    }
    return Card(
      child: ExpansionTile(
        onExpansionChanged: (value) => setState(() => expanded = value),
        title: Text(title(first)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: boxes(first),
            ),
            if (finish == null)
              const Text('Training paused or unscheduled')
            else if (upcoming)
              Text('Starts in ${countdown(start.difference(now))}')
            else ...[
              if (progress != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: progress,
                  semanticsLabel: 'Training time elapsed',
                ),
                const SizedBox(height: 4),
              ],
              Text('${countdown(finish.difference(now))} remaining'),
            ],
            Text('Training queue (${pending.length})'),
          ],
        ),
        children: [
          if (end != null)
            ListTile(
              title: const Text('Queue finishes in'),
              trailing: Text(countdown(end.difference(now))),
            )
          else
            const ListTile(title: Text('Queue finish time unavailable')),
          if (expanded)
            for (final s in pending.skip(1))
              ListTile(
                title: Text(title(s)),
                trailing: boxes(s),
                subtitle: Text(
                  s.finish == null
                      ? 'Unscheduled'
                      : 'Finishes in ${countdown(s.finish!.difference(now))}',
                ),
              ),
        ],
      ),
    );
  }
}
