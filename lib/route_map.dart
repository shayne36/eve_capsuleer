import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;

enum SecurityBand {
  high('High-sec'),
  low('Low-sec'),
  nullSec('Null-sec');

  const SecurityBand(this.label);
  final String label;
}

class StarSystem {
  StarSystem(this.id, this.name, this.region, this.security, this.gates)
    : search = name.toLowerCase();
  final int id;
  final String name, region, search;
  final double security;
  final List<int> gates;
  SecurityBand get band => security >= 0.45
      ? SecurityBand.high
      : security > 0
      ? SecurityBand.low
      : SecurityBand.nullSec;
  String get rating {
    final rounded = (security * 10).round();
    return ((security > 0 && rounded == 0 ? 1 : rounded) / 10).toStringAsFixed(
      1,
    );
  }
}

enum RouteMode {
  shortest('Shortest', 'Fewest jumps, regardless of security.'),
  safer('Safer', 'Prefers high-sec. Low-sec or null-sec may be unavoidable.'),
  lessSecure('Less secure', 'Prefers low-sec over high-sec and null-sec.');

  const RouteMode(this.label, this.hint);
  final String label, hint;

  // CCP's route calculation guide, using the default security penalty of 50.
  static final _penalty = math.exp(0.15 * 50);
  double cost(SecurityBand band) {
    if (this == shortest) return 1;
    if (band == SecurityBand.nullSec) return 2 * _penalty;
    if (this == safer) return band == SecurityBand.high ? 1 : _penalty;
    return band == SecurityBand.low ? 0.9 : _penalty;
  }
}

class RouteMap {
  RouteMap(this.build, this.systems);
  final int build;
  final Map<int, StarSystem> systems;

  static Future<RouteMap> load() async => compute(
    decode,
    await rootBundle.load('assets/route_map.bin'),
    debugLabel: 'Read stargate map',
  );

  static RouteMap decode(ByteData data) {
    final raw = jsonDecode(
      utf8.decode(zlib.decode(Uint8List.sublistView(data))),
    );
    final systems = <int, StarSystem>{};
    for (final e in (raw['systems'] as Map).entries) {
      final id = int.parse(e.key);
      final row = e.value;
      systems[id] = StarSystem(
        id,
        row[0],
        raw['regions'][row[1].toString()],
        (row[2] as num).toDouble(),
        List<int>.from(row[3]),
      );
    }
    return RouteMap(raw['build'], systems);
  }

  List<StarSystem> search(String term) {
    final text = term.trim().toLowerCase();
    final id = int.tryParse(text);
    final prefix = <StarSystem>[], other = <StarSystem>[];
    for (final s in systems.values) {
      if (s.id == id || s.search.startsWith(text)) {
        prefix.add(s);
      } else if (s.search.contains(text)) {
        other.add(s);
      }
    }
    int compare(StarSystem a, StarSystem b) => a.search.compareTo(b.search);
    return [...prefix..sort(compare), ...other..sort(compare)];
  }

  // Dijkstra over static stargates and the pilot's enabled directions.
  List<StarSystem>? route(
    int from,
    int to,
    RouteMode mode, {
    Map<int, Map<int, int?>> bridges = const {},
  }) {
    if (!systems.containsKey(from) || !systems.containsKey(to)) return null;
    final queue = HeapPriorityQueue<({int id, double cost})>((a, b) {
      final order = a.cost.compareTo(b.cost);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    final best = <int, double>{from: 0};
    final previous = <int, int>{};
    queue.add((id: from, cost: 0.0));
    while (queue.isNotEmpty) {
      final step = queue.removeFirst();
      if (step.cost != best[step.id]) continue;
      if (step.id == to) {
        final path = <StarSystem>[systems[to]!];
        while (path.last.id != from) {
          path.add(systems[previous[path.last.id]]!);
        }
        return path.reversed.toList();
      }
      final gates = systems[step.id]!.gates;
      final extra = bridges[step.id];
      for (final id in extra == null ? gates : gates.followedBy(extra.keys)) {
        final next = systems[id];
        if (next == null) continue;
        final cost = step.cost + mode.cost(next.band);
        if (cost >= (best[id] ?? double.infinity)) continue;
        best[id] = cost;
        previous[id] = step.id;
        queue.add((id: id, cost: cost));
      }
    }
    return null;
  }
}
