import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'eve_sso.dart';
import 'skill_groups.dart';
import 'skill_level_boxes.dart';

typedef PlanStep = ({int id, int level, int remaining});
typedef Goals = Map<int, int>;

// Insert prerequisites before the goal that needs them. Later goals only
// pay for levels that the earlier steps have not already covered.
List<PlanStep> planSteps(Goals goals, List<Skill> skills) {
  final levels = {for (final s in skills) s.id: s.trained};
  final points = {for (final s in skills) s.id: s.points};
  final steps = <PlanStep>[];
  final visiting = <int>{};
  void add(int id, int target) {
    final info = skillCatalog[id];
    if (info == null || (levels[id] ?? 0) >= target || !visiting.add(id)) {
      return;
    }
    info.requirements.forEach(add);
    visiting.remove(id);
    final needed = skillThreshold(info.rank, target);
    final remaining = needed - (points[id] ?? 0);
    if (remaining > 0) {
      steps.add((id: id, level: target, remaining: remaining));
      points[id] = needed;
    }
    levels[id] = target;
  }

  goals.forEach(add);
  return steps;
}

class PlanStore {
  const PlanStore(this.pilot);
  final int pilot;
  static const _vault = FlutterSecureStorage();
  String get key => 'eve.plans.v1.$pilot';

  Future<Map<String, Goals>> load() async {
    final data = await _vault.read(key: key);
    if (data == null) return {};
    final plans = jsonDecode(data) as Map<String, dynamic>;
    return {
      for (final entry in plans.entries)
        entry.key: {
          for (final goal in entry.value as List)
            goal[0] as int: goal[1] as int,
        },
    };
  }

  Future<void> save(Map<String, Goals> plans) => _vault.write(
    key: key,
    value: jsonEncode({
      for (final plan in plans.entries)
        plan.key: [
          for (final goal in plan.value.entries) [goal.key, goal.value],
        ],
    }),
  );
}

class SkillPlans extends StatefulWidget {
  const SkillPlans({
    super.key,
    required this.pilot,
    required this.name,
    required this.skills,
    this.initialSkill,
  });
  final int pilot;
  final String name;
  final List<Skill> skills;
  final int? initialSkill;
  @override
  State<SkillPlans> createState() => _SkillPlansState();
}

class _SkillPlansState extends State<SkillPlans> {
  late final store = PlanStore(widget.pilot);
  final plans = <String, Goals>{};
  String selected = '';
  Goals get goals => plans[selected]!;
  bool loading = true, failed = false, saving = false;
  late final levels = {for (final s in widget.skills) s.id: s.trained};
  late final catalog =
      skillCatalog.keys.where((id) => (levels[id] ?? 0) < 5).toList()..sort(
        (a, b) => skillCatalog[a]!.name.compareTo(skillCatalog[b]!.name),
      );

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final saved = await store.load();
      if (!mounted) return;
      plans.addAll(saved);
      if (plans.isEmpty) plans['My plan'] = {};
      selected = plans.keys.first;
      setState(() {
        loading = false;
        failed = false;
      });
      if (widget.initialSkill != null) {
        if (plans.length > 1) {
          final destination = await showDialog<String>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const Text('Choose a plan'),
              children: [
                for (final name in plans.keys)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, name),
                    child: Text(name),
                  ),
              ],
            ),
          );
          if (!mounted || destination == null) return;
          setState(() => selected = destination);
        }
        await chooseLevel(widget.initialSkill!);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> change(VoidCallback edit) async {
    if (saving) return;
    final previous = {for (final p in plans.entries) p.key: Map.of(p.value)};
    final oldName = selected;
    setState(() {
      saving = true;
      edit();
    });
    try {
      await store.save(plans);
    } catch (_) {
      if (!mounted) return;
      plans
        ..clear()
        ..addAll(previous);
      selected = oldName;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the plan. Please retry.')),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> newPlan() async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('New skill plan'),
          content: TextField(
            autofocus: true,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Plan name'),
            onChanged: (value) => update(() => name = value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: name.isEmpty || plans.containsKey(name)
                  ? null
                  : () => Navigator.pop(context, name),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) {
      await change(() {
        plans[result] = {};
        selected = result;
      });
    }
  }

  Future<void> deletePlan() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete $selected?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) {
      await change(() {
        plans.remove(selected);
        if (plans.isEmpty) plans['My plan'] = {};
        selected = plans.keys.first;
      });
    }
  }

  Future<void> pickSkill() async {
    var query = '';
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final matches = catalog
              .where(
                (id) => skillCatalog[id]!.name.toLowerCase().contains(query),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: FractionallySizedBox(
              heightFactor: 0.85,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Search skills below level 5',
                    ),
                    onChanged: (s) =>
                        update(() => query = s.trim().toLowerCase()),
                  ),
                  if (matches.isEmpty) const Text('No matching skills.'),
                  Expanded(
                    child: ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final id = matches[index];
                        return ListTile(
                          title: Text(skillCatalog[id]!.name),
                          trailing: SkillLevelBoxes(levels[id] ?? 0),
                          onTap: () => Navigator.pop(context, id),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && id != null) await chooseLevel(id);
  }

  Future<void> chooseLevel(int id) async {
    final level = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('${skillCatalog[id]!.name} · $selected'),
        children: [
          for (var i = (levels[id] ?? 0) + 1; i <= 5; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, i),
              child: Text('Train to level $i'),
            ),
        ],
      ),
    );
    if (mounted && level != null) await change(() => goals[id] = level);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (failed) {
      return Center(
        child: TextButton(
          onPressed: load,
          child: const Text('Retry loading plans'),
        ),
      );
    }
    final steps = planSteps(goals, widget.skills);
    final total = steps.fold<int>(0, (sum, s) => sum + s.remaining);
    final entries = goals.entries.toList();
    return AbsorbPointer(
      absorbing: saving,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${widget.name} · Saved on this device'),
          Row(
            children: [
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: selected,
                  items: [
                    for (final name in plans.keys)
                      DropdownMenuItem(
                        value: name,
                        child: Text(name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (name) => setState(() => selected = name!),
                ),
              ),
              IconButton(
                tooltip: 'New plan',
                onPressed: newPlan,
                icon: const Icon(Icons.create_new_folder_outlined),
              ),
              IconButton(
                tooltip: 'Delete plan',
                onPressed: deletePlan,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          if (saving) const LinearProgressIndicator(),
          Text(
            '${formatSkillPoints(total)} remaining',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Prerequisites are included. This plan does not change your in-game queue.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: pickSkill,
            icon: const Icon(Icons.add),
            label: const Text('Add skill'),
          ),
          for (final goal in entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(skillCatalog[goal.key]?.name ?? 'Skill #${goal.key}'),
              subtitle: Text(
                (levels[goal.key] ?? 0) >= goal.value
                    ? 'Complete'
                    : 'Target level ${goal.value}',
              ),
              onTap: catalog.contains(goal.key)
                  ? () => chooseLevel(goal.key)
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (goal != entries.first)
                    IconButton(
                      tooltip: 'Move up',
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: () => change(() {
                        final index = entries.indexOf(goal);
                        entries.insert(index - 1, entries.removeAt(index));
                        plans[selected] = Map.fromEntries(entries);
                      }),
                    ),
                  IconButton(
                    tooltip: 'Remove goal',
                    icon: const Icon(Icons.close),
                    onPressed: () => change(() => goals.remove(goal.key)),
                  ),
                ],
              ),
            ),
          if (steps.isNotEmpty) ...[
            const Divider(),
            Text(
              'Training order',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final (index, s) in steps.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text('${index + 1}'),
                title: Text(skillCatalog[s.id]!.name),
                subtitle: Text(formatSkillPoints(s.remaining)),
                trailing: Text('Level ${s.level}'),
              ),
          ],
        ],
      ),
    );
  }
}
