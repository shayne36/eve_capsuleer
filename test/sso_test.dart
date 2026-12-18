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
      'scp': [skillsScope],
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
        expect(p['scope'], skillsScope);
        expect(p['code_challenge_method'], 'S256');
        challenge = p['code_challenge']!;
        return '$callback?code=one&state=${p['state']}';
      },
    );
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
    claims['scp'] = skillsScope;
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
        return Response('{"total_sp":123}', 200);
      }),
    );
    expect(await esi.skillPoints(session), 123);
  });
}
