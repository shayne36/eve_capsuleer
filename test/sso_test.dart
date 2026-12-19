import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:jose/jose.dart';

void main() {
  final key = JsonWebKey.generate('RS256', keyBitLength: 2048);
  late EveSso sso;
  late JsonWebKey signer;
  late String challenge;
  late Map<String, dynamic> claims;
  setUp(() {
    signer = key;
    claims = {
      'sub': 'CHARACTER:EVE:42',
      'name': 'Pilot',
      'aud': ['app', 'EVE Online'],
      'iss': 'https://login.eveonline.com/',
      'scp': [skillsScope, queueScope],
      'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
    };
    sso = EveSso(
      MockClient((request) async {
        expect(request.url.origin, 'https://login.eveonline.com');
        switch (request.url.path) {
          case '/v2/oauth/token':
            final form = request.bodyFields;
            expect(form['client_id'], 'app');
            expect(form.containsKey('client_secret'), false);
            if (form['grant_type'] == 'authorization_code') {
              expect(form['code'], 'one');
              expect(form['redirect_uri'], callback);
              expect(
                base64Url
                    .encode(
                      sha256
                          .convert(ascii.encode(form['code_verifier']!))
                          .bytes,
                    )
                    .replaceAll('=', ''),
                challenge,
              );
            } else {
              expect(form['refresh_token'], 'old');
            }
            final builder = JsonWebSignatureBuilder()
              ..jsonContent = claims
              ..addRecipient(signer, algorithm: 'RS256');
            return Response(
              jsonEncode({
                'access_token': builder.build().toCompactSerialization(),
                'refresh_token': 'new',
              }),
              200,
            );
          case '/.well-known/oauth-authorization-server':
            return Response(
              '{"jwks_uri":"https://login.eveonline.com/oauth/jwks"}',
              200,
            );
          case '/oauth/jwks':
            return Response(
              jsonEncode({
                'keys': [
                  {...key.toPublicJson(), 'alg': 'RS256'},
                ],
              }),
              200,
            );
          default:
            fail('Unexpected URL');
        }
      }),
      clientId: 'app',
      openBrowser: (url) async {
        expect(url.path, '/v2/oauth/authorize');
        final p = url.queryParameters;
        expect(p['redirect_uri'], 'eveauth-capsuleer://sso/callback');
        expect(p['scope'], '$skillsScope $queueScope');
        expect(p['code_challenge_method'], 'S256');
        challenge = p['code_challenge']!;
        return '$callback?code=one&state=${p['state']}';
      },
    );
  });
  test(
    'skills-only tokens can restore an older pilot but cannot complete login',
    () async {
      claims['scp'] = skillsScope;
      await expectLater(
        sso.login(),
        throwsA(
          isA<SignInFailure>().having(
            (e) => e.message,
            'message',
            contains('Training queue access'),
          ),
        ),
      );
      expect((await sso.refresh(42, 'old')).queueAccess, isFalse);
    },
  );
  test('automatic queue access, authenticated route and ordering', () async {
    final session = await sso.login();
    expect(session.queueAccess, isTrue);
    final esi = Esi(
      MockClient((request) async {
        expect(
          request.url.toString(),
          'https://esi.evetech.net/characters/42/skillqueue',
        );
        expect(request.headers['Authorization'], 'Bearer ${session.access}');
        return Response('''[
        {"queue_position":1,"skill_id":11,"finished_level":4},
        {"queue_position":0,"skill_id":22,"finished_level":2,
        "start_date":"2026-12-18T10:00:00Z","finish_date":"2026-12-18T12:00:00Z"}
      ]''', 200);
      }),
    );
    final queue = await esi.queue(session);
    expect(queue.first.id, 22);
    expect(queue.first.finish, DateTime.utc(2026, 12, 18, 12));
    expect(queue.last.finish, isNull);
  });
  test('reject a token signed by an unknown key', () async {
    signer = JsonWebKey.generate('RS256', keyBitLength: 2048);
    await expectLater(
      sso.login(),
      throwsA(
        isA<SignInFailure>().having(
          (e) => e.message,
          'safe message',
          contains('signature'),
        ),
      ),
    );
  });
  test('accept the exact issuer published in CCP discovery', () async {
    claims['iss'] = 'https://login.eveonline.com';
    claims['scp'] = '$skillsScope $queueScope';
    expect((await sso.login()).id, 42);
  });
  test('reject an issuer that only starts with the CCP hostname', () async {
    claims['iss'] = 'https://login.eveonline.com.invalid';
    await expectLater(
      sso.login(),
      throwsA(
        isA<SignInFailure>().having(
          (e) => e.message,
          'safe message',
          contains('issuer'),
        ),
      ),
    );
  });
  test(
    'exchange failure shows the status without exposing response data',
    () async {
      final denied = EveSso(
        MockClient((_) async => Response('private data', 400)),
        openBrowser: (url) async =>
            '$callback?code=private&state=${url.queryParameters['state']}',
      );
      await expectLater(
        denied.login(),
        throwsA(
          isA<SignInFailure>().having(
            (e) => e.message,
            'safe message',
            'Sign-in exchange failed (HTTP 400). Please sign in again.',
          ),
        ),
      );
    },
  );
  test('PKCE login and rotated refresh', () async {
    expect((await sso.login()).id, 42);
    expect((await sso.refresh(42, 'old')).refresh, 'new');
    await expectLater(sso.refresh(43, 'old'), throwsFormatException);
  });
  for (final change in {
    'iss': 'wrong',
    'aud': ['other', 'EVE Online'],
    'exp': 1,
    'scp': [],
    'sub': 'invalid',
  }.entries) {
    test('reject wrong ${change.key}', () async {
      claims[change.key] = change.value;
      await expectLater(sso.login(), throwsFormatException);
    });
  }
  test('reject wrong state before token exchange', () async {
    final bad = EveSso(
      MockClient((_) async => fail('No request expected')),
      clientId: 'app',
      openBrowser: (_) async => '$callback?code=x&state=wrong',
    );
    await expectLater(bad.login(), throwsFormatException);
  });
  test('ESI skills use selected character and bearer token', () async {
    final session = await sso.login();
    final esi = Esi(
      MockClient((r) async {
        expect(
          r.url.toString(),
          'https://esi.evetech.net/characters/42/skills',
        );
        expect(r.headers['Authorization'], 'Bearer ${session.access}');
        return Response(
          '{"total_sp":123,"skills":[{"skill_id":33,"trained_skill_level":2,"active_skill_level":1,"skillpoints_in_skill":123}]}',
          200,
        );
      }),
    );
    final sheet = await esi.skills(session);
    expect(sheet.total, 123);
    expect(sheet.unallocated, 0);
    expect(sheet.skills.single, (id: 33, trained: 2, active: 1, points: 123));
  });

  test('public name lookup caches skills and sends no credentials', () async {
    var calls = 0;
    final esi = Esi(
      MockClient((request) async {
        calls++;
        expect(request.url.path, '/universe/names');
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(request.body, '[33]');
        return Response('[{"id":33,"name":"Example"}]', 200);
      }),
    );
    const skills = [33];
    expect((await esi.skillNames(skills))[33], 'Example');
    await esi.skillNames(skills);
    expect(calls, 1);
  });
}
