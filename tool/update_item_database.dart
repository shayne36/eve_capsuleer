import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:eve_capsuleer/isk.dart';

typedef Row = Map<String, dynamic>;

String number(num value) {
  if (value.abs() >= 1e18) return value.toStringAsPrecision(5);
  if ((value - value.round()).abs() < 1e-9) {
    return formatQuantity(value.round());
  }
  final parts = value.toStringAsFixed(6).split('.');
  final decimal = parts[1].replaceFirst(RegExp(r'0+$'), '');
  return decimal.isEmpty
      ? value.toStringAsPrecision(4)
      : '${value < 0 ? "-" : ""}${formatQuantity(value.abs().truncate())}.$decimal';
}

// Convert the units used in CCP's typeDogma export to player-facing values.
String? attribute(num value, int? unit, Map<int, String> units) {
  switch (unit) {
    case 101:
      return '${number(value / 1000)} s';
    case 104:
      return '${number(value)}×';
    case 108:
    case 111:
      return '${number((1 - value) * 100)}%';
    case 109:
      return '${number((value - 1) * 100)}%';
    case 127:
      return '${number(value * 100)}%';
    case 117:
      return const {1: 'Small', 2: 'Medium', 3: 'Large', 4: 'Capital'}[value];
    case 137:
      return value == 1 ? 'Yes' : 'No';
    case 115:
    case 116:
    case 119:
    case 142:
    case 143:
      return null;
    case 122:
    case 141:
    case 140:
      return number(value);
    case 9:
      return '${number(value)} m³';
    case 10:
    case 11:
      return '${number(value)} m/s';
  }
  final suffix = units[unit] ?? '';
  return '${number(value)}${suffix == '%' ? '' : ' '}$suffix'.trim();
}

Future<void> main(List<String> args) async {
  final folder = args.isEmpty ? 'build' : args.single;
  Stream<Row> rows(String table) =>
      File('$folder/$table.jsonl')
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map((s) => jsonDecode(s) as Row);
  final build = (await rows('_sde').first)['buildNumber'];
  Future<Map<int, String>> names(String table, {String field = 'name'}) async =>
      {
        await for (final r in rows(table))
          if (r[field]?['en'] case final String name) r['_key'] as int: name,
      };
  final categories = await names('categories');
  final races = await names('races');
  final meta = await names('metaGroups');
  final units = await names('dogmaUnits', field: 'displayName');
  final groups = <int, List<String>>{};
  await for (final r in rows('groups')) {
    if (r['published'] != true) continue;
    groups[r['_key']] = [categories[r['categoryID']]!, r['name']['en']];
  }
  final index = <int, List<dynamic>>{};
  final details = <int, Row>{};
  await for (final r in rows('types')) {
    if (r['published'] != true || !groups.containsKey(r['groupID'])) continue;
    final id = r['_key'] as int;
    final name = r['name']['en'] as String;
    index[id] = [id, name, r['groupID']];
    final general = <String, String>{
      if (races[r['raceID']] case final String race) 'Race': race,
      if (meta[r['metaGroupID']] case final String tier) 'Technology': tier,
      if (r['volume'] case final num v when v > 0) 'Volume': '${number(v)} m³',
      if (r['packagedVolume'] case final num v when v > 0 && v != r['volume'])
        'Packaged volume': '${number(v)} m³',
      if (r['capacity'] case final num v when v > 0)
        'Capacity': '${number(v)} m³',
      if (r['mass'] case final num v when v > 0) 'Mass': '${number(v)} kg',
    };
    details[id] = {
      'General': general,
      if (r['description']?['en'] case final String s) 'description': s.trim(),
    };
  }
  final sections = <int, String>{
    await for (final r in rows('dogmaAttributeCategories'))
      r['_key'] as int: r['name'] as String,
  };
  final attributes = <int, Row>{};
  final ids = <String, int>{};
  await for (final r in rows('dogmaAttributes')) {
    ids[r['name']] = r['_key'];
    if (r['published'] == true && r['displayName']?['en'] != null) {
      attributes[r['_key']] = r;
    }
  }
  await for (final r in rows('typeDogma')) {
    final info = details[r['_key']];
    if (info == null) continue;
    final values = <int, num>{
      for (final a in r['dogmaAttributes'] ?? [])
        a['attributeID'] as int: a['value'] as num,
    };
    final required = <String, int>{};
    for (int i = 1; i <= 6; i++) {
      final skill = values[ids['requiredSkill$i']]?.toInt();
      final level = values[ids['requiredSkill${i}Level']]?.toInt();
      if (skill != null && skill > 0 && level != null && level > 0) {
        required['$skill'] = level;
      }
    }
    if (required.isNotEmpty) info['skills'] = required;
    for (final pair in values.entries) {
      final a = attributes[pair.key];
      if (a == null || a['attributeCategoryID'] == 8) continue;
      final unit = a['unitID'] as int?;
      if (pair.value == 0 && a['displayWhenZero'] != true && unit != 108) {
        continue;
      }
      final section = switch (sections[a['attributeCategoryID']]) {
        null || 'NULL' => 'Miscellaneous',
        final name => name,
      };
      final label = a['displayName']['en'] as String;
      if (const {
        'warpSpeedMultiplier',
        'metaLevelOld',
        'damage',
        'powerLoad',
        'cpuLoad',
        'maxDirectionalScanRange',
      }.contains(a['name'])) {
        continue;
      }
      final group = groups[pair.value];
      if (unit == 115 && group != null) {
        final fields =
            (info[section] ??= <String, String>{}) as Map<String, String>;
        fields.update(
          label,
          (previous) => '$previous, ${group.last}',
          ifAbsent: () => group.last,
        );
        continue;
      }
      final shown = a['name'] == 'baseWarpSpeed'
          ? '${number(pair.value * (values[ids["warpSpeedMultiplier"]] ?? 1))} AU/s'
          : attribute(pair.value, unit, units);
      if (shown == null) continue;
      // Hulls also carry neutral modifier attributes with the same display
      // names as the intrinsic structure resistances. Keep the base values.
      (info[section] ??= <String, String>{})[label] ??= shown;
    }
  }
  await for (final r in rows('typeBonus')) {
    final info = details[r['_key']];
    if (info == null) continue;
    final traits = <String, List<String>>{};
    void add(String label, List? bonuses) {
      for (final b in bonuses ?? []) {
        final text = b['bonusText']?['en'] as String?;
        if (text == null) continue;
        final value = b['bonus'] as num?;
        final prefix = value == null
            ? ''
            : '${attribute(value, b["unitID"], units) ?? number(value)} ';
        (traits[label] ??= []).add('$prefix$text');
      }
    }

    for (final bonus in r['types'] ?? []) {
      final skill = index[bonus['_key']]?[1] ?? 'Skill';
      add('$skill per level', bonus['_value']);
    }
    add('Role bonuses', r['roleBonuses']);
    add('Miscellaneous bonuses', r['miscBonuses']);
    if (traits.isNotEmpty) info['traits'] = traits;
  }
  if (index[587]?[1] != 'Rifter' ||
      index[34]?[1] != 'Tritanium' ||
      details[587]?['skills'] == null ||
      details[587]?['traits'] == null) {
    throw StateError('Incomplete static data export');
  }

  // Each block is independently compressed so the app decodes one page at a time.
  final items = index.values.toList()
    ..sort(
      (a, b) => (a[1] as String).toLowerCase().compareTo(
        (b[1] as String).toLowerCase(),
      ),
    );
  const pageSize = 64;
  final data = BytesBuilder(copy: false);
  final offsets = [0];
  for (int start = 0; start < items.length; start += pageSize) {
    final page = [
      for (final row in items.skip(start).take(pageSize)) details[row.first],
    ];
    data.add(zlib.encode(utf8.encode(jsonEncode(page))));
    offsets.add(data.length);
  }
  final header = zlib.encode(
    utf8.encode(
      jsonEncode({
        'build': build,
        'groups': {for (final e in groups.entries) e.key.toString(): e.value},
        'items': items,
        'pageSize': pageSize,
        'offsets': offsets,
      }),
    ),
  );
  final out = File('assets/item_database.bin').openWrite();
  out.add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List());
  out.add(header);
  out.add(data.takeBytes());
  await out.close();
  stdout.writeln(
    '${items.length} types, SDE $build, ${header.length} index bytes.',
  );
}
