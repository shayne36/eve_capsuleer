import 'dart:convert';

part 'colony_data.dart';

class Extractor {
  const Extractor({
    required this.id,
    required this.heads,
    this.product,
    this.start,
    this.end,
    this.cycle,
    this.quantity,
  });
  final int id, heads;
  final int? product, cycle, quantity;
  final DateTime? start, end;

  factory Extractor.fromPin(Map<String, dynamic> pin) {
    final details = pin['extractor_details'] as Map;
    DateTime? time(String field) => pin[field] == null
        ? null
        : DateTime.parse(pin[field] as String).toUtc();
    return Extractor(
      id: pin['pin_id'] as int,
      heads: (details['heads'] as List).length,
      product: details['product_type_id'] as int?,
      cycle: details['cycle_time'] as int?,
      quantity: details['qty_per_cycle'] as int?,
      start: time('install_time'),
      end: time('expiry_time'),
    );
  }

  bool active(DateTime now) => end?.isAfter(now) == true;

  double? progress(DateTime now) {
    final from = start, until = end;
    if (from == null || until == null || !until.isAfter(from)) return null;
    return (now.difference(from).inMilliseconds /
            until.difference(from).inMilliseconds)
        .clamp(0.0, 1.0);
  }
}

typedef PlanetInfo = ({int index, String? name});

String _roman(int index) {
  final result = StringBuffer();
  for (final entry in const {
    50: 'L',
    40: 'XL',
    10: 'X',
    9: 'IX',
    5: 'V',
    4: 'IV',
    1: 'I',
  }.entries) {
    while (index >= entry.key) {
      result.write(entry.value);
      index -= entry.key;
    }
  }
  return result.toString();
}

class Colony {
  const Colony({
    required this.id,
    required this.info,
    required this.system,
    required this.type,
    required this.level,
    required this.pins,
    required this.updated,
    required this.layout,
  });
  final int id, system, level, pins;
  final PlanetInfo? info;
  final String type;
  final DateTime updated;
  // Null means the layout failed. An empty list is a confirmed absence.
  final ColonyLayout? layout;
  List<Extractor>? get extractors => layout?.extractors;
}

class PlanetaryReport {
  const PlanetaryReport(this.colonies, this.names);
  final List<Colony> colonies;
  final Map<int, String> names;

  String system(Colony colony) =>
      names[colony.system] ?? 'System #${colony.system}';
  String planet(Colony colony) {
    final info = colony.info;
    if (info == null) return 'Planet #${colony.id}';
    return info.name ?? '${system(colony)} ${_roman(info.index)}';
  }

  String resource(Extractor extractor) => extractor.product == null
      ? 'Extractor'
      : names[extractor.product] ?? 'Resource #${extractor.product}';

  // A failed layout preserves just that planet's previous Android alarms.
  String get schedule => jsonEncode({
    for (final colony in colonies)
      colony.id.toString(): colony.extractors == null
          ? null
          : [
              for (final pin in colony.extractors!)
                if (pin.end != null)
                  {
                    'pin': pin.id.toString(),
                    'label': '${planet(colony)} · ${resource(pin)}',
                    'end': pin.end!.millisecondsSinceEpoch,
                  },
            ],
  });
}
