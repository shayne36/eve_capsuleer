import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'route_map.dart';

// The optional IDs identify the departing structure on each side of a pair.
class JumpBridge {
  const JumpBridge(
    this.from,
    this.to, {
    this.both = true,
    this.enabled = true,
    this.entry,
    this.reverseEntry,
  });
  final int from, to;
  final int? entry, reverseEntry;
  final bool both, enabled;
  (int, int) get key => from < to ? (from, to) : (to, from);

  JumpBridge toggle() => JumpBridge(
    from,
    to,
    both: both,
    enabled: !enabled,
    entry: entry,
    reverseEntry: reverseEntry,
  );
  JumpBridge merge(JumpBridge next) {
    final reversed = next.from == to;
    return JumpBridge(
      from,
      to,
      enabled: enabled,
      both: both || reversed || next.both,
      entry: (reversed ? next.reverseEntry : next.entry) ?? entry,
      reverseEntry: (reversed ? next.entry : next.reverseEntry) ?? reverseEntry,
    );
  }

  Map<String, dynamic> toJson() => {
    'from': from,
    'to': to,
    'both': both,
    'enabled': enabled,
    'entry': ?entry,
    'reverse': ?reverseEntry,
  };
  factory JumpBridge.fromJson(Map<String, dynamic> row) => JumpBridge(
    row['from'],
    row['to'],
    both: row['both'],
    enabled: row['enabled'],
    entry: row['entry'],
    reverseEntry: row['reverse'],
  );
}

class BridgeNetwork {
  BridgeNetwork(Iterable<JumpBridge> links, {this.enabled = true})
    : links = List.unmodifiable(links);
  final List<JumpBridge> links;
  final bool enabled;
  late final int active = links.where((l) => l.enabled).length;

  // Build an overlay instead of modifying the shared stargate map.
  late final Map<int, Map<int, int?>> edges = _edges();
  Map<int, Map<int, int?>> _edges() {
    final result = <int, Map<int, int?>>{};
    if (enabled) {
      for (final b in links.where((b) => b.enabled)) {
        (result[b.from] ??= {})[b.to] = b.entry;
        if (b.both) (result[b.to] ??= {})[b.from] = b.reverseEntry;
      }
    }
    return result;
  }

  BridgeNetwork add(Iterable<JumpBridge> incoming) {
    final merged = {for (final b in links) b.key: b};
    for (final b in incoming) {
      merged[b.key] = merged[b.key]?.merge(b) ?? b;
    }
    return BridgeNetwork(merged.values, enabled: enabled);
  }
}

typedef BridgeImport = ({List<JumpBridge> links, List<int> invalid});

BridgeImport parseBridges(String text, RouteMap map) {
  final names = {for (final s in map.systems.values) s.search: s.id};
  int? lookup(String name) {
    final id = int.tryParse(name);
    return map.systems.containsKey(id) ? id : names[name.toLowerCase()];
  }

  final links = <JumpBridge>[];
  final invalid = <int>[];
  final separator = RegExp(r'\s*(<->|<=>|↔|⇄|->|=>|→|»|,|\t)\s*');
  final idPrefix = RegExp(r'^(\d+)\s+(.+)$');
  for (final (i, line) in const LineSplitter().convert(text).indexed) {
    final raw = line.trim();
    if (raw.isEmpty || raw.startsWith('#') || raw.startsWith('//')) continue;
    final prefix = lookup(raw.split(separator).first.trim()) != null
        ? null
        : idPrefix.firstMatch(raw);
    final structure = int.tryParse(prefix?[1] ?? '0');
    final pair = prefix?[2] ?? raw;
    final match = separator.firstMatch(pair);
    final from = match == null
        ? null
        : lookup(pair.substring(0, match.start).trim());
    final to = match == null ? null : lookup(pair.substring(match.end).trim());
    if (from == null ||
        to == null ||
        from == to ||
        structure == null ||
        structure < 0) {
      invalid.add(i + 1);
      continue;
    }
    links.add(
      JumpBridge(
        from,
        to,
        entry: structure == 0 ? null : structure,
        both: const {'<->', '<=>', '↔', '⇄', ',', '\t'}.contains(match![1]),
      ),
    );
  }
  return (links: BridgeNetwork([]).add(links).links, invalid: invalid);
}

class BridgeStore {
  const BridgeStore(this.pilot);
  final int pilot;
  static const _vault = FlutterSecureStorage();
  String get key => 'eve.jump_bridges.v1.$pilot';
  Future<BridgeNetwork> load(RouteMap map) async {
    final raw = await _vault.read(key: key);
    if (raw == null) return BridgeNetwork([]);
    final data = jsonDecode(raw);
    final links = (data['links'] as List).map((e) => JumpBridge.fromJson(e));
    return BridgeNetwork(
      links.where(
        (b) =>
            map.systems.containsKey(b.from) &&
            map.systems.containsKey(b.to) &&
            b.from != b.to,
      ),
      enabled: data['enabled'],
    );
  }

  Future<void> save(BridgeNetwork network) => network.links.isEmpty
      ? clear()
      : _vault.write(
          key: key,
          value: jsonEncode({
            'enabled': network.enabled,
            'links': network.links,
          }),
        );
  Future<void> clear() => _vault.delete(key: key);
}
