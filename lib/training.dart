import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';
import 'local_date.dart';
import 'skill_groups.dart';
import 'skill_level_boxes.dart';

final _demoStart = DateTime.now().toUtc().subtract(const Duration(hours: 132));
final _demoQueue = <Training>[
  (
    id: 11207,
    startSp: 1186800,
    endSp: 1536000,
    level: 5,
    position: 0,
    start: _demoStart,
    finish: _demoStart.add(const Duration(hours: 194)),
  ),
  (
    id: 3413,
    startSp: 16455,
    endSp: 45255,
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

String trainingCompletion(TimeMode mode, DateTime finish, DateTime now) =>
    'Ends ${mode.completion(finish)}\n${countdown(finish.difference(now))} remaining';

double? trainingProgress(Training item, DateTime now) {
  final start = item.start;
  final finish = item.finish;
  if (start == null || finish == null || !finish.isAfter(start)) return null;
  return (now.difference(start).inMicroseconds /
          finish.difference(start).inMicroseconds)
      .clamp(0.0, 1.0);
}

int? remainingSp(Training item, DateTime now, Skill? skill) {
  final rank = skillCatalog[item.id]?.rank;
  final end =
      item.endSp ?? (rank == null ? null : skillThreshold(rank, item.level));
  if (end == null) return null;
  final start = item.startSp;
  if (start != null && start <= end) {
    final progress = trainingProgress(item, now) ?? 0.0;
    return end - start - ((end - start) * progress).floor();
  }
  if (rank == null || skill == null) return null;
  final previous = skillThreshold(rank, item.level - 1);
  if (previous > end) return null;
  return end - skill.points.clamp(previous, end);
}

const demoAttributes = {
  'Perception': 20,
  'Willpower': 20,
  'Intelligence': 20,
  'Memory': 20,
  'Charisma': 19,
};

int? attributeRate(int skillId, Map<String, int>? attributes) {
  final pair = skillAttributes[skillId];
  if (pair == null || attributes == null) return null;
  final primary = attributes[pair.$1];
  final secondary = attributes[pair.$2];
  if (primary == null || secondary == null) return null;
  return primary * 60 + secondary * 30;
}

int? trainingRate(Training item, Map<String, int>? attributes) {
  final full = attributeRate(item.id, attributes);
  if (full == null) return null;
  // ESI omits clone state. Recognize half speed only when the scheduled
  // interval matches it within timestamp rounding.
  final start = item.start;
  final seconds = start == null
      ? null
      : item.finish?.difference(start).inSeconds;
  if (seconds != null &&
      seconds > 0 &&
      item.startSp != null &&
      item.endSp != null) {
    final halfSeconds = (item.endSp! - item.startSp!) * 7200 / full;
    if ((seconds - halfSeconds).abs() <= 2 && seconds > 4) return full ~/ 2;
  }
  return full;
}

String trainingStats(
  Training item,
  DateTime now,
  Map<String, int>? attributes,
  Skill? skill,
) {
  final remaining = remainingSp(item, now, skill);
  final rate = trainingRate(item, attributes);
  return [
    if (remaining != null) '${formatSkillPoints(remaining)} left',
    if (rate != null) '(${formatSkillPoints(rate)}/hr)',
  ].join(' ');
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
      }, attributes: demoAttributes);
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
          roster.summaries[roster.active!.id]?.attributes,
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
    this.attributes,
    this.queue,
    this.skills,
    this.compact,
    this.initiallyExpanded,
  );
  final bool initiallyExpanded;
  final bool compact;
  final Esi esi;
  final Future<PilotAttributes?>? attributes;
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
    builder: (context, snapshot) => FutureBuilder<PilotAttributes?>(
      future: widget.attributes,
      builder: (context, data) => _TrainingList(
        widget.queue,
        snapshot.data ?? const {},
        attributes: data.data?.values,
        skills: widget.skills,
        compact: widget.compact,
        initiallyExpanded: widget.initiallyExpanded,
      ),
    ),
  );
}

class _TrainingList extends StatefulWidget {
  const _TrainingList(
    this.queue,
    this.names, {
    this.attributes,
    this.skills,
    this.compact = false,
    this.initiallyExpanded = false,
  });
  final bool initiallyExpanded;
  final bool compact;
  final List<Training> queue;
  final Map<int, String> names;
  final Map<String, int>? attributes;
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
    final mode = TimeMode.of(context);
    String completion(DateTime finish) => trainingCompletion(mode, finish, now);
    final levels = <int, int>{};
    final known = {for (final s in widget.skills ?? const <Skill>[]) s.id: s};
    String stats(Training s) =>
        trainingStats(s, now, widget.attributes, known[s.id]);
    final currentStats = stats(first);
    String description(Training s) => [
      s.finish == null ? 'Unscheduled' : completion(s.finish!),
      stats(s),
    ].where((line) => line.isNotEmpty).join('\n');
    final points = pending
        .map((s) => remainingSp(s, now, known[s.id]))
        .toList();
    final total = points.contains(null)
        ? null
        : points.cast<int>().reduce((a, b) => a + b);
    final queueStats = total == null
        ? ''
        : ' · ${formatSkillPoints(total)} left';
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
                else
                  Text(completion(finish)),
                boxes(first),
              ],
            ),
            if (currentStats.isNotEmpty) Text(currentStats),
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
            if (upcoming && finish != null)
              Text('Starts ${mode.schedule(start)}'),
            if (end != null)
              Text(
                'Queue ends ${mode.completion(end)}\n${countdown(end.difference(now))}$queueStats',
              )
            else
              Text('Queue finish time unavailable$queueStats'),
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
                subtitle: Text(description(s)),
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
            else if (upcoming) ...[
              Text('Starts in ${countdown(start.difference(now))}'),
              Text(TimeMode.of(context).schedule(start)),
            ],
            if (finish != null) ...[
              if (!upcoming && progress != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: progress,
                  semanticsLabel: 'Training time elapsed',
                ),
                const SizedBox(height: 4),
              ],
              Text(completion(finish)),
            ],
            if (currentStats.isNotEmpty) Text(currentStats),
            Text('Training queue (${pending.length})'),
          ],
        ),
        children: [
          if (end != null)
            ListTile(
              title: const Text('Queue finishes in'),
              subtitle: Text(
                '${countdown(end.difference(now))}$queueStats\n${mode.completion(end)}',
              ),
            )
          else
            ListTile(title: Text('Queue finish time unavailable$queueStats')),
          if (expanded)
            for (final s in pending.skip(1))
              ListTile(
                title: Text(title(s)),
                trailing: boxes(s),
                subtitle: Text(description(s)),
              ),
        ],
      ),
    );
  }
}
