import 'dart:async';
import 'dart:convert';
import 'dart:io' show zlib;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';

import 'asset_categories.dart';
import 'characters.dart';
import 'eve_cache.dart';
import 'eve_sso.dart';
import 'isk.dart';
import 'item_catalog.dart';
import 'item_database.dart';

final _categoryIndex = zlib.decode(base64Decode(assetCategoryIndex));

String assetCategory(int type) => type >= 0 && type < _categoryIndex.length
    ? assetCategoryNames[_categoryIndex[type]]
    : assetCategoryNames.first;

typedef InventoryLine = ({
  int type,
  String category,
  int location,
  String name,
  String path,
  int quantity,
  String search,
});
typedef InventoryCategory = ({String name, List<InventoryLine> lines});
typedef InventoryGroup = ({
  int id,
  String place,
  bool structure,
  List<InventoryLine> lines,
});

Future<({Map<int, String> names, bool missing})> inventoryNames(
  Esi api,
  List<Asset> items,
) async {
  final types = <int>{}, places = <int>{};
  for (final item in items) {
    types.add(item.type);
    // Item and structure IDs must never go to the public names endpoint.
    if (item.kind == 'station' || item.kind == 'solar_system') {
      places.add(item.location);
    }
  }
  final names = <int, String>{};
  var missing = false;
  Future<void> lookup(Set<int> ids) async {
    if (ids.isEmpty) return;
    try {
      final resolved = await api.skillNames(ids);
      for (final id in ids) {
        final name = resolved[id];
        if (name != null) names[id] = name;
      }
    } catch (_) {
      missing = true;
    }
  }

  Future<void> lookupTypes() async {
    // A single names request holds 1,000 IDs. For larger lists use the
    // bundled catalog and leave only unpublished or new types for ESI.
    if (types.length > 1000) {
      try {
        final catalog = await ItemCatalog.load();
        for (final type in types) {
          final item = catalog.byId[type];
          if (item != null) names[type] = item.name;
        }
        types.removeWhere(catalog.byId.containsKey);
      } catch (_) {
        // The inventory is still usable if the bundled index cannot load.
      }
    }
    await lookup(types);
  }

  await (lookupTypes(), lookup(places)).wait;
  return (names: names, missing: missing);
}

Future<List<InventoryGroup>> prepareInventory(
  List<Asset> items,
  Map<int, String> names,
) async {
  if (items.length < 2000) return groupAssets(items, names);
  return compute(_prepare, (items, names), debugLabel: 'Group inventory');
}

List<InventoryGroup> _prepare((List<Asset>, Map<int, String>) data) =>
    groupAssets(data.$1, data.$2);

List<InventoryGroup> groupAssets(List<Asset> items, Map<int, String> names) {
  final byId = {for (final item in items) item.id: item};
  final groups = <int, InventoryGroup>{};
  final flags = <String, String>{};
  final searches = <(int, String), String>{};
  final words = RegExp(r'([a-z])([A-Z])');
  String label(Asset item) => names[item.type] ?? 'Type #${item.type}';
  for (final item in items) {
    final seen = {item.id};
    final parents = <String>[];
    var root = item;
    while (root.kind == 'item') {
      final parent = byId[root.location];
      if (parent == null || !seen.add(parent.id)) break;
      parents.add(label(parent));
      root = parent;
    }
    final id = root.location;
    final place = switch (root.kind) {
      'station' => names[id] ?? 'Station #$id',
      'solar_system' => names[id] ?? 'System #$id',
      _ => 'Location #$id',
    };
    final group = groups.putIfAbsent(
      id,
      () => (
        id: id,
        place: place,
        structure: root.kind == 'item' || root.kind == 'other',
        lines: <InventoryLine>[],
      ),
    );
    final flag = flags[item.flag] ??= item.flag.replaceAllMapped(
      words,
      (m) => '${m[1]} ${m[2]}',
    );
    final path = parents.isEmpty && !item.copy
        ? flag
        : [
            ...parents.reversed,
            flag,
            if (item.copy) 'Blueprint copy',
          ].join(' › ');
    final name = label(item);
    group.lines.add((
      type: item.type,
      category: assetCategory(item.type),
      location: id,
      name: name,
      path: path,
      search: searches[(item.type, path)] ??= '$name $path'.toLowerCase(),
      quantity: item.quantity,
    ));
  }
  for (final group in groups.values) {
    group.lines.sort((a, b) => a.name.compareTo(b.name));
  }
  return groups.values.toList()..sort((a, b) => a.place.compareTo(b.place));
}

Future<List<InventoryGroup>> searchInventory(
  List<InventoryGroup> groups,
  String query,
  bool Function() cancelled, {
  bool byCategory = false,
}) async {
  if (query.isEmpty) return groups;
  final categories = byCategory
      ? assetCategoryNames
            .where((name) => name.toLowerCase().contains(query))
            .toSet()
      : const <String>{};
  final matches = <InventoryGroup>[];
  var scanned = 0;
  for (final group in groups) {
    if (group.place.toLowerCase().contains(query) ||
        (group.structure && group.id.toString().contains(query))) {
      matches.add(group);
      continue;
    }
    final lines = <InventoryLine>[];
    for (final line in group.lines) {
      if (line.search.contains(query) || categories.contains(line.category)) {
        lines.add(line);
      }
      if (++scanned % 2000 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) return const [];
      }
    }
    if (lines.isNotEmpty) {
      matches.add((
        id: group.id,
        place: group.place,
        structure: group.structure,
        lines: lines,
      ));
    }
  }
  return matches;
}

class AssetsScreen extends StatelessWidget {
  const AssetsScreen(this.roster, {super.key});
  final CharacterRoster roster;

  @override
  Widget build(BuildContext context) {
    final pilot = roster.active;
    if (pilot != null && roster.hasAssets(pilot)) {
      return _Inventory(roster, pilot, key: ValueKey(pilot.id));
    }
    if (roster.busy) return const Center(child: CircularProgressIndicator());
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            const Icon(
              Icons.inventory_2_outlined,
              size: 44,
              color: Color(0xff80deea),
            ),
            const SizedBox(height: 16),
            Text(
              pilot?.name ?? 'Personal assets',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            Text(
              pilot == null
                  ? newPilotNotice
                  : 'Sign in as ${pilot.name} to see items by location, including ship and container contents. Access is read-only.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            if (pilot != null)
              Text(assetsScope, style: Theme.of(context).textTheme.bodySmall),
            if (roster.error != null)
              Text(
                roster.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.lock_open_outlined),
              label: Text(
                !roster.ready
                    ? 'Retry'
                    : pilot == null
                    ? 'Add pilot'
                    : 'Authorize with EVE',
              ),
              onPressed: !roster.ready
                  ? roster.load
                  : pilot == null
                  ? roster.add
                  : () => roster.connectAssets(pilot),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _Prepared = ({
  int pilot,
  bool structures,
  List<InventoryGroup> groups,
  Set<int> unavailable,
  Set<int> fallbacks,
  DateTime saved,
});

class _Inventory extends StatefulWidget {
  const _Inventory(this.roster, this.pilot, {super.key});
  final CharacterRoster roster;
  final Pilot pilot;
  @override
  State<_Inventory> createState() => _InventoryState();
}

class _InventoryState extends State<_Inventory> {
  List<InventoryGroup> groups = [];
  List<InventoryGroup> matches = [];
  bool byCategory = false;
  final openCategories = <String>{};
  List<InventoryCategory> categories = [];
  Map<int, String> places = {};
  final rows = <Object>[];
  int count = 0;
  int searchVersion = 0;
  Timer? debounce;
  String progress = 'Loading inventory…';
  bool searching = false;
  final scroll = ScrollController();

  @override
  void dispose() {
    debounce?.cancel();
    scroll.dispose();
    super.dispose();
  }

  void rebuildRows() {
    rows.clear();
    count = 0;
    if (byCategory) {
      for (final category in categories) {
        count += category.lines.length;
        rows.add(category);
        if (query.isNotEmpty || openCategories.contains(category.name)) {
          rows.addAll(category.lines);
        }
      }
      return;
    }
    for (final group in matches) {
      count += group.lines.length;
      rows.add(group);
      if (query.isNotEmpty || expanded.contains(group.id)) {
        rows.addAll(group.lines);
      }
    }
  }

  Future<void> filter(String value) async {
    final version = ++searchVersion;
    bool cancelled() => !mounted || version != searchVersion;
    final result = await searchInventory(
      groups,
      value,
      cancelled,
      byCategory: byCategory,
    );
    if (cancelled()) return;
    final grouped = <String, Map<String, List<InventoryLine>>>{};
    if (byCategory) {
      var scanned = 0;
      for (final group in result) {
        for (final line in group.lines) {
          final items = grouped[line.category] ??= {};
          (items[line.name] ??= []).add(line);
          if (++scanned % 2000 == 0) {
            await Future<void>.delayed(Duration.zero);
            if (cancelled()) return;
          }
        }
      }
    }
    // Sort distinct names once. Equal items keep the existing location order.
    final sections = <InventoryCategory>[];
    for (final category in grouped.keys.toList()..sort()) {
      final items = grouped[category]!;
      sections.add((
        name: category,
        lines: [
          for (final item in items.keys.toList()..sort()) ...items[item]!,
        ],
      ));
    }
    if (value != query && scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      query = value;
      matches = result;
      categories = sections;
      places = byCategory
          ? {for (final group in matches) group.id: group.place}
          : {};
      searching = false;
      rebuildRows();
    });
  }

  void switchView(bool showCategories) {
    if (showCategories == byCategory) return;
    debounce?.cancel();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      byCategory = showCategories;
      searching = true;
      rows.clear();
    });
    filter(requestedQuery);
  }

  void search(String input) {
    debounce?.cancel();
    searchVersion++;
    final value = input.trim().toLowerCase();
    requestedQuery = value;
    setState(() => searching = true);
    debounce = Timer(const Duration(milliseconds: 200), () => filter(value));
  }

  final expanded = <int>{};
  String query = '';
  String requestedQuery = '';
  bool loading = true;
  bool reconnect = false;
  bool missingNames = false;
  final unavailable = <int>{};
  final systemFallbacks = <int>{};
  bool hasNumberedLocations = false;
  bool lookupFailed = false;
  String? error;

  Future<void> authorizeLocations() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Resolve locations'),
        content: Text(
          'Sign in as ${widget.pilot.name} to look up player structures. EVE only shares names this pilot can access. Other locations will keep their IDs.\n\n$structuresScope',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Authorize with EVE'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await widget.roster.connectStructures(widget.pilot);
    if (!mounted) return;
    if (widget.roster.error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.roster.error!)));
      return;
    }
    await load();
  }

  Future<void> resolveLocations(List<InventoryGroup> updated) async {
    final pending = updated.where((g) => g.structure).toList();
    hasNumberedLocations = pending.isNotEmpty;
    unavailable.clear();
    systemFallbacks.clear();
    lookupFailed = false;
    if (pending.isEmpty) return;
    final resolved = <int, String>{};
    for (final group in pending) {
      if (!mounted) return;
      if (!widget.roster.hasStructures(widget.pilot)) break;
      setState(
        () => progress =
            'Resolving location ${resolved.length + unavailable.length + 1} of ${pending.length}',
      );
      try {
        final label = await widget.roster.structureName(widget.pilot, group.id);
        if (label == null || label.trim().isEmpty) {
          unavailable.add(group.id);
        } else {
          resolved[group.id] = label;
        }
      } on CacheMiss {
        // A restricted structure may never have had a name saved. Continue
        // with later cached stations, then try the public systems directory.
        unavailable.add(group.id);
      } catch (_) {
        lookupFailed = true;
        break;
      }
    }
    // Include unattempted IDs when EVE throttles or interrupts private lookups.
    final unresolved = pending.map((g) => g.id).toSet()
      ..removeAll(resolved.keys);
    if (mounted && unresolved.isNotEmpty) {
      setState(() => progress = 'Looking up last known systems…');
      try {
        final systems = await widget.roster.lastKnownSystems(
          widget.pilot,
          unresolved,
        );
        for (final entry in systems.entries) {
          systemFallbacks.add(entry.key);
          resolved[entry.key] = '${entry.value} · Location #${entry.key}';
        }
      } catch (_) {
        lookupFailed = true;
      }
    }
    for (var i = 0; i < updated.length; i++) {
      final group = updated[i];
      final label = resolved[group.id];
      if (label != null) {
        updated[i] = (
          id: group.id,
          place: label,
          structure: true,
          lines: group.lines,
        );
      }
    }
    updated.sort((a, b) => a.place.compareTo(b.place));
  }

  @override
  void initState() {
    super.initState();
    startWhenReady();
  }

  bool started = false;

  @override
  void didUpdateWidget(_Inventory oldWidget) {
    super.didUpdateWidget(oldWidget);
    startWhenReady();
  }

  void startWhenReady() {
    if (started || widget.roster.busy) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || started || widget.roster.busy) return;
      started = true;
      restoreOrLoad();
    });
  }

  Future<void> restoreOrLoad() async {
    final cache = widget.roster.esi.cache;
    final prepared = cache?.preparedInventory;
    if (cache != null &&
        prepared is _Prepared &&
        prepared.pilot == widget.pilot.id &&
        prepared.structures == widget.roster.hasStructures(widget.pilot)) {
      groups = prepared.groups;
      unavailable.addAll(prepared.unavailable);
      systemFallbacks.addAll(prepared.fallbacks);
      hasNumberedLocations = groups.any((g) => g.structure);
      if (groups.length == 1) expanded.add(groups.single.id);
      await filter(requestedQuery);
      if (!mounted) return;
      if (cache.clock().difference(prepared.saved) < const Duration(hours: 1) &&
          !cache.stale(widget.pilot.id, 'assets')) {
        setState(() => loading = false);
        return;
      }
    }
    await load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      progress = 'Loading inventory…';
      error = null;
      reconnect = false;
    });
    try {
      final items = await widget.roster.readAssets(
        widget.pilot,
        onPage: (page, total) {
          if (!mounted) return false;
          setState(() => progress = 'Inventory page $page of $total');
          return true;
        },
      );
      if (!mounted) return;
      setState(
        () => progress =
            'Looking up names for ${formatQuantity(items.length)} stacks…',
      );
      final labels = await inventoryNames(widget.roster.esi, items);
      if (!mounted) return;
      missingNames = labels.missing;
      setState(
        () => progress = 'Organizing ${formatQuantity(items.length)} stacks…',
      );
      final updated = await prepareInventory(items, labels.names);
      if (!mounted) return;
      if (updated.any((g) => g.structure)) {
        // Let pilots browse while the individual structure requests finish.
        groups = updated.toList();
        debounce?.cancel();
        await filter(requestedQuery);
        if (!mounted) return;
      }
      await resolveLocations(updated);
      if (!mounted) return;
      groups = updated;
      final cache = widget.roster.esi.cache;
      final saved = cache?.saved[(pilot: widget.pilot.id, key: 'assets')];
      if (cache != null &&
          saved != null &&
          !missingNames &&
          !lookupFailed &&
          widget.roster.active?.id == widget.pilot.id) {
        cache.preparedInventory = (
          pilot: widget.pilot.id,
          structures: widget.roster.hasStructures(widget.pilot),
          groups: groups,
          unavailable: unavailable.toSet(),
          fallbacks: systemFallbacks.toSet(),
          saved: saved,
        );
      }
      expanded.retainAll(groups.map((g) => g.id).toSet());
      if (groups.length == 1) expanded.add(groups.single.id);
      debounce?.cancel();
      await filter(requestedQuery);
    } on SignInFailure catch (e) {
      searchVersion++;
      searching = false;
      matches = [];
      categories = [];
      places = {};
      rows.clear();
      groups = [];
      error = e.message;
      reconnect = true;
    } catch (_) {
      error = 'Could not load your assets. Please retry.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disabled = loading || widget.roster.busy;
    final locations = matches.length;
    return Column(
      children: [
        Container(
          color: const Color(0xff142338),
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.pilot.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 7),
                      ),
                      textStyle: WidgetStatePropertyAll(
                        TextStyle(fontSize: 13),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(value: false, label: Text('Locations')),
                      ButtonSegment(value: true, label: Text('Categories')),
                    ],
                    selected: {byCategory},
                    onSelectionChanged: (values) => switchView(values.single),
                  ),
                  IconButton(
                    tooltip: 'Refresh assets',
                    onPressed: disabled ? null : refreshNow(load),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              TextField(
                onChanged: search,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.search),
                  hintText: byCategory
                      ? 'Search categories, items or locations'
                      : 'Search items or locations',
                ),
              ),
            ],
          ),
        ),
        if (loading) Text(progress),
        if (loading || searching) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              if (!disabled) await refreshNow(load)();
            },
            child: ListView.builder(
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: rows.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (error != null) ...[
                          Text(widget.roster.error ?? error!),
                          TextButton(
                            onPressed: disabled
                                ? null
                                : () async {
                                    if (reconnect) {
                                      await widget.roster.connectAssets(
                                        widget.pilot,
                                      );
                                      if (!mounted ||
                                          widget.roster.error != null) {
                                        return;
                                      }
                                    }
                                    await load();
                                  },
                            child: Text(reconnect ? 'Reconnect' : 'Retry'),
                          ),
                        ],
                        if (missingNames)
                          const Text(
                            'Some names are unavailable. Refresh to retry.',
                          ),
                        if (hasNumberedLocations &&
                            !widget.roster.hasStructures(widget.pilot))
                          TextButton.icon(
                            onPressed: disabled ? null : authorizeLocations,
                            icon: const Icon(Icons.location_searching),
                            label: const Text('Resolve locations'),
                          ),
                        if (lookupFailed)
                          const Text(
                            'Some location lookups failed. Refresh to retry.',
                          ),
                        if (rows.isNotEmpty)
                          Text(
                            '${formatQuantity(count)} ${count == 1 ? "stack" : "stacks"} · ${formatQuantity(locations)} ${locations == 1 ? "location" : "locations"}'
                            '${byCategory ? ' · ${categories.length} ${categories.length == 1 ? "category" : "categories"}' : ''}',
                          )
                        else if (!loading && !searching && error == null)
                          Text(
                            query.isEmpty
                                ? 'No assets found'
                                : 'No matching assets',
                          ),
                      ],
                    ),
                  );
                }
                final row = rows[index - 1];
                if (row is InventoryCategory) {
                  final open = openCategories.contains(row.name);
                  return ListTile(
                    tileColor: const Color(0xff18263a),
                    leading: Icon(
                      itemCategoryIcon(row.name),
                      color: const Color(0xff83e7f3),
                    ),
                    title: Text(row.name),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatQuantity(row.lines.length)),
                        if (query.isEmpty)
                          Icon(open ? Icons.expand_less : Icons.expand_more),
                      ],
                    ),
                    onTap: query.isNotEmpty
                        ? null
                        : () => setState(() {
                            if (!openCategories.remove(row.name)) {
                              openCategories.add(row.name);
                            }
                            rebuildRows();
                          }),
                  );
                }
                if (row is InventoryGroup) {
                  final open = query.isNotEmpty || expanded.contains(row.id);
                  return ListTile(
                    tileColor: const Color(0xff18263a),
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(row.place),
                    subtitle: systemFallbacks.contains(row.id)
                        ? const Text(
                            'Last known system · Structure name unavailable',
                          )
                        : unavailable.contains(row.id)
                        ? const Text('Name unavailable to this pilot')
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatQuantity(row.lines.length)),
                        if (query.isEmpty)
                          Icon(open ? Icons.expand_less : Icons.expand_more),
                      ],
                    ),
                    onTap: query.isNotEmpty
                        ? null
                        : () => setState(() {
                            if (!expanded.remove(row.id)) expanded.add(row.id);
                            rebuildRows();
                          }),
                  );
                }
                final line = row as InventoryLine;
                final quantity = formatQuantity(line.quantity);
                return ListTile(
                  dense: true,
                  title: Text(line.name),
                  onTap: () =>
                      openDatabase(context, widget.roster, type: line.type),
                  subtitle: Text(
                    byCategory
                        ? '${places[line.location]}${systemFallbacks.contains(line.location) ? " · Last known system" : ""}\n${line.path}'
                        : line.path,
                  ),
                  trailing: Text(
                    '× $quantity',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
