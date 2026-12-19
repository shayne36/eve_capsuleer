import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:jose/jose.dart';

const callback = 'eveauth-capsuleer://sso/callback';
const skillsScope = 'esi-skills.read_skills.v1';
const queueScope = 'esi-skills.read_skillqueue.v1';
const _login = 'https://login.eveonline.com';
const _headers = {'User-Agent': 'EVE Capsuleer/1.0 (Android)'};

// Only these locally written messages can be shown to the player.
class SignInFailure extends FormatException {
  const SignInFailure(super.message);
}

typedef Session = ({
  int id,
  String name,
  String access,
  String refresh,
  DateTime expiry,
  bool queueAccess,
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

  Future<Session> login() async {
    if (clientId.isEmpty) throw StateError('Missing client ID');
    final verifier = _randomValue();
    final state = _randomValue();
    final url = Uri.parse('$_login/v2/oauth/authorize').replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': callback,
        'scope': '$skillsScope $queueScope',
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
      throw const SignInFailure(
        'EVE did not grant access. Approve read-only access to skills and the training queue.',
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
      throw SignInFailure(
        '$step could not reach EVE. Check your connection and retry.',
      );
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
typedef SkillSheet = ({int total, int unallocated, List<Skill> skills});
typedef Training = ({
  int id,
  int level,
  int position,
  DateTime? start,
  DateTime? finish,
});

class Esi {
  Esi(this.client);
  final http.Client client;

  static const _esiHeaders = {
    ..._headers,
    'X-Compatibility-Date': '2026-12-17',
  };
  final _names = <int, String>{};

  Future<Map<int, String>> skillNames(Iterable<int> skillIds) async {
    final missing = skillIds.toSet().difference(_names.keys.toSet()).toList();
    for (var start = 0; start < missing.length; start += 1000) {
      final ids = missing.skip(start).take(1000).toList();
      final response = await client
          .post(
            Uri.https('esi.evetech.net', '/universe/names'),
            headers: {..._esiHeaders, 'Content-Type': 'application/json'},
            body: jsonEncode(ids),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw StateError('Name lookup failed');
      for (final row in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
        _names[row['id'] as int] = row['name'] as String;
      }
    }
    return _names;
  }

  Future<http.Response> _character(Session session, String resource) {
    final url = Uri.https(
      'esi.evetech.net',
      '/characters/${session.id}/$resource',
    );
    return client
        .get(
          url,
          headers: {
            ..._esiHeaders,
            'Authorization': 'Bearer ${session.access}',
          },
        )
        .timeout(const Duration(seconds: 15));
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
