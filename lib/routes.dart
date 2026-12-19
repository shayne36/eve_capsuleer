import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'jump_bridges.dart';
import 'route_map.dart';

part 'bridge_editor.dart';

const _cyan = Color(0xff83e7f3);
const _panel = Color(0xff15253a);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

Color _color(SecurityBand band) => switch (band) {
  SecurityBand.high => const Color(0xff62e6b3),
  SecurityBand.low => const Color(0xffffbf69),
  SecurityBand.nullSec => const Color(0xffff8791),
};

void openRoutes(BuildContext context, CharacterRoster roster) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => RoutesScreen(roster)));
}

class RoutesScreen extends StatefulWidget {
  const RoutesScreen(this.roster, {super.key, this.map});
  final CharacterRoster roster;
  final RouteMap? map;
  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  late Future<RouteMap> map = widget.map == null
      ? RouteMap.load()
      : Future.value(widget.map);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: const Color(0xff28374e),
      title: const Text('Routes'),
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: map,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => map = RouteMap.load()),
                child: const Text('Retry loading stargates'),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListenableBuilder(
            listenable: widget.roster,
            builder: (_, _) => _Planner(
              snap.data!,
              widget.roster,
              key: ValueKey(widget.roster.active?.id),
            ),
          );
        },
      ),
    ),
  );
}

class _Planner extends StatefulWidget {
  const _Planner(this.map, this.roster, {super.key});
  final RouteMap map;
  final CharacterRoster roster;
  @override
  State<_Planner> createState() => _PlannerState();
}

class _PlannerState extends State<_Planner> {
  CharacterRoster get roster => widget.roster;
  late final Pilot? pilot = roster.active;
  StarSystem? origin, destination;
  final stops = <StarSystem>[];
  RouteMode mode = RouteMode.shortest;
  final path = <StarSystem>[];
  String? problem, locationMessage;
  bool locating = false, sending = false, reauthorize = false;
  late final store = BridgeStore(pilot?.id ?? 0);
  BridgeNetwork network = BridgeNetwork([]);
  bool loadingBridges = true, bridgeLoadFailed = false;
  final crossings = <int, int?>{};

  @override
  void initState() {
    super.initState();
    loadBridges();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          origin == null &&
          pilot != null &&
          roster.hasHome(pilot!)) {
        locate();
      }
    });
  }

  Future<void> loadBridges() async {
    try {
      final saved = await store.load(widget.map);
      if (!mounted) return;
      setState(() {
        network = saved;
        bridgeLoadFailed = false;
        calculate();
      });
    } catch (_) {
      bridgeLoadFailed = true;
    } finally {
      if (mounted) setState(() => loadingBridges = false);
    }
  }

  Future<void> updateBridges(BridgeNetwork updated) async {
    setState(() => loadingBridges = true);
    try {
      await store.save(updated);
      if (!mounted) return;
      setState(() {
        network = updated;
        calculate();
      });
    } catch (_) {
      notify('Could not save jump bridges. Previous settings kept.');
    } finally {
      if (mounted) setState(() => loadingBridges = false);
    }
  }

  Future<void> editBridges() async {
    if (bridgeLoadFailed) {
      setState(() => loadingBridges = true);
      await loadBridges();
      return;
    }
    final changed = await Navigator.of(context).push<BridgeNetwork>(
      MaterialPageRoute(
        builder: (_) =>
            _BridgeEditor(widget.map, network, pilot?.name ?? 'Guest'),
      ),
    );
    if (mounted && changed != null && pilot?.id == roster.active?.id) {
      await updateBridges(changed);
    }
  }

  Future<void> locate() async {
    final p = pilot;
    if (p == null || locating || roster.busy) return;
    setState(() => locating = true);
    try {
      if (!roster.hasHome(p)) {
        await roster.connectHome(p);
        if (!mounted || !roster.hasHome(p)) return;
      }
      final id = await withCacheMode(
        CacheMode.refresh,
        () => roster.currentSystem(p),
      );
      if (!mounted) return;
      final system = widget.map.systems[id];
      if (system == null) throw StateError('Unknown system');
      origin = system;
      locationMessage = roster.esi.cache?.stale(p.id, 'location') == true
          ? 'Last known location'
          : 'Reported location';
      calculate();
    } catch (_) {
      locationMessage = 'Location unavailable. Select a start system.';
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  void calculate() {
    problem = null;
    path.clear();
    crossings.clear();
    if (origin == null || destination == null) return;
    path.add(origin!);
    for (final end in [...stops, destination!]) {
      final leg = widget.map.route(
        path.last.id,
        end.id,
        mode,
        bridges: network.edges,
      );
      if (leg == null) {
        problem = 'No known route from ${path.last.name} to ${end.name}.';
        path.clear();
        crossings.clear();
        return;
      }
      for (final system in leg.skip(1)) {
        final before = path.last;
        if (!before.gates.contains(system.id)) {
          crossings[path.length] = network.edges[before.id]![system.id];
        }
        path.add(system);
      }
    }
  }

  Future<void> pick(String title, ValueChanged<StarSystem> apply) async {
    final selected = await showModalBottomSheet<StarSystem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _Picker(widget.map, title),
    );
    if (!mounted || selected == null) return;
    setState(() {
      apply(selected);
      calculate();
    });
  }

  void notify(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> send(StarSystem system, {int? structure}) async {
    final p = pilot;
    if (p == null || roster.busy || sending) return;
    final authorize = reauthorize || !roster.canRead(p, PilotAccess.waypoint);
    final target = structure == null
        ? system.name
        : 'the bridge in ${system.name} (#$structure)';
    final action = await showDialog<_Action>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${structure == null ? "" : "Bridge · "}${system.name} · ${p.name}',
        ),
        content: SingleChildScrollView(
          child: Text(
            authorize
                ? 'Authorize ${p.name} to set destinations and waypoints in EVE. This adds ${PilotAccess.waypoint.scope} to existing access. Signing in does not change your route.'
                : 'Send only $target to ${p.name} in EVE. Add waypoint keeps the existing route. Set destination clears all existing waypoints. EVE calculates the path using its own settings.${crossings.isEmpty ? "" : " Bridge crossings are manual. This does not send the entire route."}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (authorize)
            FilledButton(
              onPressed: () => Navigator.pop(context, _Action.authorize),
              child: const Text('Authorize with EVE'),
            )
          else ...[
            TextButton(
              onPressed: () => Navigator.pop(context, _Action.replace),
              child: const Text('Set destination'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _Action.append),
              child: const Text('Add waypoint'),
            ),
          ],
        ],
      ),
    );
    if (action == null ||
        !mounted ||
        roster.active?.id != p.id ||
        roster.busy) {
      return;
    }
    setState(() => sending = true);
    try {
      if (action == _Action.authorize) {
        await roster.connectWaypoints(p);
        if (!mounted) return;
        reauthorize =
            roster.error != null || !roster.canRead(p, PilotAccess.waypoint);
        notify(
          roster.error ??
              (reauthorize
                  ? 'Waypoint access unavailable.'
                  : 'Authorized. Tap a system to send it to EVE.'),
        );
        return;
      }
      await roster.setWaypoint(
        p,
        structure ?? system.id,
        replace: action == _Action.replace,
      );
      notify('EVE accepted $target for ${p.name}.');
    } on SignInFailure catch (failure) {
      reauthorize = true;
      notify(failure.message);
    } catch (_) {
      notify(
        'No confirmation from EVE. Check your in-game route before retrying.',
      );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Widget field(
    String label,
    StarSystem? system,
    IconData icon,
    VoidCallback? tap, {
    Widget? trailing,
  }) => ListTile(
    leading: Icon(icon, color: _cyan),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    title: Text(system?.name ?? label),
    subtitle: system == null
        ? null
        : Text('$label · ${system.region}', style: _muted),
    trailing:
        trailing ?? const Icon(Icons.chevron_right, color: Colors.white54),
    onTap: tap,
  );

  @override
  Widget build(BuildContext context) {
    final p = pilot;
    final enabled = !sending && !roster.busy;
    final jumps = path.length - 1;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (p != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${p.name}${locationMessage == null ? "" : " · $locationMessage"}',
                          style: _muted,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: !enabled || locating ? null : locate,
                        icon: const Icon(Icons.my_location, size: 17),
                        label: Text(
                          roster.hasHome(p)
                              ? 'Use location'
                              : 'Connect location',
                        ),
                      ),
                    ],
                  ),
                if (locating || sending) const LinearProgressIndicator(),
                Material(
                  color: _panel,
                  borderRadius: BorderRadius.circular(12),
                  child: Column(
                    children: [
                      field(
                        'Start system',
                        origin,
                        Icons.trip_origin,
                        locating
                            ? null
                            : () => pick('Start system', (s) {
                                origin = s;
                                locationMessage = null;
                              }),
                        trailing: IconButton(
                          tooltip: 'Reverse route',
                          icon: const Icon(Icons.swap_vert, color: _cyan),
                          onPressed:
                              origin == null || destination == null || locating
                              ? null
                              : () => setState(() {
                                  final oldOrigin = origin;
                                  origin = destination;
                                  destination = oldOrigin;
                                  final reversed = stops.reversed.toList();
                                  stops
                                    ..clear()
                                    ..addAll(reversed);
                                  locationMessage = null;
                                  calculate();
                                }),
                        ),
                      ),
                      for (final entry in stops.indexed) ...[
                        const Divider(height: 1),
                        field(
                          'Via',
                          entry.$2,
                          Icons.place_outlined,
                          () => pick('Via', (s) => stops[entry.$1] = s),
                          trailing: IconButton(
                            tooltip: 'Remove stop',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() {
                              stops.removeAt(entry.$1);
                              calculate();
                            }),
                          ),
                        ),
                      ],
                      const Divider(height: 1),
                      field(
                        'Destination',
                        destination,
                        Icons.flag_outlined,
                        () => pick('Destination', (s) => destination = s),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final option in RouteMode.values)
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(option.label),
                        selected: mode == option,
                        onSelected: (_) => setState(() {
                          mode = option;
                          calculate();
                        }),
                      ),
                  ],
                ),
                Text(mode.hint, style: _muted),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: loadingBridges ? null : editBridges,
                          icon: const Icon(Icons.hub_outlined, size: 19),
                          label: Text(
                            bridgeLoadFailed
                                ? 'Retry loading jump bridges'
                                : 'Jump bridges',
                          ),
                        ),
                      ),
                    ),
                    if (network.links.isEmpty && !bridgeLoadFailed)
                      IconButton(
                        tooltip: 'Manage jump bridges',
                        onPressed: loadingBridges ? null : editBridges,
                        icon: const Icon(Icons.chevron_right),
                      )
                    else if (network.links.isNotEmpty) ...[
                      Text(
                        '${network.active} of ${network.links.length}',
                        style: _muted,
                      ),
                      Semantics(
                        label: 'Use jump bridges',
                        child: Switch(
                          value: network.enabled,
                          onChanged: loadingBridges
                              ? null
                              : (value) => updateBridges(
                                  BridgeNetwork(network.links, enabled: value),
                                ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (origin != null && destination != null)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: () => pick('Add stop', stops.add),
                        icon: const Icon(Icons.add),
                        label: const Text('Add stop'),
                      ),
                      if (p != null && jumps > 0)
                        TextButton.icon(
                          onPressed: enabled ? () => send(destination!) : null,
                          icon: const Icon(Icons.outbound_outlined),
                          label: const Text('Send to EVE'),
                        ),
                    ],
                  ),
                const Divider(),
                if (problem != null)
                  Text(
                    problem!,
                    style: const TextStyle(color: Colors.amberAccent),
                  )
                else if (path.isEmpty)
                  const Text('Choose a start system and destination.')
                else ...[
                  Text(
                    '$jumps ${jumps == 1 ? "jump" : "jumps"}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (crossings.isNotEmpty)
                    Text(
                      '${crossings.length} jump ${crossings.length == 1 ? "bridge" : "bridges"} · Verify access and fuel in EVE.',
                      style: const TextStyle(color: _cyan),
                    ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      for (final band in SecurityBand.values)
                        Text(
                          '${band.label}  ${path.skip(1).where((s) => s.band == band).length}',
                          style: TextStyle(color: _color(band)),
                        ),
                    ],
                  ),
                  if (p != null && jumps > 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Tap a system to send it as a waypoint or destination.',
                        style: _muted,
                      ),
                    ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: path.length,
          itemBuilder: (context, index) {
            final system = path[index];
            final tile = ListTile(
              leading: SizedBox(
                width: 32,
                child: Text(
                  index == 0 ? 'Start' : '$index',
                  style: _muted,
                  textAlign: TextAlign.center,
                ),
              ),
              title: Text(system.name),
              subtitle: Text(system.region, style: _muted),
              trailing: _Rating(system),
              onTap: index == 0 || p == null || !enabled
                  ? null
                  : () => send(system),
            );
            if (!crossings.containsKey(index)) return tile;
            final departure = path[index - 1];
            final structure = crossings[index];
            return Column(
              children: [
                Material(
                  color: _panel,
                  child: ListTile(
                    leading: const Icon(Icons.hub_outlined, color: _cyan),
                    title: Text(
                      'Jump bridge · ${departure.name} → ${system.name}',
                      style: const TextStyle(color: _cyan),
                    ),
                    subtitle: p == null
                        ? null
                        : Text(
                            structure == null
                                ? 'Send entry system to EVE'
                                : 'Send entry structure to EVE',
                            style: _muted,
                          ),
                    trailing: p == null
                        ? null
                        : const Icon(Icons.outbound_outlined, size: 18),
                    onTap: p == null || !enabled
                        ? null
                        : () => send(departure, structure: structure),
                  ),
                ),
                tile,
              ],
            );
          },
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              '${network.edges.isEmpty ? "Stargates only" : "Stargates and saved jump bridges"} · SDE ${widget.map.build}\nExcludes wormholes and temporary connections.',
              style: _muted,
            ),
          ),
        ),
      ],
    );
  }
}

enum _Action { authorize, replace, append }

class _Rating extends StatelessWidget {
  const _Rating(this.system);
  final StarSystem system;
  @override
  Widget build(BuildContext context) => Text(
    '${system.band.label}  ${system.rating}',
    style: TextStyle(color: _color(system.band), fontWeight: FontWeight.w600),
  );
}

class _Picker extends StatefulWidget {
  const _Picker(this.map, this.title);
  final RouteMap map;
  final String title;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late List<StarSystem> matches = widget.map.search('');
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      12,
      16,
      12,
      MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: FractionallySizedBox(
      heightFactor: 0.88,
      child: Column(
        children: [
          TextField(
            autofocus: true,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: widget.title,
              hintText: 'System name or ID',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
            ),
            onChanged: (text) =>
                setState(() => matches = widget.map.search(text)),
            onSubmitted: (_) {
              if (matches.length == 1) Navigator.pop(context, matches.single);
            },
          ),
          Expanded(
            child: matches.isEmpty
                ? const Center(child: Text('No matching systems.'))
                : ListView.builder(
                    key: ValueKey(matches),
                    itemCount: matches.length,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemBuilder: (context, i) {
                      final system = matches[i];
                      return ListTile(
                        title: Text(system.name),
                        subtitle: Text(system.region, style: _muted),
                        trailing: _Rating(system),
                        onTap: () => Navigator.pop(context, system),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
