import 'package:material_ui/material_ui.dart';

import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'local_date.dart';
import 'planetary_data.dart';
import 'training.dart' show countdown;

const _cyan = Color(0xff83e7f3);
const _card = Color(0xff152437);
const _muted = TextStyle(color: Color(0xffb4c5d9), fontSize: 13);

String _volume(num value) {
  final parts = value.toStringAsFixed(3).split('.');
  final fraction = parts.last.replaceFirst(RegExp(r'0+$'), '');
  return '${formatQuantity(int.parse(parts.first))}${fraction.isEmpty ? "" : ".$fraction"} m³';
}

class ColonyDetails extends StatefulWidget {
  const ColonyDetails({
    required this.roster,
    required this.pilot,
    required this.planetId,
    required this.title,
    required this.refresh,
    super.key,
  });
  final CharacterRoster roster;
  final Pilot pilot;
  final int planetId;
  final String title;
  final Future<void> Function() refresh;

  @override
  State<ColonyDetails> createState() => _ColonyDetailsState();
}

class _ColonyDetailsState extends State<ColonyDetails> {
  bool refreshing = false, failed = false;
  ColonyLayout? previous;
  Future<ColonyCatalog>? catalog;

  PlanetaryReport? get report => widget.roster.planetReports[widget.pilot.id];

  Future<void> refresh() async {
    if (refreshing || widget.roster.busy) return;
    final old = report;
    setState(() => refreshing = true);
    try {
      await widget.refresh();
    } finally {
      if (mounted) {
        setState(() {
          refreshing = false;
          failed = identical(report, old);
          previous = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.roster,
    builder: (context, _) {
      final current = report;
      final colony = current?.colonies
          .where((c) => c.id == widget.planetId)
          .firstOrNull;
      final layout = colony?.layout;
      final active =
          widget.roster.active?.id == widget.pilot.id &&
          widget.roster.canRead(widget.pilot, PilotAccess.planets);
      if (!active) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('Pilot unavailable.')),
        );
      }
      if (layout != null && !identical(previous, layout)) {
        previous = layout;
        catalog = widget.roster.esi.colonyCatalog(layout);
      }
      return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xff28374e),
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Colony details',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  [
                    widget.pilot.name,
                    if (colony != null) colony.type,
                  ].join(' · '),
                  style: _muted,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh planet',
                onPressed: refreshing || widget.roster.busy
                    ? null
                    : refreshNow(refresh),
                icon: const Icon(Icons.refresh),
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Storage'),
                Tab(text: 'Installations'),
              ],
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                _ColonyLocation(
                  planet: colony == null
                      ? widget.title
                      : current!.planet(colony),
                  system: colony == null ? null : current!.system(colony),
                ),
                Expanded(
                  child: layout == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                colony == null
                                    ? 'Colony no longer available.'
                                    : 'Colony layout unavailable.',
                              ),
                              if (refreshing)
                                const LinearProgressIndicator()
                              else
                                TextButton(
                                  onPressed: refreshNow(refresh),
                                  child: const Text('Retry'),
                                ),
                            ],
                          ),
                        )
                      : FutureBuilder<ColonyCatalog>(
                          future: catalog,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }
                            final data =
                                snapshot.data ??
                                const ColonyCatalog({}, {}, incomplete: true);
                            final stores = data.storage(layout);
                            final total = data.totalStorage(layout);
                            final sorted = layout.pins.toList()
                              ..sort((a, b) {
                                final byName = data
                                    .name(a.type)
                                    .compareTo(data.name(b.type));
                                return byName == 0
                                    ? a.id.compareTo(b.id)
                                    : byName;
                              });
                            Widget page(String key, List<Widget> children) =>
                                RefreshIndicator(
                                  onRefresh: refreshNow(refresh),
                                  child: ListView(
                                    key: PageStorageKey(key),
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      12,
                                      12,
                                      24,
                                    ),
                                    children: children,
                                  ),
                                );
                            return Column(
                              children: [
                                if (refreshing)
                                  const LinearProgressIndicator(minHeight: 2),
                                if (failed || data.incomplete)
                                  ListTile(
                                    title: Text(
                                      failed
                                          ? 'Refresh failed. Showing previous layout.'
                                          : 'Some types or schematics are unavailable.',
                                    ),
                                    trailing: TextButton(
                                      onPressed: refreshing
                                          ? null
                                          : refreshNow(refresh),
                                      child: const Text('Retry'),
                                    ),
                                  ),
                                Expanded(
                                  child: TabBarView(
                                    children: [
                                      page('storage', [
                                        if (total != null &&
                                            total.capacity > 0) ...[
                                          _Usage(
                                            title: 'Total storage',
                                            used: total.used,
                                            capacity: total.capacity,
                                          ),
                                          const SizedBox(height: 12),
                                        ],
                                        if (stores.isEmpty)
                                          Center(
                                            child: Text(
                                              total == null
                                                  ? 'Storage capacity unavailable.'
                                                  : 'No storage installed.',
                                            ),
                                          ),
                                        for (final pin in stores)
                                          Card(
                                            color: _card,
                                            child: Padding(
                                              padding: const EdgeInsets.all(14),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  _Usage(
                                                    title: data.pinName(
                                                      layout,
                                                      pin,
                                                    ),
                                                    pin: pin,
                                                    used: data.used(pin),
                                                    capacity: data
                                                        .types[pin.type]!
                                                        .capacity!,
                                                  ),
                                                  const Divider(height: 22),
                                                  _Contents(pin, data),
                                                ],
                                              ),
                                            ),
                                          ),
                                        if (total == null)
                                          const Padding(
                                            padding: EdgeInsets.all(12),
                                            child: Text(
                                              'Unidentified buildings and their contents are listed under Installations.',
                                              style: _muted,
                                            ),
                                          ),
                                      ]),
                                      page('installations', [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            4,
                                            0,
                                            4,
                                            10,
                                          ),
                                          child: Text(
                                            [
                                              '${layout.pins.length} installations',
                                              if (layout.links
                                                  case final links?)
                                                '$links links',
                                              '${layout.routes.length} routes',
                                            ].join(' · '),
                                            style: _muted,
                                          ),
                                        ),
                                        for (final pin in sorted)
                                          _Installation(
                                            pin,
                                            layout,
                                            data,
                                            key: PageStorageKey(pin.id),
                                          ),
                                      ]),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _ColonyLocation extends StatelessWidget {
  const _ColonyLocation({required this.planet, required this.system});
  final String planet;
  final String? system;

  @override
  Widget build(BuildContext context) {
    Widget field(IconData icon, String label, String name) => Expanded(
      child: Row(
        children: [
          Icon(icon, color: _cyan, size: 21),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: _muted),
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return ColoredBox(
      color: const Color(0xff192b41),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            field(Icons.public, 'Planet', planet),
            const SizedBox(width: 12),
            field(
              Icons.wb_sunny_outlined,
              'Solar system',
              system ?? 'Unavailable',
            ),
          ],
        ),
      ),
    );
  }
}

class _FacilityTitle extends StatelessWidget {
  const _FacilityTitle(this.name, this.pin);
  final String name;
  final PlanetPin pin;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        name,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      Text('Pin #${pin.id}', style: _muted),
    ],
  );
}

class _Usage extends StatelessWidget {
  const _Usage({
    required this.title,
    required this.used,
    required this.capacity,
    this.pin,
  });
  final String title;
  final PlanetPin? pin;
  final num? used;
  final num capacity;
  @override
  Widget build(BuildContext context) {
    final amount = used;
    final fraction = amount == null ? null : amount / capacity;
    final color = fraction != null && fraction >= 0.9 ? Colors.amber : _cyan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: pin == null
                  ? Text(title, style: Theme.of(context).textTheme.titleMedium)
                  : _FacilityTitle(title, pin!),
            ),
            if (fraction != null)
              Text(
                '${(fraction * 100).toStringAsFixed(1)}%',
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (amount == null)
          Text(
            'Capacity ${_volume(capacity)} · Usage unavailable',
            style: _muted,
          )
        else ...[
          LinearProgressIndicator(
            value: fraction!.clamp(0.0, 1.0),
            minHeight: 6,
            color: color,
            backgroundColor: const Color(0xff304158),
          ),
          const SizedBox(height: 6),
          Text('${_volume(amount)} of ${_volume(capacity)} used'),
          Text(
            '${_volume((capacity - amount).clamp(0, capacity))} free',
            style: _muted,
          ),
        ],
      ],
    );
  }
}

class _Contents extends StatelessWidget {
  const _Contents(this.pin, this.data);
  final PlanetPin pin;
  final ColonyCatalog data;

  @override
  Widget build(BuildContext context) {
    final items = pin.contents;
    if (items == null) {
      return const Text('Contents not reported by EVE.', style: _muted);
    }
    if (items.isEmpty) return const Text('Empty', style: _muted);
    return Column(
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(data.name(item.type))),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${formatQuantity(item.quantity)} units',
                      style: const TextStyle(color: _cyan),
                    ),
                    if (data.volume(item) case final volume?)
                      Text(_volume(volume), style: _muted),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Installation extends StatelessWidget {
  const _Installation(this.pin, this.layout, this.data, {super.key});
  final PlanetPin pin;
  final ColonyLayout layout;
  final ColonyCatalog data;

  String item(({int type, num quantity}) item) {
    final qty = item.quantity;
    final text = qty == qty.truncate()
        ? formatQuantity(qty.toInt())
        : qty.toString();
    return '$text × ${data.name(item.type)}';
  }

  String building(int id) {
    final other = layout.pins.where((p) => p.id == id).firstOrNull;
    return other == null ? 'Pin #$id' : data.pinName(layout, other);
  }

  @override
  Widget build(BuildContext context) {
    final recipe = data.schematics[pin.schematic];
    final extractor = pin.extractor;
    final capacity = data.types[pin.type]?.capacity;
    final routes = layout.routes.where(
      (r) => r.from == pin.id || r.to == pin.id,
    );
    final subtitle = [
      if (capacity != null && capacity > 0) '${_volume(capacity)} capacity',
      if (pin.schematic != null) recipe?.name ?? 'Schematic #${pin.schematic}',
      if (extractor != null) ...[
        if (extractor.product case final product?) data.name(product),
        '${extractor.heads} heads',
      ],
    ];
    return Card(
      color: _card,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: _FacilityTitle(data.pinName(layout, pin), pin),
        subtitle: subtitle.isEmpty
            ? null
            : Text(subtitle.join(' · '), style: _muted),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        expandedAlignment: Alignment.centerLeft,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          if (recipe != null) ...[
            Text(
              'Per cycle · ${countdown(Duration(seconds: recipe.seconds))}',
              style: const TextStyle(color: _cyan),
            ),
            for (final input in recipe.inputs) Text('Needs ${item(input)}'),
            for (final output in recipe.outputs)
              Text('Produces ${item(output)}'),
          ],
          if (extractor?.end case final expiry?)
            Text(
              '${expiry.isAfter(DateTime.now()) ? "Ends" : "Ended"} ${TimeMode.of(context).timestamp(expiry)}',
            ),
          if (pin.contents != null || (capacity ?? 0) > 0) ...[
            const SizedBox(height: 8),
            const Text('Contents', style: TextStyle(color: _cyan)),
            _Contents(pin, data),
          ],
          if (routes.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Routes', style: TextStyle(color: _cyan)),
            for (final r in routes)
              Text(
                r.from == pin.id
                    ? '${item(r.item)} → ${building(r.to)}'
                    : '${item(r.item)} ← ${building(r.from)}',
              ),
          ],
        ],
      ),
    );
  }
}
