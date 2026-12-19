import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:jose/jose.dart';

import 'calendar_data.dart';
import 'contract.dart';
import 'eve_cache.dart';
import 'fitting_data.dart';
import 'industry_data.dart';
import 'mail_data.dart';
import 'planetary_data.dart';
import 'server_status.dart';
import 'social_data.dart';
import 'isk.dart';

const callback = 'eveauth-capsuleer://sso/callback';
const newPilotNotice =
    'Sign in once per character. EVE Capsuleer reads skills, training, pilot details, location, ship, wallet, assets, structures, market orders, contracts, industry jobs, mining, planetary colonies, EVE Mail, calendar events, fittings, contacts, standings and corporation reports. Your corporation roles determine which reports you can view. Routes can set a destination or add a waypoint in EVE only after you confirm.';
const skillsScope = 'esi-skills.read_skills.v1';
const queueScope = 'esi-skills.read_skillqueue.v1';

enum PilotAccess {
  fatigue('Jump fatigue', 'esi-characters.read_fatigue.v1'),
  clones('Home and jump clones', 'esi-clones.read_clones.v1'),
  implants('Active implants', 'esi-clones.read_implants.v1'),
  orders('Market orders', 'esi-markets.read_character_orders.v1'),
  contracts('Contracts', 'esi-contracts.read_character_contracts.v1'),
  jobs('Industry jobs', 'esi-industry.read_character_jobs.v1'),
  mining('Mining ledger', 'esi-industry.read_character_mining.v1'),
  planets('Planetary Industry', 'esi-planets.manage_planets.v1'),
  mail('EVE Mail', 'esi-mail.read_mail.v1'),
  calendar('Calendar', 'esi-calendar.read_calendar_events.v1'),
  waypoint('Set EVE waypoints', 'esi-ui.write_waypoint.v1'),
  fittings('Fittings', 'esi-fittings.read_fittings.v1'),
  contacts('Contacts and labels', 'esi-characters.read_contacts.v1'),
  standings('NPC standings', 'esi-characters.read_standings.v1');

  static const sheet = {fatigue, clones, implants};
  static const industry = {jobs, mining};
  static const social = {contacts, standings};

  const PilotAccess(this.label, this.scope);
  final String label, scope;
}

enum CorpReport {
  members(
    'Members',
    'members',
    'esi-corporations.read_corporation_membership.v1',
    'Corporation member',
  ),
  wallets(
    'Wallet balances',
    'wallets',
    'esi-wallet.read_corporation_wallets.v1',
    'Accountant or Junior Accountant',
  ),
  divisions(
    'Division names',
    'divisions',
    'esi-corporations.read_divisions.v1',
    'Director',
  );

  const CorpReport(this.title, this.path, this.scope, this.role);
  final String title, path, scope, role;
}

const walletScope = 'esi-wallet.read_character_wallet.v1';
const assetsScope = 'esi-assets.read_assets.v1';
const structuresScope = 'esi-universe.read_structures.v1';
const homeScopes = [
  walletScope,
  'esi-location.read_location.v1',
  'esi-location.read_ship_type.v1',
];
const _login = 'https://login.eveonline.com';
const _headers = {'User-Agent': 'EVE Capsuleer/1.0 (Android)'};

// Only these locally written messages can be shown to the player.
class SignInFailure extends FormatException {
  const SignInFailure(super.message);
}

class EveUnavailable extends SignInFailure {
  const EveUnavailable(super.message);
}

typedef Session = ({
  int id,
  String name,
  String access,
  String refresh,
  DateTime expiry,
  bool queueAccess,
  bool homeAccess,
  bool walletAccess,
  bool assetsAccess,
  bool structuresAccess,
  Set<PilotAccess> pilotAccess,
  Set<CorpReport> reports,
});

String _encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

String _randomValue() {
  final random = Random.secure();
  return _encode(List.generate(32, (_) => random.nextInt(256)));
}

Future<String> _openBrowser(Uri url) => FlutterWebAuth2.authenticate(
  url: url.toString(),
  callbackUrlScheme: Uri.parse(callback).scheme,
);

class EveSso {
  EveSso(
    this.httpClient, {
    // Public CCP application identifier. PKCE needs no client secret.
    this.clientId = const String.fromEnvironment(
      'EVE_CLIENT_ID',
      defaultValue: 'cde2b919a44941259bb097459c7208f6',
    ),
    this.openBrowser = _openBrowser,
  });

  final http.Client httpClient;
  final String clientId;
  final Future<String> Function(Uri) openBrowser;

  Future<Session> login({
    bool homeDetails = false,
    bool wallet = false,
    bool assets = false,
    bool structures = false,
    Set<PilotAccess> pilotAccess = const {},
    Set<CorpReport> reports = const {},
  }) async {
    if (clientId.isEmpty) throw StateError('Missing client ID');
    final verifier = _randomValue();
    final state = _randomValue();
    final url = Uri.parse('$_login/v2/oauth/authorize').replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': callback,
        'scope': [
          skillsScope,
          queueScope,
          if (homeDetails) ...homeScopes,
          if (wallet && !homeDetails) walletScope,
          if (assets) assetsScope,
          if (structures) structuresScope,
          for (final access in PilotAccess.values)
            if (pilotAccess.contains(access)) access.scope,
          for (final report in reports) report.scope,
        ].join(' '),
        'state': state,
        'code_challenge_method': 'S256',
        'code_challenge': _encode(sha256.convert(ascii.encode(verifier)).bytes),
      },
    );
    final Uri result;
    try {
      result = Uri.parse(await openBrowser(url));
    } on PlatformException catch (e) {
      throw SignInFailure(switch (e.code) {
        'CANCELED' => 'Sign-in cancelled.',
        'NO_BROWSER' => 'No browser available. Enable Chrome and try again.',
        _ => 'Android could not return the browser sign-in. Please retry.',
      });
    } on FormatException {
      throw const SignInFailure('Android returned an unreadable sign-in link.');
    }
    final params = result.queryParametersAll;
    if (result.toString().split('?').first != callback ||
        result.hasFragment ||
        params['state']?.length != 1 ||
        params['state']!.single != state) {
      throw const SignInFailure(
        'The browser reply did not match this sign-in. Please start again.',
      );
    }
    if (params.containsKey('error') ||
        params['code']?.length != 1 ||
        params['code']!.single.isEmpty) {
      if (params['error']?.contains('invalid_scope') == true) {
        throw const SignInFailure(
          'Check that the requested permissions are enabled in CCP My Applications.',
        );
      }
      throw const SignInFailure(
        'EVE did not grant access. Sign in again to approve the requested read-only permissions.',
      );
    }
    final session = await _exchange({
      'grant_type': 'authorization_code',
      'code': params['code']!.single,
      'code_verifier': verifier,
      'redirect_uri': callback,
    });
    // Older refresh tokens can still restore a pilot while awaiting consent.
    if (!session.queueAccess) {
      throw const SignInFailure(
        'Training queue access was not granted. Check esi-skills.read_skillqueue.v1 in CCP and sign in again.',
      );
    }
    if (homeDetails && !session.homeAccess) {
      throw const SignInFailure(
        'EVE did not grant wallet, location and ship access. Check the CCP application permissions.',
      );
    }
    if (wallet && !session.walletAccess) {
      throw const SignInFailure(
        'EVE did not grant wallet access. Check the CCP application permissions.',
      );
    }
    if (assets && !session.assetsAccess) {
      throw const SignInFailure(
        'EVE did not grant inventory access. Check esi-assets.read_assets.v1 in CCP My Applications.',
      );
    }
    if (structures && !session.structuresAccess) {
      throw const SignInFailure(
        'Check esi-universe.read_structures.v1 in CCP My Applications.',
      );
    }
    if (!session.pilotAccess.containsAll(pilotAccess)) {
      throw const SignInFailure(
        'EVE did not grant all selected pilot permissions. Check CCP My Applications.',
      );
    }
    if (!session.reports.containsAll(reports)) {
      throw const SignInFailure(
        'EVE did not grant the requested corporation permissions. Check the CCP registration.',
      );
    }
    return session;
  }

  Future<Session> refresh(int id, String token) async {
    final session = await _exchange({
      'grant_type': 'refresh_token',
      'refresh_token': token,
    });
    if (session.id != id) {
      throw const SignInFailure(
        'EVE returned a different character. Sign in again.',
      );
    }
    return session;
  }

  Future<Session> _exchange(Map<String, String> fields) async {
    final renewing = fields['grant_type'] == 'refresh_token';
    final tokens = await _request(
      renewing ? 'Session renewal' : 'Sign-in exchange',
      () => httpClient.post(
        Uri.parse('$_login/v2/oauth/token'),
        headers: _headers,
        body: {'client_id': clientId, ...fields},
      ),
    );
    final access = tokens['access_token'];
    final refresh = tokens['refresh_token'] ?? fields['refresh_token'];
    if (access is! String ||
        access.isEmpty ||
        refresh is! String ||
        refresh.isEmpty) {
      throw const SignInFailure('EVE returned incomplete sign-in credentials.');
    }
    final metadata = await _request(
      'SSO discovery',
      () => httpClient.get(
        Uri.parse('$_login/.well-known/oauth-authorization-server'),
        headers: _headers,
      ),
    );
    final keysUri = Uri.tryParse(metadata['jwks_uri']?.toString() ?? '');
    if (keysUri == null ||
        keysUri.scheme != 'https' ||
        keysUri.host != 'login.eveonline.com' ||
        keysUri.port != 443 ||
        keysUri.userInfo.isNotEmpty) {
      throw const SignInFailure(
        'EVE returned an unexpected signing-key address.',
      );
    }
    final jwks = await _request(
      'Signing-key download',
      () => httpClient.get(keysUri, headers: _headers),
    );
    try {
      return await _verify(jwks, access, refresh);
    } on SignInFailure {
      rethrow;
    } catch (_) {
      throw const SignInFailure(
        'Could not verify the EVE token signature or format.',
      );
    }
  }

  Future<Session> _verify(
    Map<String, dynamic> jwks,
    String access,
    String refresh,
  ) async {
    final store = JsonWebKeyStore();
    for (final key in jwks['keys'] as List) {
      if (key['kty'] == 'RSA' && key['alg'] == 'RS256') {
        store.addKey(JsonWebKey.fromJson(key));
      }
    }
    final jwt = await JsonWebToken.decodeAndVerify(
      access,
      store,
      allowedArguments: ['RS256'],
    );
    final claims = jwt.claims;
    final subject = RegExp(r'^CHARACTER:EVE:([1-9][0-9]*)$')
        .firstMatch(claims.subject ?? '');
    final scopes = claims['scp'];
    final name = claims['name'];
    if (!const [
      'login.eveonline.com',
      _login,
      '$_login/',
    ].contains(claims['iss'])) {
      throw const SignInFailure('The token issuer does not match EVE SSO.');
    }
    if (claims.audience?.contains(clientId) != true ||
        claims.audience?.contains('EVE Online') != true) {
      throw const SignInFailure(
        'The EVE token does not match this app. Check the CCP Client ID.',
      );
    }
    if (claims.validate(clientId: clientId).isNotEmpty) {
      throw const SignInFailure(
        'The EVE token is expired or not yet valid. Check the device clock and sign in again.',
      );
    }
    final granted = scopes is String ? scopes.split(' ') : scopes;
    if (granted is! List || !granted.contains(skillsScope)) {
      throw const SignInFailure(
        'Skills access is missing. Check esi-skills.read_skills.v1 in CCP and sign in again.',
      );
    }
    if (subject == null || name is! String || name.trim().isEmpty) {
      throw const SignInFailure(
        'EVE did not return a valid character identity.',
      );
    }
    return (
      id: int.parse(subject[1]!),
      name: name,
      access: access,
      refresh: refresh,
      expiry: claims.expiry!,
      queueAccess: granted.contains(queueScope),
      homeAccess: homeScopes.every(granted.contains),
      walletAccess: granted.contains(walletScope),
      assetsAccess: granted.contains(assetsScope),
      structuresAccess: granted.contains(structuresScope),
      pilotAccess: {
        for (final access in PilotAccess.values)
          if (granted.contains(access.scope)) access,
      },
      reports: {
        for (final r in CorpReport.values)
          if (granted.contains(r.scope)) r,
      },
    );
  }

  Future<Map<String, dynamic>> _request(
    String step,
    Future<http.Response> Function() send,
  ) async {
    final http.Response response;
    try {
      response = await send().timeout(const Duration(seconds: 20));
    } on Exception {
      throw EveUnavailable(
        '$step could not reach EVE. Check your connection and retry.',
      );
    }
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw EveUnavailable('$step is temporarily unavailable. Please retry.');
    }
    if (response.statusCode != 200) {
      throw SignInFailure(
        '$step failed (HTTP ${response.statusCode}). Please sign in again.',
      );
    }
    try {
      return _read(response);
    } catch (_) {
      throw SignInFailure('$step received an unreadable response from EVE.');
    }
  }
}

Map<String, dynamic> _read(http.Response response) {
  if (response.statusCode != 200) {
    throw StateError('Request failed (${response.statusCode})');
  }
  return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
}

typedef Skill = ({int id, int trained, int active, int points});
typedef PilotAttributes = ({
  Map<String, int> values,
  int? bonus,
  DateTime? remap,
  DateTime? cooldown,
});
typedef JumpFatigue = ({
  DateTime? expiry,
  DateTime? lastJump,
  DateTime? updated,
});
typedef EveLocation = ({int id, bool structure});
typedef MarketOrder = ({
  int id,
  int type,
  int location,
  int region,
  bool buy,
  bool corporation,
  num price,
  int total,
  int remaining,
  DateTime issued,
  DateTime expires,
  String range,
  int? minimum,
  num? escrow,
});
typedef JumpClone = ({
  int id,
  String? name,
  EveLocation location,
  List<int> implants,
});
typedef CloneSheet = ({
  EveLocation? home,
  DateTime? lastJump,
  DateTime? lastMove,
  List<JumpClone> clones,
});
typedef SkillSheet = ({int total, int unallocated, List<Skill> skills});
typedef Training = ({
  int id,
  int level,
  int position,
  DateTime? start,
  DateTime? finish,
});

typedef Corporation = ({
  int id,
  String name,
  String ticker,
  int members,
  String? ceo,
  String? alliance,
  String? founded,
  num? iskTax,
  num? lpTax,
  bool npc,
});
typedef ReportRow = ({String label, String? value, num? balance});
typedef PilotLocation = ({String system, String? dock, bool docked});
typedef PilotShip = ({int type, String? hull, String? name});
typedef HomeDetails = ({
  num? balance,
  PilotLocation? location,
  PilotShip? ship,
});

extension ShipLabel on PilotShip {
  String get label {
    if (name == null) return hull ?? 'Ship #$type';
    if (hull == null || name!.toLowerCase() == hull!.toLowerCase()) {
      return name!;
    }
    return '$name ($hull)';
  }
}

typedef Asset = ({
  int id,
  int type,
  int quantity,
  int location,
  String kind,
  String flag,
  bool copy,
});

enum WalletFeed { journal, transactions }

List<Asset> _parseAssets(List<dynamic> pages) {
  final items = <int, Asset>{};
  for (final page in pages) {
    for (final r in page as List) {
      final id = r['item_id'] as int;
      items[id] = (
        id: id,
        type: r['type_id'] as int,
        quantity: r['quantity'] as int,
        location: r['location_id'] as int,
        kind: r['location_type'] as String,
        flag: r['location_flag'] as String,
        copy: r['is_blueprint_copy'] == true,
      );
    }
  }
  return items.values.toList();
}

List<Asset> _decodeInventory(Uint8List bytes) =>
    _parseAssets(jsonDecode(utf8.decode(bytes)) as List);

class _InventoryCancelled implements Exception {}

typedef WalletEntry = ({
  int id,
  DateTime date,
  String title,
  num? amount,
  num? balance,
  String detail,
});
typedef WalletPage = ({List<WalletEntry> entries, int? next});

class _UnknownName extends StateError {
  _UnknownName() : super('Unknown EVE ID');
}

class Esi {
  Esi(this.client, {this.cache});
  final http.Client client;
  final EveCache? cache;

  Future<http.Response> _cached(
    int pilot,
    String key,
    Future<http.Response> Function() fetch, {
    bool only = false,
  }) {
    if (cache != null) return cache!.request(pilot, key, fetch, only: only);
    if (only || cacheMode == CacheMode.preview) throw const CacheMiss();
    return fetch();
  }

  void clearMemory() {
    _names.clear();
    _missingNames.clear();
    _profiles.clear();
    _divisionNames.clear();
    _planetNames.clear();
    _planetTypes.clear();
    _schematics.clear();
    _publicSystems.clear();
    _directoryExpiry = null;
  }

  static const _esiHeaders = {
    ..._headers,
    'X-Compatibility-Date': '2026-12-17',
  };
  late final server = ServerStatus(
    client,
    userAgent: _esiHeaders['User-Agent']!,
    compatibilityDate: _esiHeaders['X-Compatibility-Date']!,
  );
  final _names = <int, String>{};
  final _profiles = <int, ({String? birthday, num? security})>{};
  ({String? birthday, num? security})? profileFor(int id) => _profiles[id];

  Future<Corporation?> corporation(int pilot) async {
    Future<Map<String, dynamic>> get(String path) async => _read(
      await _cached(
        0,
        'profile$path',
        () => client
            .get(Uri.https('esi.evetech.net', path), headers: _esiHeaders)
            .timeout(const Duration(seconds: 12)),
      ),
    );
    try {
      final character = await get('/characters/$pilot');
      _profiles[pilot] = (
        birthday: (character['birthday'] as String?)?.split('T').first,
        security: character['security_status'] as num?,
      );
      final id = character['corporation_id'] as int;
      final corp = await get('/corporations/$id');
      final ceo = corp['ceo_id'] as int?;
      final alliance = corp['alliance_id'] as int?;
      final rates = corp['tax_rates'] as Map?;
      Map<int, String> names = {};
      if (ceo != null || alliance != null) {
        try {
          names = await skillNames([?ceo, ?alliance]);
        } catch (_) {
          // Preserve the public profile if the names endpoint is offline.
        }
      }
      return (
        id: id,
        name: corp['name'] as String,
        ticker: corp['ticker'] as String,
        members: corp['member_count'] as int,
        ceo: ceo == null ? null : names[ceo] ?? 'Pilot #$ceo',
        alliance: alliance == null
            ? null
            : names[alliance] ?? 'Alliance #$alliance',
        founded: (corp['date_founded'] as String?)?.split('T').first,
        iskTax: rates?['isk'] as num?,
        lpTax: rates?['loyalty_point'] as num?,
        npc: corp['type'] == 'npc_owned',
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<ReportRow>> corporationReport(
    Session session,
    int id,
    CorpReport report,
  ) async {
    if (!session.reports.contains(report)) {
      throw const SignInFailure('Sign in to authorize this report.');
    }
    if (session.access.isEmpty) throw const CacheMiss();
    final response = await client
        .get(
          Uri.https('esi.evetech.net', '/corporations/$id/${report.path}'),
          headers: {
            ..._esiHeaders,
            'Authorization': 'Bearer ${session.access}',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 403) {
      throw SignInFailure(
        'EVE denied access for ${session.name}. Required access is ${report.role}.',
      );
    }
    if (response.statusCode == 401) {
      throw const SignInFailure(
        'Your EVE authorization expired. Sign in again.',
      );
    }
    if (response.statusCode != 200) {
      throw const SignInFailure(
        'Corporation data is unavailable. Please retry.',
      );
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    switch (report) {
      case CorpReport.members:
        final ids = (data as List).cast<int>();
        Map<int, String> names = {};
        try {
          names = await skillNames(ids);
        } catch (_) {
          // The authorized member IDs remain useful without a name lookup.
        }
        return <ReportRow>[
          for (final pilot in ids)
            (
              label: names[pilot] ?? 'Pilot #$pilot',
              value: null,
              balance: null,
            ),
        ]..sort(
          (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        );
      case CorpReport.wallets:
        return <ReportRow>[
          for (final row in data as List)
            (
              label: 'Division ${row['division']}',
              value: null,
              balance: row['balance'] as num,
            ),
        ]..sort((a, b) => a.label.compareTo(b.label));
      case CorpReport.divisions:
        return [
          for (final kind in ['hangar', 'wallet'])
            for (final row in data[kind] as List? ?? [])
              (
                label:
                    '${kind == 'hangar' ? 'Hangar' : 'Wallet'} ${row['division']}',
                value: row['name'] as String?,
                balance: null,
              ),
        ];
    }
  }

  Future<http.Response> _wallet(
    Session session,
    String path, [
    Map<String, String>? query,
  ]) async {
    if (!session.walletAccess) {
      throw const SignInFailure('Sign in to access this wallet.');
    }
    final response = await _character(session, path, query);
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SignInFailure('Wallet access expired. Reconnect this pilot.');
    }
    if (response.statusCode != 200) throw StateError('Wallet unavailable');
    return response;
  }

  Future<num> walletBalance(Session session) async =>
      jsonDecode((await _wallet(session, 'wallet')).body) as num;

  Future<WalletPage> walletPage(
    Session session,
    WalletFeed feed, {
    int? cursor,
  }) async {
    final journal = feed == WalletFeed.journal;
    final response = await _wallet(session, 'wallet/${feed.name}', {
      if (journal)
        'page': '${cursor ?? 1}'
      else if (cursor != null)
        'from_id': '$cursor',
    });
    final rows = (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .cast<Map<String, dynamic>>();
    Map<int, String> names = {};
    if (!journal && rows.isNotEmpty) {
      try {
        names = await skillNames(rows.map((r) => r['type_id'] as int));
      } catch (_) {
        // Keep market history available if public type names are offline.
      }
    }
    final entries = rows.map<WalletEntry>((r) {
      final date = DateTime.parse(r['date']).toUtc();
      if (journal) {
        final type = (r['ref_type'] as String).replaceAll('_', ' ');
        return (
          id: r['id'] as int,
          date: date,
          title: type[0].toUpperCase() + type.substring(1),
          amount: r['amount'] as num?,
          balance: r['balance'] as num?,
          detail: [
            r['description'],
            r['reason'],
            if (r['balance'] != null) 'Balance ${formatIsk(r['balance'])}',
          ].whereType<String>().where((s) => s.isNotEmpty).join('\n'),
        );
      }
      final buy = r['is_buy'] as bool;
      final unit = r['unit_price'] as num;
      final quantity = r['quantity'] as int;
      final item = names[r['type_id']] ?? 'Type #${r['type_id']}';
      return (
        id: r['transaction_id'] as int,
        date: date,
        title: '${buy ? "Bought" : "Sold"} $item',
        amount: (buy ? -unit : unit) * quantity,
        balance: null,
        detail: '$quantity × ${formatIsk(unit)}',
      );
    }).toList()..sort((a, b) => b.date.compareTo(a.date));
    int? next;
    if (journal) {
      final pages = _pages(response);
      if ((cursor ?? 1) < pages) next = (cursor ?? 1) + 1;
    } else if (entries.isNotEmpty) {
      final oldest = entries.map((e) => e.id).reduce(min);
      if (cursor == null || oldest < cursor) next = oldest;
    }
    return (entries: entries, next: next);
  }

  int _pages(http.Response response) {
    final count = response.headers.entries
        .where((h) => h.key.toLowerCase() == 'x-pages')
        .firstOrNull;
    return int.tryParse(count?.value ?? '') ?? 1;
  }

  // Structure names are access-controlled. Keep them out of the public names cache.
  Future<({String name, int? system})?> structureInfo(
    Session session,
    int id,
  ) async {
    if (!session.structuresAccess) {
      throw const SignInFailure('Authorize structure access first.');
    }
    final response = await _cached(
      session.id,
      'structure/$id',
      () => client
          .get(
            Uri.https('esi.evetech.net', '/universe/structures/$id'),
            headers: {
              ..._esiHeaders,
              'Authorization': 'Bearer ${session.access}',
            },
          )
          .timeout(const Duration(seconds: 15)),
      only: session.access.isEmpty,
    );
    final remaining = int.tryParse(
      response.headers['x-esi-error-limit-remain'] ?? '',
    );
    if (remaining != null && remaining < 20) {
      throw StateError('Pause structure lookups');
    }
    if (response.statusCode == 403 || response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw StateError('Structure lookup unavailable');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    return (
      name: data['name'] as String,
      system: data['solar_system_id'] as int?,
    );
  }

  Map<int, int> _publicSystems = {};
  DateTime? _directoryExpiry;

  // Fetch the whole public index. No character token or inventory IDs go to EVE Ref.
  Future<Map<int, int>> publicStructureSystems() async {
    if (_directoryExpiry?.isAfter(DateTime.now()) == true) {
      return _publicSystems;
    }
    final response = await _cached(
      0,
      'directory',
      () => client
          .get(
            Uri.https(
              'data.everef.net',
              '/structures/structures-latest.v2.json',
            ),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 15)),
    );
    if (response.statusCode != 200) {
      throw StateError('Structure directory unavailable');
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final systems = <int, int>{};
    for (final entry in data.entries) {
      final id = int.tryParse(entry.key);
      final row = entry.value;
      if (id == null || row is! Map || row['structure_id'] != id) continue;
      final system = row['solar_system_id'];
      if (system is int && system > 0) systems[id] = system;
    }
    _publicSystems = systems;
    _directoryExpiry = DateTime.now().add(const Duration(hours: 6));
    return systems;
  }

  Future<List<Asset>> assets(
    Session session, {
    bool Function(int page, int pages)? onPage,
  }) async {
    if (!session.assetsAccess) {
      throw const SignInFailure('Authorize this pilot to view assets.');
    }
    // Publish a single validated snapshot, never a mix of old and new pages.
    List<Asset>? downloaded;
    var cancelledHere = false;
    Future<List<Asset>> parse(Uint8List bytes) async => bytes.length > 100000
        ? compute(_decodeInventory, bytes, debugLabel: 'Decode inventory')
        : _decodeInventory(bytes);
    Future<http.Response> download() async {
      final bytes = BytesBuilder(copy: false)..addByte(91);
      var pages = 1;
      Map<String, String> headers = {};
      for (var page = 1; page <= pages; page++) {
        final response = await _character(session, 'assets', {'page': '$page'});
        if (response.statusCode != 200) return response;
        if (page == 1) {
          pages = _pages(response);
          headers = response.headers;
        } else {
          bytes.addByte(44);
        }
        if (onPage?.call(page, pages) == false) {
          cancelledHere = true;
          throw _InventoryCancelled();
        }
        bytes.add(response.bodyBytes);
      }
      bytes.addByte(93);
      final body = bytes.takeBytes();
      downloaded = await parse(body);
      return http.Response.bytes(body, 200, headers: headers);
    }

    try {
      final response =
          await (cache?.request(
                session.id,
                'assets',
                download,
                only: session.access.isEmpty,
                binary: true,
              ) ??
              download());
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const SignInFailure('Reconnect this pilot to view assets.');
      }
      if (response.statusCode != 200) throw StateError('Inventory unavailable');
      return downloaded ?? await parse(response.bodyBytes);
    } on _InventoryCancelled {
      // A new view may have joined the cache request just as the previous
      // view closed. Only the owner of that cancellation should stop.
      if (cancelledHere) return const [];
      return assets(session, onPage: onPage);
    }
  }

  Future<int> currentSystem(Session session) async {
    if (!session.homeAccess) {
      throw const SignInFailure('Sign in to read your location.');
    }
    final data = await _pilotData(session, 'location');
    return data['solar_system_id'] as int;
  }

  // This changes the in-game route. Never cache, replay or retry this request.
  Future<void> setWaypoint(
    Session session,
    int system, {
    required bool replace,
  }) async {
    if (session.access.isEmpty ||
        !session.pilotAccess.contains(PilotAccess.waypoint)) {
      throw const SignInFailure('Authorize waypoints for this pilot.');
    }
    final response = await client
        .post(
          Uri.https('esi.evetech.net', '/ui/autopilot/waypoint', {
            'destination_id': '$system',
            'add_to_beginning': 'false',
            'clear_other_waypoints': '$replace',
          }),
          headers: {
            ..._esiHeaders,
            'Authorization': 'Bearer ${session.access}',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SignInFailure('Reconnect this pilot to set waypoints.');
    }
    if (response.statusCode != 204) throw StateError('Waypoint not confirmed');
  }

  Future<HomeDetails> homeDetails(Session session) async {
    if (!session.walletAccess) throw StateError('Missing Home access');
    Future<T?> safely<T>(Future<T> Function() action) async {
      try {
        return await action();
      } catch (_) {
        return null;
      }
    }

    final wallet = safely(() => walletBalance(session));
    if (!session.homeAccess) {
      return (balance: await wallet, location: null, ship: null);
    }
    final location = safely(() async {
      final data = _read(await _character(session, 'location'));
      final system = data['solar_system_id'] as int;
      final station = data['station_id'] as int?;
      final structure = data['structure_id'] as int?;
      // Never send private structure IDs to the public names endpoint.
      final privateDock = structure != null && session.structuresAccess
          ? safely(() => structureInfo(session, structure))
          : null;
      final names = await safely(() => skillNames([system, ?station]));
      final systemName =
          names?[system] ??
          (station == null
              ? null
              : (await safely(() => skillNames([system])))?[system]);
      return (
        system: systemName ?? 'System #$system',
        dock: names?[station] ?? (await privateDock)?.name,
        docked: station != null || structure != null,
      );
    });
    final ship = safely(() async {
      final data = _read(await _character(session, 'ship'));
      final type = data['ship_type_id'] as int;
      final name = (data['ship_name'] as String?)?.trim();
      final names = await safely(() => skillNames([type]));
      return (type: type, hull: names?[type], name: name == '' ? null : name);
    });
    return (balance: await wallet, location: await location, ship: await ship);
  }

  Future<Map<int, String>> skillNames(Iterable<int> skillIds) async {
    final missing = skillIds.toSet().toList();
    if (cache != null) {
      missing.sort();
    } else {
      missing.removeWhere(_names.containsKey);
    }
    for (var start = 0; start < missing.length; start += 1000) {
      final ids = missing.skip(start).take(1000).toList();
      if (ids.every(_names.containsKey)) continue;
      final response = await _cached(
        0,
        'names/${EveCache.hash(ids.join(","))}',
        () => client
            .post(
              Uri.https('esi.evetech.net', '/universe/names'),
              headers: {..._esiHeaders, 'Content-Type': 'application/json'},
              body: jsonEncode(ids),
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode == 404) throw _UnknownName();
      if (response.statusCode != 200) throw StateError('Name lookup failed');
      for (final row in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
        _names[row['id'] as int] = row['name'] as String;
      }
    }
    return _names;
  }

  Future<http.Response> _character(
    Session session,
    String resource, [
    Map<String, String>? query,
  ]) {
    final url = Uri.https(
      'esi.evetech.net',
      '/characters/${session.id}/$resource',
      query,
    );
    Future<http.Response> send() => client
        .get(
          url,
          headers: {
            ..._esiHeaders,
            'Authorization': 'Bearer ${session.access}',
          },
        )
        .timeout(const Duration(seconds: 15));
    // Bodies are only fetched on explicit open. Save paged calendars and assets as units.
    if (resource == 'assets' ||
        resource == 'calendar' ||
        RegExp(r'^(mail|calendar)/\d+$').hasMatch(resource)) {
      if (session.access.isEmpty || cacheMode == CacheMode.preview) {
        throw const CacheMiss();
      }
      return send();
    }
    final key = url.query.isEmpty ? resource : '$resource?${url.query}';
    return _cached(session.id, key, send, only: session.access.isEmpty);
  }

  Future<http.Response> _pilotResponse(
    Session session,
    String resource,
    PilotAccess? access, [
    Map<String, String>? query,
  ]) async {
    if (access != null && !session.pilotAccess.contains(access)) {
      throw SignInFailure('Sign in to read ${access.label.toLowerCase()}.');
    }
    final response = await _character(session, resource, query);
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SignInFailure('Reconnect this pilot to restore access.');
    }
    if (response.statusCode != 200) throw StateError('Pilot data unavailable');
    return response;
  }

  Future<dynamic> _pilotData(
    Session session,
    String resource, [
    PilotAccess? access,
  ]) async {
    final response = await _pilotResponse(session, resource, access);
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<List<CalendarEvent>> calendar(Session session) async {
    if (!session.pilotAccess.contains(PilotAccess.calendar)) {
      throw const SignInFailure('Sign in to read calendar events.');
    }
    final response = await _cached(session.id, 'calendar', () async {
      final events = <int, dynamic>{};
      final cursors = <int>{};
      int? after;
      while (true) {
        final page = await _character(session, 'calendar', {
          if (after != null) 'from_event': after.toString(),
        });
        if (page.statusCode != 200) return page;
        final rows = jsonDecode(utf8.decode(page.bodyBytes)) as List;
        for (final row in rows) {
          final event = CalendarEvent.fromJson(row);
          events[event.id] = row;
        }
        if (rows.length < 50) {
          return http.Response.bytes(
            utf8.encode(jsonEncode(events.values.toList())),
            200,
            headers: page.headers,
          );
        }
        after = rows.last['event_id'] as int;
        if (!cursors.add(after)) throw StateError('Calendar page repeated');
      }
    }, only: session.access.isEmpty);
    if ([401, 403].contains(response.statusCode)) {
      throw const SignInFailure('Reconnect this pilot to restore access.');
    }
    if (response.statusCode != 200) throw StateError('Calendar unavailable');
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return [for (final row in rows) CalendarEvent.fromJson(row)]
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  Future<CalendarDetail> calendarDetail(Session session, int id) async =>
      CalendarDetail.fromJson(
        await _pilotData(session, 'calendar/$id', PilotAccess.calendar),
      );

  Future<SocialReport> contacts(Session session) async {
    final entries = <int, SocialEntry>{};
    var pages = 1;
    for (var page = 1; page <= pages; page++) {
      final response = await _pilotResponse(
        session,
        'contacts',
        PilotAccess.contacts,
        {'page': page.toString()},
      );
      if (page == 1) pages = _pages(response);
      for (final row in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
        final entry = SocialEntry.contact(row);
        entries[entry.id] = entry;
      }
    }
    final labels = <int, String>{};
    var labelsFailed = false;
    if (entries.values.any((entry) => entry.labels.isNotEmpty)) {
      try {
        final data = await _pilotData(
          session,
          'contacts/labels',
          PilotAccess.contacts,
        ) as List;
        for (final label in data) {
          labels[label['label_id'] as int] = label['label_name'] as String;
        }
      } on SignInFailure {
        rethrow;
      } catch (_) {
        labelsFailed = true;
      }
    }
    return SocialReport(
      entries.values.toList(),
      await availableNames(entries.keys.toSet()),
      labels: labels,
      labelsFailed: labelsFailed,
    );
  }

  Future<SocialReport> standings(Session session) async {
    final data =
        await _pilotData(session, 'standings', PilotAccess.standings) as List;
    final rows = [for (final row in data) SocialEntry.standing(row)];
    return SocialReport(
      rows,
      await availableNames({for (final row in rows) row.id}),
    );
  }

  // Only request public NPC records when an agent is expanded.
  final _divisionNames = <int, String>{};
  Future<AgentInfo> agentInfo(int id) async {
    final npc = await _staticRecord('npcCharacters', id);
    final info = npc['agent'] as Map?;
    final corporation = npc['corporationID'] as int?;
    final location = npc['locationID'] as int?;
    final division = info?['divisionID'] as int?;
    Future<String?> divisionName() async {
      if (division == null) return null;
      if (_divisionNames[division] case final name?) return name;
      try {
        final record = await _staticRecord('npcCorporationDivisions', division);
        return _divisionNames[division] = record['name']['en'] as String;
      } catch (_) {
        return 'Division #$division';
      }
    }

    final (names, department) = await (
      availableNames({?corporation, ?location}),
      divisionName(),
    ).wait;
    return (
      name: npc['name']?['en'] as String?,
      corporation: corporation == null
          ? null
          : names[corporation] ?? 'Corporation #$corporation',
      location: location == null
          ? null
          : names[location] ?? 'Location #$location',
      division: department,
      level: info?['level'] as int?,
      locator: info?['isLocator'] as bool?,
    );
  }

  Future<List<ShipFit>> fittings(Session session) async {
    final rows =
        await _pilotData(session, 'fittings', PilotAccess.fittings) as List;
    return [for (final row in rows) ShipFit.fromJson(row)];
  }

  final _missingNames = <int>{};

  Future<Map<int, String>> availableNames(Set<int> ids) async {
    // A single unavailable ID can cause a 404 for an entire name batch.
    // Split only those batches and bound the work for large lists.
    var budget = 15;
    final found = <int, String>{};
    Future<void> resolve(List<int> batch) async {
      if (batch.isEmpty || budget-- <= 0) return;
      try {
        final names = await skillNames(batch);
        for (final id in batch) {
          if (names[id] case final name?) found[id] = name;
        }
      } on _UnknownName {
        if (batch.length == 1) {
          _missingNames.add(batch.single);
          return;
        }
        final middle = batch.length ~/ 2;
        await resolve(batch.sublist(0, middle));
        await resolve(batch.sublist(middle));
      } catch (_) {
        // Avoid further requests on rate limits, timeouts and outages.
        budget = 0;
      }
    }

    await resolve([
      for (final id in ids)
        if (id > 0 && !_names.containsKey(id) && !_missingNames.contains(id))
          id,
    ]);
    return {for (final id in ids) id: ?(found[id] ?? _names[id])};
  }

  Future<MailPage> mailHeaders(
    Session session, {
    int? label,
    int? before,
  }) async {
    final response = await _pilotResponse(session, 'mail', PilotAccess.mail, {
      if (label != null) 'labels': label.toString(),
      if (before != null) 'last_mail_id': before.toString(),
    });
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return MailPage.fromJson(rows, before: before);
  }

  Future<MailFolders> mailFolders(Session session) async =>
      MailFolders.fromJson(
        await _pilotData(session, 'mail/labels', PilotAccess.mail),
      );

  Future<Map<int, String>> mailingLists(Session session) async {
    final rows =
        await _pilotData(session, 'mail/lists', PilotAccess.mail) as List;
    return {
      for (final row in rows)
        row['mailing_list_id'] as int: row['name'] as String,
    };
  }

  Future<MailMessage> mailMessage(Session session, MailHeader header) async =>
      MailMessage.fromJson(
        header,
        await _pilotData(session, 'mail/${header.id}', PilotAccess.mail),
      );

  final _planetNames = <int, PlanetInfo>{};

  Future<PlanetInfo?> _planetInfo(int id) async {
    try {
      if (_planetNames.containsKey(id)) return _planetNames[id]!;
      final record = await _staticRecord('mapPlanets', id);
      return _planetNames[id] = (
        index: record['celestialIndex'] as int,
        name: record['uniqueName']?['en'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  Future<PlanetaryReport> planetary(Session session) async {
    final rows =
        await _pilotData(session, 'planets', PilotAccess.planets) as List;
    final colonies = await Future.wait(
      rows.map((row) async {
        final id = row['planet_id'] as int;
        final info = _planetInfo(id);
        ColonyLayout? layout;
        try {
          final data = await _pilotData(
            session,
            'planets/$id',
            PilotAccess.planets,
          );
          layout = ColonyLayout.fromJson(data);
        } catch (_) {
          // Keep the colony and other working layouts visible.
        }
        final type = row['planet_type'] as String;
        return Colony(
          id: id,
          info: await info,
          system: row['solar_system_id'] as int,
          type: type[0].toUpperCase() + type.substring(1),
          level: row['upgrade_level'] as int,
          pins: row['num_pins'] as int,
          updated: DateTime.parse(row['last_update'] as String).toUtc(),
          layout: layout,
        );
      }),
    );
    final ids = <int>{
      for (final colony in colonies) ...[
        colony.system,
        for (final pin in colony.extractors ?? const <Extractor>[])
          ?pin.product,
      ],
    };
    Map<int, String> names = {};
    try {
      names = await skillNames(ids);
    } catch (_) {
      // Product IDs and system IDs remain usable during a name service outage.
    }
    colonies.sort((a, b) {
      final system = (names[a.system] ?? a.system.toString()).compareTo(
        names[b.system] ?? b.system.toString(),
      );
      if (system != 0) return system;
      return (a.info?.index ?? a.id).compareTo(b.info?.index ?? b.id);
    });
    return PlanetaryReport(colonies, {
      for (final id in ids)
        if (names[id] != null) id: names[id]!,
    });
  }

  // Only load public reference data for the selected colony. Never send a
  // pilot token, pin ID or inventory quantity to the static data service.
  final _planetTypes = <int, PlanetType>{};
  final _schematics = <int, Schematic>{};

  Future<Map<String, dynamic>> _staticRecord(String table, int id) async {
    final response = await _cached(
      0,
      'static/$table/$id',
      () => client
          .get(
            Uri.https('sde.evetech.net', '/tranquility/latest/$table/$id.json'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 12)),
    );
    return _read(response);
  }

  Future<ColonyCatalog> colonyCatalog(ColonyLayout layout) async {
    final schematics = {for (final pin in layout.pins) ?pin.schematic};
    final types = layout.types;
    bool incomplete = false;
    Future<void> load(Set<int> ids, Future<void> Function(int) read) async {
      final pending = ids.toList();
      while (pending.isNotEmpty) {
        final batch = pending.take(6).toList();
        pending.removeRange(0, batch.length);
        await Future.wait(
          batch.map((id) async {
            try {
              await read(id);
            } catch (_) {
              incomplete = true;
            }
          }),
        );
      }
    }

    await load(schematics.difference(_schematics.keys.toSet()), (id) async {
      final record = await _staticRecord('planetSchematics', id);
      List<PlanetItem> items(bool input) => [
        for (final item in record['types'] as List)
          if (item['isInput'] == input)
            (type: item['typeID'] as int, quantity: item['quantity'] as int),
      ];
      _schematics[id] = (
        name: record['name']['en'] as String,
        seconds: record['cycleTime'] as int,
        inputs: items(true),
        outputs: items(false),
      );
    });
    for (final id in schematics) {
      final recipe = _schematics[id];
      if (recipe != null) {
        types.addAll(
          [...recipe.inputs, ...recipe.outputs].map((item) => item.type),
        );
      }
    }
    await load(types.difference(_planetTypes.keys.toSet()), (id) async {
      final record = await _staticRecord('types', id);
      _planetTypes[id] = (
        name: record['name']['en'] as String,
        capacity: record['capacity'] as num?,
        volume: record['volume'] as num?,
      );
    });
    return ColonyCatalog(_planetTypes, _schematics, incomplete: incomplete);
  }

  Future<List<IndustryJob>> industryJobs(Session session) async {
    final response = await _pilotResponse(
      session,
      'industry/jobs',
      PilotAccess.jobs,
      {'include_completed': 'true'},
    );
    final data = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return data.cast<Map<String, dynamic>>().map(IndustryJob.fromJson).toList()
      ..sort(IndustryJob.compare);
  }

  Future<List<MiningEntry>> miningLedger(Session session) async {
    final entries = <MiningEntry>[];
    var pages = 1;
    for (var page = 1; page <= pages; page++) {
      final response = await _pilotResponse(
        session,
        'mining',
        PilotAccess.mining,
        {'page': '$page'},
      );
      if (page == 1) pages = _pages(response);
      for (final row in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
        entries.add((
          date: row['date'] as String,
          system: row['solar_system_id'] as int,
          type: row['type_id'] as int,
          quantity: row['quantity'] as int,
        ));
      }
    }
    return entries..sort((a, b) => b.date.compareTo(a.date));
  }

  DateTime? _timestamp(String? value) =>
      value == null ? null : DateTime.parse(value).toUtc();

  Future<PilotAttributes> attributes(Session session) async {
    final data = await _pilotData(session, 'attributes');
    return (
      values: {
        for (final label in [
          'Intelligence',
          'Charisma',
          'Willpower',
          'Memory',
          'Perception',
        ])
          label: data[label.toLowerCase()] as int,
      },
      bonus: data['bonus_remaps'] as int?,
      remap: _timestamp(data['last_remap_date']),
      cooldown: _timestamp(data['accrued_remap_cooldown_date']),
    );
  }

  Future<JumpFatigue> fatigue(Session session) async {
    final data =
        await _pilotData(session, 'fatigue', PilotAccess.fatigue) as Map;
    return (
      expiry: _timestamp(data['jump_fatigue_expire_date']),
      lastJump: _timestamp(data['last_jump_date']),
      updated: _timestamp(data['last_update_date']),
    );
  }

  Future<List<int>> implants(Session session) async {
    final data =
        await _pilotData(session, 'implants', PilotAccess.implants) as List;
    return List<int>.from(data);
  }

  Future<List<EveContract>> contracts(Session session) async {
    if (!session.pilotAccess.contains(PilotAccess.contracts)) {
      throw const SignInFailure('Authorize this pilot to view contracts.');
    }
    final rows = <int, EveContract>{};
    var pages = 1;
    for (var page = 1; page <= pages; page++) {
      final response = await _character(session, 'contracts', {
        'page': '$page',
      });
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const SignInFailure('Reconnect this pilot to view contracts.');
      }
      if (response.statusCode != 200) throw StateError('Contracts unavailable');
      if (page == 1) pages = _pages(response);
      for (final data in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
        final contract = EveContract.fromJson(data as Map<String, dynamic>);
        rows[contract.id] = contract;
      }
    }
    return rows.values.toList();
  }

  Future<List<ContractItem>> contractItems(Session session, int id) async {
    final rows = await _pilotData(
      session,
      'contracts/$id/items',
      PilotAccess.contracts,
    ) as List;
    return rows
        .map<ContractItem>(
          (r) => (
            type: r['type_id'] as int,
            quantity: r['quantity'] as int,
            included: r['is_included'] as bool,
            copy: r['raw_quantity'] == -2,
          ),
        )
        .toList();
  }

  Future<List<MarketOrder>> orders(Session session) async {
    final rows =
        await _pilotData(session, 'orders', PilotAccess.orders) as List;
    return rows.map<MarketOrder>((row) {
      final issued = DateTime.parse(row['issued'] as String).toUtc();
      return (
        id: row['order_id'] as int,
        type: row['type_id'] as int,
        location: row['location_id'] as int,
        region: row['region_id'] as int,
        buy: row['is_buy_order'] as bool? ?? false,
        corporation: row['is_corporation'] as bool,
        price: row['price'] as num,
        total: row['volume_total'] as int,
        remaining: row['volume_remain'] as int,
        issued: issued,
        expires: issued.add(Duration(days: row['duration'] as int)),
        range: row['range'] as String,
        minimum: row['min_volume'] as int?,
        escrow: row['escrow'] as num?,
      );
    }).toList()..sort((a, b) => a.expires.compareTo(b.expires));
  }

  Future<CloneSheet> clones(Session session) async {
    final data = await _pilotData(session, 'clones', PilotAccess.clones);
    EveLocation location(Map row) => (
      id: row['location_id'] as int,
      structure: row['location_type'] == 'structure',
    );
    return (
      home: data['home_location'] == null
          ? null
          : location(data['home_location']),
      lastJump: _timestamp(data['last_clone_jump_date']),
      lastMove: _timestamp(data['last_station_change_date']),
      clones: [
        for (final row in data['jump_clones'] as List)
          (
            id: row['jump_clone_id'] as int,
            name: row['name'] as String?,
            location: location(row),
            implants: List<int>.from(row['implants']),
          ),
      ],
    );
  }

  Future<List<Training>> queue(Session session) async {
    if (!session.queueAccess) throw StateError('Missing queue access');
    final response = await _character(session, 'skillqueue');
    if (response.statusCode != 200) throw StateError('Queue unavailable');
    DateTime? date(String? value) =>
        value == null ? null : DateTime.parse(value).toUtc();
    return <Training>[
      for (final row in jsonDecode(utf8.decode(response.bodyBytes)) as List)
        (
          id: row['skill_id'] as int,
          level: row['finished_level'] as int,
          position: row['queue_position'] as int,
          start: date(row['start_date']),
          finish: date(row['finish_date']),
        ),
    ]..sort((a, b) => a.position.compareTo(b.position));
  }

  Future<SkillSheet> skills(Session session) async {
    final data = _read(await _character(session, 'skills'));
    return (
      total: data['total_sp'] as int,
      unallocated: data['unallocated_sp'] as int? ?? 0,
      skills: [
        for (final row in data['skills'] as List)
          (
            id: row['skill_id'] as int,
            trained: row['trained_skill_level'] as int,
            active: row['active_skill_level'] as int,
            points: row['skillpoints_in_skill'] as int,
          ),
      ],
    );
  }
}
