import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final folder = args.isEmpty ? 'build' : args.single;
  Stream<Map<String, dynamic>> rows(String name) =>
      File('$folder/$name.jsonl')
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map((line) => jsonDecode(line) as Map<String, dynamic>);
  final build = (await rows('_sde').first)['buildNumber'];
  final regions = <String, String>{
    await for (final r in rows('mapRegions'))
      r['_key'].toString(): r['name']['en'] as String,
  };
  final gates = <int, Set<int>>{};
  await for (final r in rows('mapStargates')) {
    (gates[r['solarSystemID']] ??= <int>{}).add(
      r['destination']['solarSystemID'] as int,
    );
  }
  final systems = <String, List<Object>>{};
  await for (final r in rows('mapSolarSystems')) {
    final id = r['_key'] as int;
    systems['$id'] = [
      r['name']['en'] as String,
      r['regionID'] as int,
      r['securityStatus'] as num,
      gates[id]?.toList() ?? <int>[],
    ];
  }
  if (systems['30000142']?.first != 'Jita' ||
      gates[30000142]?.contains(30000144) != true ||
      systems.values.any((r) => !regions.containsKey(r[1].toString())) ||
      gates.entries.any(
        (e) =>
            !systems.containsKey(e.key.toString()) ||
            e.value.any((id) => !systems.containsKey('$id')),
      )) {
    throw StateError('Incomplete map export');
  }
  final data = jsonEncode({
    'build': build,
    'regions': regions,
    'systems': systems,
  });
  await File('assets/route_map.bin')
      .writeAsBytes(zlib.encode(utf8.encode(data)));
  stdout.writeln(
    '${systems.length} systems, ${gates.length} with stargates, SDE $build.',
  );
}
