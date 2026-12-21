import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'cache_widgets.dart';
import 'corporation_reports.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';
import 'server_panel.dart';
import 'skill_groups.dart';
import 'skill_level_boxes.dart';
import 'skills.dart';
import 'training.dart';
import 'character_details.dart';
import 'character_navigation.dart';

const homeBar = Color(0xff182840);
const _row = Color(0xff121e2e);
const _accent = Color(0xff69e7ed);
const _muted = TextStyle(color: Color(0xffaec2d7), fontSize: 13);

class Dashboard extends StatelessWidget {
  const Dashboard(this.roster, {super.key});
  final CharacterRoster roster;

  @override
  Widget build(BuildContext context) =>
      DefaultTabController(length: 2, child: _HomeTabs(roster));
}

class _HomeTabs extends StatelessWidget {
  const _HomeTabs(this.roster);
  final CharacterRoster roster;

  Future<void> openCharacter(BuildContext context, Pilot pilot) async {
    if (roster.active?.id != pilot.id) {
      await roster.select(pilot.id);
    }
    if (!context.mounted || roster.active?.id != pilot.id) return;
    final tab = await Navigator.push<HomeSection>(
      context,
      MaterialPageRoute<HomeSection>(
        builder: (_) => CharacterDetails(roster, pilot),
      ),
    );
    if (tab != null && context.mounted) {
      DefaultTabController.of(context).animateTo(tab.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!roster.ready) {
      return Center(
        child: roster.busy
            ? const CircularProgressIndicator()
            : TextButton(
                onPressed: roster.load,
                child: Text(roster.error ?? 'Retry loading characters'),
              ),
      );
    }
    final pilots = roster.pilots.toList();
    Widget list(List<Widget> rows) => RefreshIndicator(
      onRefresh: () {
        unawaited(roster.esi.server.refresh());
        return roster.refreshHome();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: rows,
      ),
    );
    return Column(
      children: [
        const ColoredBox(
          color: homeBar,
          child: TabBar(
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorColor: _accent,
            labelColor: Colors.white,
            unselectedLabelColor: Color(0xffaebfd8),
            tabs: [
              Tab(text: 'Characters'),
              Tab(text: 'Corporations'),
            ],
          ),
        ),
        ServerPanel(roster.esi.server, compact: true),
        if (roster.busy) const LinearProgressIndicator(minHeight: 2),
        if (roster.error != null)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              roster.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Expanded(
          child: TabBarView(
            children: [
              list([
                if (pilots.isEmpty) ...[
                  ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: const Text('Demo Capsuleer'),
                    subtitle: const Text('Sample character · 85,240,182 SP'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                            title: const Text('Skills'),
                            actions: [
                              IconButton(
                                tooltip: 'Skill plans',
                                icon: const Icon(Icons.playlist_add_check),
                                onPressed: () => openPlans(context, roster),
                              ),
                            ],
                          ),
                          body: SkillsScreen(roster),
                        ),
                      ),
                    ),
                  ),
                  TrainingCard(roster),
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'Use the person icon above to add your characters.',
                    ),
                  ),
                ],
                for (final pilot in pilots)
                  _PilotRow(
                    key: ValueKey(pilot.id),
                    roster: roster,
                    pilot: pilot,
                    onOpen: () => openCharacter(context, pilot),
                  ),
              ]),
              if (pilots.isEmpty)
                const Center(
                  child: Text('Add a character to see its corporation.'),
                )
              else
                FutureBuilder<List<Corporation?>>(
                  key: ValueKey(pilots.map((p) => p.id).join(',')),
                  future: Future.wait([
                    for (final p in pilots)
                      roster.corporations[p.id] ?? Future.value(null),
                  ]),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final groups = <int?, List<Pilot>>{};
                    final profiles = <int?, Corporation?>{};
                    for (final (i, corp) in snapshot.data!.indexed) {
                      profiles[corp?.id] = corp;
                      (groups[corp?.id] ??= []).add(pilots[i]);
                    }
                    return list([
                      for (final group in groups.entries)
                        Material(
                          color: _row,
                          child: ExpansionTile(
                            key: PageStorageKey('corporation-${group.key}'),
                            leading: _Portrait(
                              id: group.key,
                              corporation: true,
                            ),
                            title: Text(
                              profiles[group.key]?.name ??
                                  'Corporation unavailable',
                            ),
                            subtitle: CorporationProfile(
                              profiles[group.key],
                              group.value.length,
                            ),
                            children: [
                              for (final p in group.value)
                                ListTile(
                                  title: Text(p.name),
                                  selected: roster.active == p,
                                  trailing: Icon(
                                    roster.active == p
                                        ? Icons.check_circle_outline
                                        : Icons.swap_horiz,
                                  ),
                                  onTap: roster.busy
                                      ? null
                                      : () => openCharacter(context, p),
                                ),
                              if (profiles[group.key] case final corp?
                                  when !corp.npc)
                                ListTile(
                                  leading: const Icon(
                                    Icons.lock_outline,
                                    color: _accent,
                                  ),
                                  title: const Text('Corporation reports'),
                                  subtitle: const Text(
                                    'Members, wallets and divisions',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: roster.busy
                                      ? null
                                      : () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => CorporationReports(
                                              roster,
                                              corp,
                                              group.value,
                                            ),
                                          ),
                                        ),
                                ),
                            ],
                          ),
                        ),
                    ]);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Portrait extends StatelessWidget {
  const _Portrait({required this.id, this.corporation = false});
  final int? id;
  final bool corporation;
  @override
  Widget build(BuildContext context) {
    final path = corporation
        ? 'corporations/$id/logo'
        : 'characters/$id/portrait';
    final fallback = Icon(
      corporation ? Icons.business : Icons.person,
      color: Colors.white54,
    );
    return ClipOval(
      child: ColoredBox(
        color: homeBar,
        child: SizedBox.square(
          dimension: corporation ? 44 : 62,
          child: id == null
              ? fallback
              : EveImage(
                  'https://images.evetech.net/$path?size=128',
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}

class _PilotRow extends StatelessWidget {
  const _PilotRow({
    required this.roster,
    required this.pilot,
    required this.onOpen,
    super.key,
  });
  final CharacterRoster roster;
  final Pilot pilot;
  final VoidCallback onOpen;

  Future<void> connect(BuildContext context) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Home details for ${pilot.name}'),
        content: const Text(
          'Sign in as this pilot to show the wallet balance, location and current ship. EVE will ask for read-only access to these details, skills and the queue.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue to EVE'),
          ),
        ],
      ),
    );
    if (approved == true && context.mounted) await roster.connectHome(pilot);
  }

  @override
  Widget build(BuildContext context) {
    final active = roster.active == pilot;
    final summary = roster.summaries[pilot.id];
    final loadingPilot = roster.busy && summary == null;
    final needsLogin = summary?.queue == null;
    return Material(
      color: active ? const Color(0xff182b3e) : _row,
      child: InkWell(
        onTap: roster.busy ? null : onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 14),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                width: 3,
                color: active ? _accent : Colors.transparent,
              ),
              bottom: const BorderSide(color: Color(0xff091320), width: 2),
            ),
          ),
          child: Row(
            children: [
              _Portrait(id: pilot.id),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            pilot.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                            ),
                          ),
                        ),
                        if (active)
                          const Text(
                            'ACTIVE',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.1,
                              color: _accent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                    FutureBuilder<Corporation?>(
                      future: roster.corporations[pilot.id],
                      builder: (context, snap) => Text(
                        snap.data?.name ??
                            (snap.connectionState == ConnectionState.waiting
                                ? 'Loading corporation…'
                                : 'Corporation unavailable'),
                        style: _muted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    FutureBuilder<HomeDetails>(
                      key: ObjectKey(summary?.details),
                      future: summary?.details,
                      builder: (context, snap) {
                        final details = snap.data;
                        final place = [
                          details?.location?.dock ?? details?.location?.system,
                          details?.ship?.label,
                        ].whereType<String>().join(' · ');
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (roster.hasHome(pilot))
                              Text(
                                place.isNotEmpty
                                    ? place
                                    : snap.connectionState ==
                                          ConnectionState.waiting
                                    ? 'Loading location…'
                                    : 'Location unavailable',
                                style: _muted,
                              ),
                            FutureBuilder<SkillSheet?>(
                              future: summary?.sheet,
                              builder: (context, snap) => Text(
                                snap.data != null
                                    ? formatSkillPoints(snap.data!.total)
                                    : loadingPilot ||
                                          snap.connectionState ==
                                              ConnectionState.waiting
                                    ? 'Loading SP…'
                                    : 'SP unavailable',
                                style: const TextStyle(
                                  color: _accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (details != null)
                              Text(
                                details.balance == null
                                    ? 'Wallet unavailable'
                                    : formatIsk(details.balance!),
                                style: const TextStyle(
                                  color: Color(0xff98dfc3),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (needsLogin && !roster.busy)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => roster.reconnectPilot(pilot),
                            child: const Text('Sign in'),
                          ),
                          const Text(' to load training queue', style: _muted),
                        ],
                      )
                    else if (summary?.queue != null)
                      _QueueLine(
                        key: ObjectKey(summary!.queue),
                        request: summary.queue!,
                        summary: summary,
                        esi: roster.esi,
                      ),
                    if (!loadingPilot && !roster.hasHome(pilot))
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: const Color(0xffa6c6df),
                        ),
                        onPressed: roster.busy ? null : () => connect(context),
                        icon: const Icon(Icons.add, size: 15),
                        label: Text(
                          roster.hasWallet(pilot)
                              ? 'Location & ship'
                              : 'Wallet, location & ship',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueLine extends StatefulWidget {
  const _QueueLine({
    required this.request,
    required this.esi,
    required this.summary,
    super.key,
  });
  final PilotSummary summary;
  final Future<List<Training>?> request;
  final Esi esi;
  @override
  State<_QueueLine> createState() => _QueueLineState();
}

class _QueueLineState extends State<_QueueLine> {
  Timer? timer;
  Map<int, String> labels = {};
  List<Training>? queue;
  Map<String, int>? attributes;
  Map<int, Skill> skills = {};
  bool loading = true;
  bool bright = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final data = await widget.request;
    if (!mounted) return;
    setState(() {
      queue = data;
      loading = false;
    });
    if (data == null || data.isEmpty) return;
    widget.summary.attributes?.then((value) {
      if (mounted && value != null) setState(() => attributes = value.values);
    });
    widget.summary.sheet.then((value) {
      if (mounted && value != null) {
        setState(
          () => skills = {for (final skill in value.skills) skill.id: skill},
        );
      }
    });
    if (data.any((s) => s.finish != null)) {
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!data.any((s) => s.finish?.isAfter(DateTime.now()) ?? false)) {
          t.cancel();
        }
        setState(() => bright = !bright);
      });
    }
    final unknown = data
        .map((s) => s.id)
        .where((id) => !skillCatalog.containsKey(id));
    if (unknown.isNotEmpty) {
      try {
        final names = await widget.esi.skillNames(unknown);
        if (mounted) setState(() => labels = names);
      } catch (_) {
        /* Numeric IDs remain visible. */
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Text('Loading queue…', style: _muted);
    if (queue == null) {
      return const Text('Training queue unavailable', style: _muted);
    }
    if (queue!.isEmpty) {
      return const Text('Training queue is empty', style: _muted);
    }
    final now = DateTime.now().toUtc();
    final item = queue!
        .where((s) => s.finish?.isAfter(now) ?? true)
        .firstOrNull;
    if (item == null) return const Text('Training complete', style: _muted);
    final finish = item.finish;
    final start = item.start;
    final upcoming = start != null && start.isAfter(now);
    final progress = trainingProgress(item, now);
    final stats = trainingStats(item, now, attributes, skills[item.id]);
    final name =
        skillCatalog[item.id]?.name ?? labels[item.id] ?? 'Skill #${item.id}';
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$name · Level ${item.level}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (finish == null)
            const Text('Training paused or unscheduled', style: _muted)
          else
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SkillLevelBoxes(
                  item.level - 1,
                  progress: progress ?? 0,
                  target: item.level,
                  training: !upcoming && progress != null,
                  bright: bright,
                ),
                Text(
                  trainingCompletion(TimeMode.of(context), finish, now),
                  style: _muted,
                ),
              ],
            ),
          if (stats.isNotEmpty) Text(stats, style: _muted),
          if (upcoming && finish != null)
            Text(
              'Starts in ${countdown(start.difference(now))}',
              style: _muted,
            ),
        ],
      ),
    );
  }
}
