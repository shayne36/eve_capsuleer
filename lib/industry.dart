import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'industry_data.dart';
import 'isk.dart';
import 'local_date.dart';
import 'pilot_access_prompt.dart';
import 'training.dart' show countdown;

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

class IndustryScreen extends StatelessWidget {
  const IndustryScreen(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;

  Widget prompt({
    String? error,
    VoidCallback? retry,
    VoidCallback? authorize,
  }) => PilotAccessPrompt(
    roster: roster,
    access: PilotAccess.industry,
    icon: Icons.factory_outlined,
    title: 'View jobs and mining',
    description:
        'Select ${pilot.name} in EVE to see industry jobs and the last 30 days of mining. Existing permissions are included.',
    authorize: authorize ?? () => roster.connectIndustry(pilot),
    error: error,
    retry: retry,
  );

  @override
  Widget build(BuildContext context) {
    final jobs = roster.canRead(pilot, PilotAccess.jobs);
    final mining = roster.canRead(pilot, PilotAccess.mining);
    if (!jobs && !mining) return prompt();
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Jobs'),
              Tab(text: 'Mining'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                if (jobs)
                  _Report(
                    screen: this,
                    load: () => roster.industryJobs(pilot),
                    content: (data) =>
                        _Jobs(roster, pilot, data.rows, data.names),
                  )
                else
                  prompt(),
                if (mining)
                  _Report(
                    screen: this,
                    load: () => roster.miningLedger(pilot),
                    content: (data) => _Mining(data.rows, data.names),
                  )
                else
                  prompt(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Keep each tab independent so an outage on one endpoint leaves the other usable.
class _Report<T> extends StatefulWidget {
  const _Report({
    required this.screen,
    required this.load,
    required this.content,
  });
  final IndustryScreen screen;
  final Future<T> Function() load;
  final Widget Function(T) content;
  @override
  State<_Report<T>> createState() => _ReportState<T>();
}

class _ReportState<T> extends State<_Report<T>>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  T? data;
  bool loading = false;
  String? error;
  bool reconnect = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refresh();
    });
  }

  Future<void> refresh() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
      reconnect = false;
    });
    try {
      data = await widget.load();
    } on SignInFailure catch (e) {
      data = null;
      error = e.message;
      reconnect = true;
    } catch (_) {
      error = data == null
          ? 'Could not load this report.'
          : 'Refresh failed. Showing previous records.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> authorize() async {
    final screen = widget.screen;
    await screen.roster.connectIndustry(screen.pilot);
    if (mounted && screen.roster.error == null) await refresh();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (reconnect) {
      return widget.screen.prompt(
        error: error,
        authorize: authorize,
        retry: refresh,
      );
    }
    final result = data;
    if (result == null && error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: [
        if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(
              onPressed: refreshNow(refresh),
              child: const Text('Retry'),
            ),
          ),
        if (result != null)
          Expanded(
            child: RefreshIndicator(
              onRefresh: refreshNow(refresh),
              child: widget.content(result),
            ),
          ),
      ],
    );
  }
}

class _Jobs extends StatefulWidget {
  const _Jobs(this.roster, this.pilot, this.rows, this.names);
  final CharacterRoster roster;
  final Pilot pilot;
  final List<IndustryJob> rows;
  final Map<int, String> names;

  @override
  State<_Jobs> createState() => _JobsState();
}

class _JobsState extends State<_Jobs> {
  late bool history = widget.rows.isNotEmpty && !widget.rows.any((j) => j.open);
  final sites = <int, Future<Map<int, String>>>{};

  @override
  void didUpdateWidget(_Jobs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rows != widget.rows) sites.clear();
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.rows.where((job) => job.open).length;
    final filtered = widget.rows.where((job) => job.open != history).toList();
    return Column(
      children: [
        _Toggle(
          first: 'Open ($open)',
          second: 'History (${widget.rows.length - open})',
          secondSelected: history,
          onChange: (value) => setState(() => history = value),
        ),
        Expanded(
          child: ListView.builder(
            key: PageStorageKey('jobs-$history'),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: filtered.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                    filtered.isEmpty
                        ? (history
                              ? 'No past jobs returned.'
                              : 'No open industry jobs.')
                        : (history
                              ? 'Most recent first · ${TimeMode.of(context).label}'
                              : 'Ready jobs first · ${TimeMode.of(context).label}'),
                    style: _muted,
                  ),
                );
              }
              final job = filtered[index - 1];
              final blueprint =
                  widget.names[job.blueprint] ?? 'Blueprint #${job.blueprint}';
              final product = widget.names[job.product];
              final state = job.status == 'ready'
                  ? 'Ready for delivery'
                  : '${job.status[0].toUpperCase()}${job.status.substring(1)}';
              final date = job.completed ?? job.paused ?? job.end;
              final when = job.completed != null
                  ? 'Completed'
                  : job.paused != null
                  ? 'Paused'
                  : job.status == 'active'
                  ? 'Ends'
                  : 'Scheduled end';
              return ExpansionTile(
                key: PageStorageKey(job.id),
                title: Text(
                  product ?? blueprint,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${job.activityName} · $state',
                      style: const TextStyle(color: _cyan),
                    ),
                    Text(
                      '${formatQuantity(job.runs)} ${job.runs == 1 ? "run" : "runs"} · $when ${TimeMode.of(context).timestamp(date)}',
                      style: _muted,
                    ),
                    if (job.status == 'active' || job.status == 'paused')
                      _Progress(job),
                  ],
                ),
                expandedAlignment: Alignment.centerLeft,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  if (product != null && product != blueprint) Text(blueprint),
                  Builder(
                    builder: (_) => FutureBuilder(
                      future: sites.putIfAbsent(
                        job.station,
                        () => Future.microtask(
                          () => widget.roster.locationLabels(widget.pilot, [
                            job.station,
                          ]),
                        ),
                      ),
                      builder: (_, snapshot) => Text(
                        snapshot.data?[job.station] ??
                            'Location #${job.station}',
                      ),
                    ),
                  ),
                  if (job.cost != null)
                    Text('Installation cost · ${formatIsk(job.cost!)}'),
                  if (job.probability != null)
                    Text(
                      'Success chance · ${(job.probability! * 100).toStringAsFixed(1)}%',
                    ),
                  if (job.successful != null)
                    Text(
                      'Successful runs · ${formatQuantity(job.successful!)}',
                    ),
                  if (job.licensed != null)
                    Text('Licensed runs · ${formatQuantity(job.licensed!)}'),
                  Text(
                    'Started ${TimeMode.of(context).timestamp(job.start)}',
                    style: _muted,
                  ),
                  Text('Job #${job.id}', style: _muted),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Progress extends StatefulWidget {
  const _Progress(this.job);
  final IndustryJob job;
  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    start();
  }

  @override
  void didUpdateWidget(_Progress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.job != oldWidget.job) start();
  }

  void start() {
    timer?.cancel();
    if (widget.job.status != 'active' ||
        !widget.job.end.isAfter(DateTime.now())) {
      return;
    }
    timer = Timer.periodic(const Duration(seconds: 1), (tick) {
      if (!widget.job.end.isAfter(DateTime.now())) tick.cancel();
      setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final job = widget.job;
    final progress = job.progress(now);
    final left = job.end.difference(now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (progress != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: LinearProgressIndicator(value: progress, color: _cyan),
          ),
        if (job.status == 'active')
          Text(
            left > Duration.zero
                ? '${countdown(left)} remaining'
                : 'Scheduled end reached. Pull down to refresh.',
            style: _muted,
          ),
      ],
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.first,
    required this.second,
    required this.secondSelected,
    required this.onChange,
  });
  final String first, second;
  final bool secondSelected;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SegmentedButton<bool>(
      segments: [
        ButtonSegment(value: false, label: Text(first)),
        ButtonSegment(value: true, label: Text(second)),
      ],
      showSelectedIcon: false,
      selected: {secondSelected},
      onSelectionChanged: (values) => onChange(values.single),
    ),
  );
}

class _Mining extends StatefulWidget {
  const _Mining(this.rows, this.names);
  final List<MiningEntry> rows;
  final Map<int, String> names;
  @override
  State<_Mining> createState() => _MiningState();
}

class _MiningState extends State<_Mining> {
  bool byMaterial = false;
  String material(int type) => widget.names[type] ?? 'Material #$type';
  String system(int id) => widget.names[id] ?? 'System #$id';

  @override
  Widget build(BuildContext context) {
    final groups = <Object, List<MiningEntry>>{};
    var total = 0;
    for (final entry in widget.rows) {
      final Object key = byMaterial ? entry.type : entry.date;
      (groups[key] ??= []).add(entry);
      total += entry.quantity;
    }
    final keys = groups.keys.toList();
    if (byMaterial) {
      keys.sort((a, b) => material(a as int).compareTo(material(b as int)));
    }
    return Column(
      children: [
        _Toggle(
          first: 'By day',
          second: 'By material',
          secondSelected: byMaterial,
          onChange: (v) => setState(() => byMaterial = v),
        ),
        Expanded(
          child: ListView.builder(
            key: PageStorageKey('mining-$byMaterial'),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: keys.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Container(
                  color: const Color(0xff182840),
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Last 30 days · EVE dates (UTC)',
                        style: _muted,
                      ),
                      Text(
                        keys.isEmpty
                            ? 'No mining recorded.'
                            : '${formatQuantity(total)} units mined',
                        style: const TextStyle(
                          color: _cyan,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              }
              final key = keys[index - 1];
              final rows = groups[key]!;
              final sum = rows.fold<int>(
                0,
                (value, row) => value + row.quantity,
              );
              return ExpansionTile(
                key: PageStorageKey(key),
                title: Text(key is int ? material(key) : key.toString()),
                subtitle: Text(
                  '${formatQuantity(sum)} units',
                  style: const TextStyle(color: _cyan),
                ),
                children: [
                  for (final row in rows)
                    ListTile(
                      title: Text(byMaterial ? row.date : material(row.type)),
                      subtitle: Text(system(row.system)),
                      trailing: Text(formatQuantity(row.quantity)),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
