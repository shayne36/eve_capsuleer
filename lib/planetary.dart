import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'colony_details.dart';
import 'eve_sso.dart';
import 'local_date.dart';
import 'pilot_access_prompt.dart';
import 'planetary_data.dart';
import 'training.dart' show countdown;

const _cyan = Color(0xff83e7f3);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);
const _alertTimes = {
  0: 'Off',
  15: '15 minutes',
  60: '1 hour',
  360: '6 hours',
  1440: '1 day',
};

class PlanetaryScreen extends StatelessWidget {
  const PlanetaryScreen(
    this.roster,
    this.pilot, {
    super.key,
    this.now = DateTime.now,
  });
  final DateTime Function() now;
  final CharacterRoster roster;
  final Pilot pilot;

  Widget prompt({
    String? error,
    VoidCallback? retry,
    VoidCallback? authorize,
  }) => PilotAccessPrompt(
    roster: roster,
    access: const {PilotAccess.planets},
    icon: Icons.public,
    title: 'View colonies and extractors',
    description:
        'Select ${pilot.name} in EVE. Capsuleer only reads colony layouts and extraction programs. Your existing permissions are included.',
    authorize: authorize ?? () => roster.connectPlanets(pilot),
    error: error,
    retry: retry,
  );

  @override
  Widget build(BuildContext context) =>
      roster.canRead(pilot, PilotAccess.planets) ? _Planets(this) : prompt();
}

class _Planets extends StatefulWidget {
  const _Planets(this.screen);
  final PlanetaryScreen screen;
  @override
  State<_Planets> createState() => _PlanetsState();
}

class _PlanetsState extends State<_Planets> {
  static const channel = MethodChannel('eve_capsuleer/queue');
  CharacterRoster get roster => widget.screen.roster;
  Pilot get pilot => widget.screen.pilot;
  PlanetaryReport? get report => roster.planetReports[pilot.id];
  bool loading = false, reconnect = false, saving = false;
  int minutes = 0;
  String? error, alertError;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      alerts('planetSettings');
      refresh();
    });
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (report != null && ModalRoute.of(context)?.isCurrent == true) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> alerts(String method, {int? lead, PlanetaryReport? data}) async {
    if (lead != null) setState(() => saving = true);
    try {
      final reply = await channel.invokeMapMethod<String, dynamic>(method, {
        'id': pilot.id.toString(),
        'name': pilot.name,
        'minutes': ?lead,
        if (data != null) 'schedule': data.schedule,
      });
      if (!mounted || reply == null) return;
      minutes = reply['minutes'] as int? ?? minutes;
      alertError = reply['message'] as String?;
    } on PlatformException {
      alertError = 'Could not update extractor alerts.';
    } on MissingPluginException {
      alertError = 'Extractor alerts require Android.';
    } finally {
      if (mounted) {
        setState(() {
          if (lead != null) saving = false;
        });
      }
    }
  }

  Future<void> refresh() async {
    if (loading || roster.busy) return;
    setState(() {
      loading = true;
      error = null;
      reconnect = false;
    });
    try {
      final data = await roster.planetary(pilot);
      if (mounted &&
          roster.esi.cache?.staleCategory(pilot.id, 'Planetary Industry') !=
              true) {
        await alerts('planetSync', data: data);
      }
    } on SignInFailure catch (failure) {
      error = failure.message;
      reconnect = true;
    } catch (_) {
      error = report == null
          ? 'Could not load colonies.'
          : 'Refresh failed. Showing previous colonies.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (reconnect) {
      return widget.screen.prompt(
        error: error,
        retry: refresh,
        authorize: () async {
          await roster.connectPlanets(pilot);
          if (mounted && roster.error == null) await refresh();
        },
      );
    }
    final data = report;
    final now = widget.screen.now();
    final pins =
        [
          if (data != null)
            for (final colony in data.colonies)
              for (final pin in colony.extractors ?? const <Extractor>[])
                (colony: colony, pin: pin),
        ]..sort((a, b) {
          final x = a.pin, y = b.pin;
          if (x.active(now) != y.active(now)) return x.active(now) ? -1 : 1;
          if (x.end == null) return y.end == null ? 0 : 1;
          return y.end == null ? -1 : x.end!.compareTo(y.end!);
        });
    final missing =
        data?.colonies.where((c) => c.extractors == null).length ?? 0;
    final busy = loading || roster.busy || saving;
    Widget list(String key, List<Widget> items) => RefreshIndicator(
      onRefresh: refreshNow(refresh),
      child: ListView(
        key: PageStorageKey(key),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: items,
      ),
    );
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Colonies'),
              Tab(text: 'Extractors'),
            ],
          ),
          if (loading) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(
              children: [
                const Icon(
                  Icons.notifications_outlined,
                  size: 20,
                  color: _cyan,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('Alert before expiry')),
                DropdownButton<int>(
                  value: minutes,
                  items: [
                    for (final item in _alertTimes.entries)
                      DropdownMenuItem(
                        value: item.key,
                        child: Text(item.value),
                      ),
                  ],
                  onChanged: busy || data == null
                      ? null
                      : (lead) {
                          if (lead != null) {
                            alerts('planetConfigure', lead: lead, data: data);
                          }
                        },
                ),
                IconButton(
                  onPressed: busy ? null : refreshNow(refresh),
                  tooltip: 'Refresh colonies',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          if (alertError != null) Text(alertError!, style: _muted),
          if (error != null || missing > 0)
            ListTile(
              title: Text(
                error ??
                    'Layout unavailable for $missing ${missing == 1 ? "colony" : "colonies"}.',
              ),
              trailing: TextButton(
                onPressed: busy ? null : refreshNow(refresh),
                child: const Text('Retry'),
              ),
            ),
          if (data != null)
            Expanded(
              child: TabBarView(
                children: [
                  list('colonies', [
                    if (data.colonies.isEmpty)
                      const _Empty('No planetary colonies.'),
                    for (final colony in data.colonies)
                      _ColonyCard(
                        colony,
                        data,
                        now,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ColonyDetails(
                                roster: roster,
                                pilot: pilot,
                                planetId: colony.id,
                                title: data.planet(colony),
                                refresh: refresh,
                              ),
                            ),
                          );
                        },
                      ),
                  ]),
                  list('extractors', [
                    if (pins.isEmpty && missing == 0)
                      const _Empty('No extractors installed.'),
                    for (final pair in pins)
                      _ExtractorCard(pair.pin, pair.colony, data, now),
                  ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48),
    child: Column(
      children: [
        const Icon(Icons.public, size: 42, color: _cyan),
        const SizedBox(height: 12),
        Text(text),
      ],
    ),
  );
}

class _ColonyCard extends StatelessWidget {
  const _ColonyCard(this.colony, this.report, this.now, {required this.onTap});
  final VoidCallback onTap;
  final Colony colony;
  final PlanetaryReport report;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pins = colony.extractors;
    final active = pins?.where((pin) => pin.active(now)).length ?? 0;
    return Card(
      color: const Color(0xff152437),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.public, color: _cyan, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          report.planet(colony),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${report.system(colony)} · ${colony.type}',
                          style: _muted,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: _cyan),
                ],
              ),
              const Divider(height: 22),
              Text(
                'Command center level ${colony.level} · ${colony.pins} pins',
              ),
              Text(
                pins == null
                    ? 'Extractors unavailable'
                    : pins.isEmpty
                    ? 'No extractors installed'
                    : 'Extractors active  $active / ${pins.length}',
                style: const TextStyle(color: _cyan),
              ),
              const SizedBox(height: 6),
              Text(
                'Last change  ${TimeMode.of(context).timestamp(colony.updated)}',
                style: _muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtractorCard extends StatelessWidget {
  const _ExtractorCard(this.pin, this.colony, this.report, this.now);
  final Extractor pin;
  final Colony colony;
  final PlanetaryReport report;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final end = pin.end;
    final active = pin.active(now);
    final progress = pin.progress(now);
    return Card(
      color: const Color(0xff152437),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              report.resource(pin),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${report.planet(colony)} · ${colony.type}', style: _muted),
            const SizedBox(height: 8),
            Text(
              active
                  ? '${countdown(end!.difference(now))} remaining'
                  : end == null
                  ? 'No scheduled end'
                  : 'Expired',
              style: TextStyle(
                color: active ? _cyan : Colors.amber,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(value: progress, color: _cyan),
              ),
            if (end != null)
              Text(
                '${active ? "Ends" : "Ended"}  ${TimeMode.of(context).timestamp(end)}',
                style: _muted,
              ),
            Text(
              [
                '${pin.heads} ${pin.heads == 1 ? "head" : "heads"}',
                if (pin.cycle case final seconds?)
                  'Cycle ${countdown(Duration(seconds: seconds))}',
                if (pin.quantity case final qty?) '$qty units per cycle',
              ].join(' · '),
              style: _muted,
            ),
          ],
        ),
      ),
    );
  }
}
