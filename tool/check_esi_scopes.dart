import 'dart:convert';
import 'dart:io';

import 'package:eve_capsuleer/esi_permissions.dart';
import 'package:http/http.dart' as http;

// Inventory of authenticated method/path pairs in Esi. Public name resolution,
// portraits, the status display and offline route planning need no grants.
final characterReads = <String, String>{
  'skills': skillsScope,
  'attributes': skillsScope,
  'skillqueue': queueScope,
  'wallet': walletScope,
  'wallet/journal': walletScope,
  'wallet/transactions': walletScope,
  'location': locationScope,
  'ship': shipScope,
  'assets': assetsScope,
  'fatigue': PilotAccess.fatigue.scope,
  'clones': PilotAccess.clones.scope,
  'implants': PilotAccess.implants.scope,
  'orders': PilotAccess.orders.scope,
  'contracts': PilotAccess.contracts.scope,
  'contracts/{contract_id}/items': PilotAccess.contracts.scope,
  'industry/jobs': PilotAccess.jobs.scope,
  'mining': PilotAccess.mining.scope,
  'planets': PilotAccess.planets.scope,
  'planets/{planet_id}': PilotAccess.planets.scope,
  'mail': PilotAccess.mail.scope,
  'mail/labels': PilotAccess.mail.scope,
  'mail/lists': PilotAccess.mail.scope,
  'mail/{mail_id}': PilotAccess.mail.scope,
  'calendar': PilotAccess.calendar.scope,
  'calendar/{event_id}': PilotAccess.calendar.scope,
  'fittings': PilotAccess.fittings.scope,
  'contacts': PilotAccess.contacts.scope,
  'contacts/labels': PilotAccess.contacts.scope,
  'standings': PilotAccess.standings.scope,
};

final requiredGrants = <(String, String), String>{
  for (final entry in characterReads.entries)
    ('get', '/characters/{character_id}/${entry.key}'): entry.value,
  for (final report in CorpReport.values)
    ('get', '/corporations/{corporation_id}/${report.path}'): report.scope,
  ('get', '/universe/structures/{structure_id}'): structuresScope,
  ('post', '/ui/autopilot/waypoint'): PilotAccess.waypoint.scope,
};

List<String> compareSpec(Map<String, dynamic> paths, Set<String> published) {
  final errors = <String>[];
  for (final scope in requiredGrants.values.toSet().difference(published)) {
    errors.add('Missing from the OAuth2 authorization code flow: $scope');
  }
  for (final entry in requiredGrants.entries) {
    final (method, path) = entry.key;
    final security = paths[path]?[method]?['security'];
    if (security case [{'OAuth2': [final scope]}]
        when security.single.length == 1 && scope == entry.value) {
      continue;
    }
    errors.add(
      '${method.toUpperCase()} $path expected ${entry.value}, got $security',
    );
  }
  return errors;
}

Future<void> main(List<String> args) async {
  final scopes = loginScopes(
    homeDetails: true,
    wallet: false,
    assets: true,
    structures: true,
    pilotAccess: PilotAccess.values.toSet(),
    reports: CorpReport.values.toSet(),
  );
  final required = requiredGrants.values.toSet();
  final requested = scopes.toSet();
  if (scopes.length != requested.length ||
      requested.difference(required).isNotEmpty ||
      required.difference(requested).isNotEmpty) {
    throw StateError(
      'Sign-in scopes and the endpoint inventory differ. Run the SSO tests.',
    );
  }

  final response = await http
      .get(
        Uri.https('esi.evetech.net', '/meta/openapi.json'),
        headers: {
          'User-Agent': 'EVE Capsuleer/1.0 (Android release check)',
          'X-Compatibility-Date': esiCompatibilityDate,
        },
      )
      .timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw HttpException(
      'Cannot verify ESI scopes (HTTP ${response.statusCode}).',
    );
  }
  final spec = jsonDecode(utf8.decode(response.bodyBytes));
  final available =
      spec['components']['securitySchemes']['OAuth2']['flows']['authorizationCode']['scopes']
          as Map;
  final published = available.keys.cast<String>().toSet();
  final errors = compareSpec(spec['paths'], published);
  if (errors.isNotEmpty) {
    stderr.writeln(errors.join('\n'));
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'Verified ${scopes.length} scopes for ${requiredGrants.length} authenticated routes at $esiCompatibilityDate.',
  );
  if (args.contains('--list')) {
    final unused = published.difference(requested);
    stdout.writeln('\nKeep enabled for Capsuleer (${requested.length})');
    stdout.writeln((requested.toList()..sort()).join('\n'));
    stdout.writeln(
      '\nOther scopes in the ESI specification (${unused.length})',
    );
    stdout.writeln((unused.toList()..sort()).join('\n'));
    stdout.writeln(
      '\nThis checks public API requirements only. It cannot read or change CCP My Applications.',
    );
  }
}
