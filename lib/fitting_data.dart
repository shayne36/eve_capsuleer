import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// The order is also the EVE Fitting Tool clipboard order.
enum FitGroup {
  low('Low slots', 'LoSlot'),
  medium('Medium slots', 'MedSlot'),
  high('High slots', 'HiSlot'),
  rig('Rigs', 'RigSlot'),
  subsystem('Subsystems', 'SubSystemSlot'),
  service('Service slots', 'ServiceSlot'),
  drone('Drone bay', 'DroneBay'),
  fighter('Fighter bay', 'FighterBay'),
  cargo('Cargo', 'Cargo'),
  other('Other items', '');

  const FitGroup(this.label, this.flag);
  final String label, flag;
  bool get stacked => this == drone || this == fighter || this == cargo;

  static FitGroup forFlag(String value) {
    for (final group in values) {
      if (group == other) break;
      if (group.stacked) {
        if (value == group.flag) return group;
      } else if (value.startsWith(group.flag) &&
          int.tryParse(value.substring(group.flag.length)) != null) {
        return group;
      }
    }
    return other;
  }
}

typedef FitItem = ({int type, int quantity, String flag});

class ShipFit {
  ShipFit.fromJson(Map<String, dynamic> row)
    : id = row['fitting_id'] as int,
      hull = row['ship_type_id'] as int,
      name = (row['name'] as String).trim(),
      description = (row['description'] as String? ?? '').trim() {
    for (final item in row['items'] as List) {
      final flag = item['flag'] as String;
      final group = FitGroup.forFlag(flag);
      groups.putIfAbsent(group, () => []).add((
        type: item['type_id'] as int,
        quantity: item['quantity'] as int,
        flag: flag,
      ));
    }
    for (final items in groups.values) {
      items.sort((a, b) => a.flag.compareTo(b.flag));
    }
  }

  final int id, hull;
  final String name, description;
  final groups = <FitGroup, List<FitItem>>{};
  String get title => name.isEmpty ? 'Unnamed fitting' : name;
  Iterable<int> get types sync* {
    yield hull;
    for (final group in groups.values) {
      for (final item in group) {
        yield item.type;
      }
    }
  }

  // Never put numeric placeholders or a partial loadout on the clipboard.
  String? eft(Map<int, String> names) {
    if (groups.containsKey(FitGroup.other) ||
        types.any((id) => names[id]?.trim().isNotEmpty != true)) {
      return null;
    }
    final safeName = title.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final out = StringBuffer('[${names[hull]}, $safeName]');
    var first = true;
    for (final group in FitGroup.values) {
      final items = groups[group];
      if (items == null) continue;
      out.write(
        group.stacked
            ? '\n\n\n'
            : first
            ? '\n'
            : '\n\n',
      );
      first = false;
      final lines = <String>[];
      for (final item in items) {
        if (item.quantity <= 0) return null;
        final name = names[item.type]!;
        if (group.stacked) {
          lines.add('$name x${item.quantity}');
        } else {
          if (item.quantity > 8) return null;
          lines.addAll(List.filled(item.quantity, name));
        }
      }
      out.write(lines.join('\n'));
    }
    return out.toString();
  }
}

// Preserve the user's lines, section breaks, charges and offline flags. EFT
// doesn't identify slot groups when some sections are omitted.
class ImportedFit {
  const ImportedFit._(this.hull, this.name, this.text);
  final String hull, name, text;

  factory ImportedFit.parse(String input) {
    if (input.length > 65536 ||
        input.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
      throw const FormatException('Choose one plain-text fitting up to 64 KB.');
    }
    final text = input.trim().replaceAll(RegExp(r'\r\n?'), '\n');
    final lines = text.split('\n');
    final header = RegExp(r'^\[([^,\]]+),(.+)\]$')
        .firstMatch(lines.first.trim());
    final hull = header?.group(1)?.trim() ?? '';
    final name = header?.group(2)?.trim() ?? '';
    if (hull.isEmpty || name.isEmpty) {
      throw const FormatException('Start with [Ship type, Fitting name].');
    }
    if (lines
        .skip(1)
        .any(
          (line) =>
              line.trim().startsWith('[') &&
              !RegExp(
                r'^\[Empty (low|med|high|rig|service) slot\]$',
                caseSensitive: false,
              ).hasMatch(line.trim()),
        )) {
      throw const FormatException('Paste one EFT fitting at a time.');
    }
    return ImportedFit._(hull, name, text);
  }
}

class FitStore {
  const FitStore(this.pilot);
  final int pilot;
  static const _vault = FlutterSecureStorage();
  String get _key => 'eve.fittings.v1.$pilot';

  Future<List<ImportedFit>> load() async {
    final data = await _vault.read(key: _key);
    if (data == null) return [];
    return [
      for (final text in jsonDecode(data) as List)
        ImportedFit.parse(text as String),
    ];
  }

  Future<void> save(List<ImportedFit> fits) => fits.isEmpty
      ? _vault.delete(key: _key)
      : _vault.write(
          key: _key,
          value: jsonEncode([for (final fit in fits) fit.text]),
        );
}
