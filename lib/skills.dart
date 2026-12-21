import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_sso.dart';
import 'skill_groups.dart';
import 'skill_level_boxes.dart';
import 'skill_plans.dart';
import 'training.dart';

const _sample = (
  total: 85240182,
  unallocated: 25000,
  skills: <Skill>[
    (id: 3300, trained: 5, active: 5, points: 256000),
    (id: 11207, trained: 4, active: 4, points: 468000),
    (id: 3413, trained: 3, active: 3, points: 8000),
  ],
);

enum SkillView { trained, trainable, all }

class PilotSkills {
  PilotSkills(List<Skill> skills) : known = {for (final s in skills) s.id: s};
  final Map<int, Skill> known;

  Iterable<String> missing(int id) sync* {
    final info = skillCatalog[id];
    if (info == null) return;
    for (final req in info.requirements.entries) {
      if ((known[req.key]?.active ?? 0) < req.value) {
        yield '${skillCatalog[req.key]!.name} ${req.value}';
      }
    }
  }

  Iterable<Skill> select(SkillView view) sync* {
    if (view == SkillView.trained) {
      yield* known.values.where((s) => s.trained > 0 || s.points > 0);
      return;
    }
    for (final id in {...skillCatalog.keys, ...known.keys}) {
      final s = known[id] ?? (id: id, trained: 0, active: 0, points: 0);
      if (view == SkillView.trainable &&
          (!skillCatalog.containsKey(id) ||
              s.trained >= 5 ||
              s.active < s.trained ||
              missing(id).isNotEmpty)) {
        continue;
      }
      yield s;
    }
  }
}

void openPlans(BuildContext context, CharacterRoster roster, [int? skill]) {
  final pilot = roster.active;
  final sheet = pilot == null ? _sample : roster.sheet;
  if (!roster.ready || roster.busy || sheet == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Load skills before opening plans.')),
    );
    return;
  }
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Skill plans')),
        body: SkillPlans(
          pilot: pilot?.id ?? 0,
          name: pilot?.name ?? 'Demo Capsuleer',
          skills: sheet.skills,
          initialSkill: skill,
        ),
      ),
    ),
  );
}

class SkillsScreen extends StatefulWidget {
  const SkillsScreen(this.roster, {super.key});
  final CharacterRoster roster;

  @override
  State<SkillsScreen> createState() => _SkillsScreenState();
}

class _SkillsScreenState extends State<SkillsScreen> {
  final search = TextEditingController();
  SkillView view = SkillView.trained;
  SkillSheet? get sheet =>
      widget.roster.active == null ? _sample : widget.roster.sheet;
  Future<Map<int, String>>? names;
  Future<Map<int, int>>? rates;
  PilotSummary? requestedSummary;
  List<Skill>? requested;

  Future<Map<int, int>> loadRates(PilotSummary? summary) async {
    final attributes = widget.roster.active == null
        ? demoAttributes
        : (await summary?.attributes)?.values;
    if (attributes == null) return {};
    final queue = await summary?.queue;
    final now = DateTime.now();
    final current = queue
        ?.where(
          (s) =>
              s.start?.isBefore(now) == true && s.finish?.isAfter(now) == true,
        )
        .firstOrNull;
    final half =
        current != null &&
        trainingRate(current, attributes) !=
            attributeRate(current.id, attributes);
    return {
      for (final id in skillCatalog.keys)
        if (attributeRate(id, attributes) case final rate?)
          id: half ? rate ~/ 2 : rate,
    };
  }

  @override
  void initState() {
    super.initState();
    lookup();
  }

  void lookup() {
    final skills = widget.roster.busy ? null : widget.roster.sheet?.skills;
    requested = skills;
    final roster = widget.roster;
    requestedSummary = roster.summaries[roster.active?.id];
    rates = roster.busy ? null : loadRates(requestedSummary);
    final unknown = skills
        ?.map((s) => s.id)
        .where((id) => !skillCatalog.containsKey(id));
    names = unknown == null || unknown.isEmpty
        ? null
        : widget.roster.esi.skillNames(unknown);
  }

  @override
  void didUpdateWidget(SkillsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final roster = widget.roster;
    if (roster.busy ||
        requested != roster.sheet?.skills ||
        requestedSummary != roster.summaries[roster.active?.id]) {
      lookup();
    }
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roster = widget.roster;
    final data = sheet;
    if (roster.busy) return const Center(child: CircularProgressIndicator());
    if (!roster.ready || data == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(roster.error ?? 'Skills unavailable'),
            TextButton(
              onPressed: roster.ready ? roster.reload : roster.load,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    return FutureBuilder<Map<int, int>>(
      key: ValueKey(roster.active?.id),
      future: rates,
      builder: (context, snapshot) =>
          skillList(data, snapshot.data ?? const {}),
    );
  }

  Widget skillList(SkillSheet data, Map<int, int> rates) {
    final roster = widget.roster;
    final pilot = roster.active;
    return FutureBuilder<Map<int, String>>(
      future: names,
      builder: (context, snapshot) {
        final labels = snapshot.data ?? const <int, String>{};
        String label(Skill s) =>
            skillCatalog[s.id]?.name ?? labels[s.id] ?? 'Skill #${s.id}';
        String category(Skill s) => skillCatalog[s.id]?.group ?? 'Other skills';
        final pilotSkills = PilotSkills(data.skills);
        final visible = pilotSkills.select(view).toList();
        String details(Skill s) {
          final points = pilotSkills.known.containsKey(s.id)
              ? formatSkillPoints(s.points)
              : 'Untrained';
          final rate = rates[s.id];
          final status = <String>[
            rate == null ? points : '$points (${formatSkillPoints(rate)}/hr)',
            if (s.active != s.trained) 'Active level ${s.active}',
          ];
          if (view == SkillView.all && s.trained < 5) {
            final missing = pilotSkills.missing(s.id).join(', ');
            if (missing.isNotEmpty) status.add('Requires $missing');
          }
          return status.join(' · ');
        }

        final query = search.text.trim().toLowerCase();
        final results =
            visible
                .where(
                  (s) =>
                      label(s).toLowerCase().contains(query) ||
                      category(s).toLowerCase().contains(query) ||
                      s.id.toString().contains(query),
                )
                .toList()
              ..sort((a, b) => label(a).compareTo(label(b)));
        final groups = <String, List<Skill>>{};
        for (final skill in results) {
          (groups[category(skill)] ??= []).add(skill);
        }
        final categories = groups.keys.toList()..sort();
        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        pilot?.name ?? 'Demo Capsuleer · Sample skills',
                      ),
                      subtitle: Text(
                        '${formatSkillPoints(data.total)} total\n${formatSkillPoints(data.unallocated)} unallocated',
                      ),
                      trailing: pilot == null
                          ? null
                          : IconButton(
                              tooltip: 'Refresh skills',
                              onPressed: roster.reload,
                              icon: const Icon(Icons.refresh),
                            ),
                    ),
                    TrainingCard(roster),
                    if (roster.error != null) Text(roster.error!),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else if (data.skills.any(
                      (s) =>
                          !skillCatalog.containsKey(s.id) &&
                          !labels.containsKey(s.id),
                    ))
                      TextButton(
                        onPressed: () => setState(lookup),
                        child: const Text(
                          'Some names unavailable · Retry lookup',
                        ),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<SkillView>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: SkillView.trained,
                            label: Text('Trained'),
                          ),
                          ButtonSegment(
                            value: SkillView.trainable,
                            label: Text('Can train'),
                          ),
                          ButtonSegment(
                            value: SkillView.all,
                            label: Text('All skills'),
                          ),
                        ],
                        selected: {view},
                        onSelectionChanged: (selection) => setState(() {
                          view = selection.single;
                        }),
                      ),
                    ),
                    if (view == SkillView.trainable)
                      const Text(
                        'Based on active skill levels. Skillbooks and clone limits may still apply.',
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.search),
                        labelText: 'Search skills, categories or IDs',
                        suffixIcon: search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: () => setState(search.clear),
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('${results.length} of ${visible.length} skills'),
                    if (results.isEmpty)
                      Text(
                        data.skills.isEmpty && view == SkillView.trained
                            ? 'No skills recorded.'
                            : 'No matching skills.',
                      ),
                  ],
                ),
              ),
            ),
            SliverList.builder(
              itemCount: categories.length,
              itemBuilder: (context, index) {
                final name = categories[index];
                final skills = groups[name]!;
                final points = skills.fold<int>(0, (sum, s) => sum + s.points);
                return ExpansionTile(
                  key: PageStorageKey((
                    pilot?.id,
                    view,
                    name,
                    query.isNotEmpty,
                  )),
                  initiallyExpanded: query.isNotEmpty || categories.length == 1,
                  title: Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${skills.length} ${skills.length == 1 ? "skill" : "skills"} · ${formatSkillPoints(points)}',
                  ),
                  children: [
                    for (final s in skills)
                      ListTile(
                        contentPadding: const EdgeInsets.only(
                          left: 32,
                          right: 16,
                        ),
                        title: Text(label(s)),
                        onTap: s.trained < 5 && skillCatalog.containsKey(s.id)
                            ? () => openPlans(context, roster, s.id)
                            : null,
                        subtitle: Text(details(s)),
                        trailing: SkillLevelBoxes(
                          s.trained,
                          progress: nextLevelProgress(s),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}
