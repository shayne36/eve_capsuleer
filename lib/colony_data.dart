part of 'planetary_data.dart';

typedef PlanetItem = ({int type, int quantity});
typedef PlanetType = ({String name, num? capacity, num? volume});
typedef Schematic = ({
  String name,
  int seconds,
  List<PlanetItem> inputs,
  List<PlanetItem> outputs,
});
typedef PlanetRoute = ({int from, int to, ({int type, num quantity}) item});

class PlanetPin {
  PlanetPin.fromJson(Map<String, dynamic> pin)
    : id = pin['pin_id'] as int,
      type = pin['type_id'] as int,
      schematic =
          (pin['factory_details']?['schematic_id'] ?? pin['schematic_id'])
              as int?,
      extractor = pin['extractor_details'] == null
          ? null
          : Extractor.fromPin(pin),
      contents = pin['contents'] == null
          ? null
          : [
              for (final row in pin['contents'] as List)
                (type: row['type_id'] as int, quantity: row['amount'] as int),
            ];

  final int id, type;
  final int? schematic;
  final Extractor? extractor;
  // ESI may omit contents. Only an explicit empty list confirms zero usage.
  final List<PlanetItem>? contents;
}

class ColonyLayout {
  ColonyLayout.fromJson(Map<String, dynamic> data)
    : pins = [for (final pin in data['pins'] as List) PlanetPin.fromJson(pin)],
      links = (data['links'] as List?)?.length,
      routes = [
        for (final route in data['routes'] as List? ?? const [])
          (
            from: route['source_pin_id'] as int,
            to: route['destination_pin_id'] as int,
            item: (
              type: route['content_type_id'] as int,
              quantity: route['quantity'] as num,
            ),
          ),
      ];

  final List<PlanetPin> pins;
  final int? links;
  final List<PlanetRoute> routes;
  late final List<Extractor> extractors = [
    for (final pin in pins) ?pin.extractor,
  ];

  Set<int> get types => {
    for (final pin in pins) ...[
      pin.type,
      ?pin.extractor?.product,
      for (final item in pin.contents ?? const <PlanetItem>[]) item.type,
    ],
    for (final route in routes) route.item.type,
  };
}

class ColonyCatalog {
  const ColonyCatalog(this.types, this.schematics, {this.incomplete = false});
  final Map<int, PlanetType> types;
  final Map<int, Schematic> schematics;
  final bool incomplete;

  String name(int type) => types[type]?.name ?? 'Type #$type';

  String pinName(ColonyLayout layout, PlanetPin pin) {
    final same = layout.pins.where((row) => row.type == pin.type).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final label = name(pin.type);
    return same.length == 1 ? label : '$label ${same.indexOf(pin) + 1}';
  }

  num? volume(PlanetItem item) => types[item.type]?.volume == null
      ? null
      : types[item.type]!.volume! * item.quantity;

  num? used(PlanetPin pin) {
    final contents = pin.contents;
    if (contents == null) return null;
    num total = 0;
    for (final item in contents) {
      final size = volume(item);
      if (size == null) return null;
      total += size;
    }
    return total;
  }

  List<PlanetPin> storage(ColonyLayout layout) =>
      layout.pins.where((pin) => (types[pin.type]?.capacity ?? 0) > 0).toList()
        ..sort((a, b) {
          final size = types[b.type]!.capacity!.compareTo(
            types[a.type]!.capacity!,
          );
          return size != 0 ? size : a.id.compareTo(b.id);
        });

  ({num? used, num capacity})? totalStorage(ColonyLayout layout) {
    if (layout.pins.any((pin) => !types.containsKey(pin.type))) return null;
    num capacity = 0;
    num? occupied = 0;
    for (final pin in storage(layout)) {
      capacity += types[pin.type]!.capacity!;
      final size = used(pin);
      occupied = occupied == null || size == null ? null : occupied + size;
    }
    return (used: occupied, capacity: capacity);
  }
}
