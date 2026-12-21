import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:jose/jose.dart';

import 'characters_test.dart' show FakeEsi;
import '../tool/check_esi_scopes.dart' as audit;

void main() {
  final key = JsonWebKey.generate('RS256', keyBitLength: 2048);
  late EveSso sso;
  late JsonWebKey signer;
  late String challenge;
  late String requestedScopes;
  late Map<String, dynamic> claims;
  setUp(() {
    requestedScopes = '$skillsScope $queueScope';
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
        expect(p['scope'], requestedScopes);
        expect(p['code_challenge_method'], 'S256');
        challenge = p['code_challenge']!;
        return '$callback?code=one&state=${p['state']}';
      },
    );
  });
  test('adding each character requests every scope once and rejects incomplete consent', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final roster = CharacterRoster(sso, FakeEsi());
    addTearDown(roster.dispose);
    await roster.load();
    final scopes = [
      skillsScope,
      queueScope,
      ...homeScopes,
      assetsScope,
      structuresScope,
      for (final access in PilotAccess.values) access.scope,
      for (final report in CorpReport.values) report.scope,
    ];
    expect(scopes.toSet(), hasLength(scopes.length));
    expect(scopes.toSet(), audit.requiredGrants.values.toSet());
    final instructions = File('README.md')
        .readAsStringSync()
        .split('## EVE registration reference')
        .last
        .split('## Run on')
        .first;
    final documented = const LineSplitter()
        .convert(instructions)
        .map((line) => line.trim())
        .where((line) => line.startsWith('esi-'));
    expect(documented, unorderedEquals(scopes));
    expect(instructions, contains(callback));
    expect(scopes, contains(walletScope));
    expect(
      scopes,
      containsAll([
        'esi-industry.read_character_jobs.v1',
        'esi-industry.read_character_mining.v1',
        'esi-planets.manage_planets.v1',
        'esi-mail.read_mail.v1',
        'esi-calendar.read_calendar_events.v1',
        'esi-ui.write_waypoint.v1',
        'esi-fittings.read_fittings.v1',
        'esi-characters.read_contacts.v1',
        'esi-characters.read_standings.v1',
      ]),
    );
    requestedScopes = scopes.join(' ');
    claims['scp'] = scopes;
    await roster.add();
    expect(roster.error, isNull);
    final first = roster.active!;
    expect(first.id, 42);
    expect(roster.hasWallet(first), isTrue);
    expect(roster.hasAssets(first), isTrue);
    expect(roster.hasStructures(first), isTrue);
    for (final access in PilotAccess.values) {
      expect(roster.canRead(first, access), isTrue);
    }
    for (final report in CorpReport.values) {
      expect(roster.authorizedFor(first, report), isTrue);
    }
    claims['sub'] = 'CHARACTER:EVE:43';
    claims['scp'] = scopes
        .where((s) => s != CorpReport.divisions.scope)
        .toList();
    await roster.add();
    expect(roster.error, contains('corporation permissions'));
    expect(roster.pilots.single, first);
    claims['scp'] = requestedScopes;
    await roster.add();
    expect(roster.error, isNull);
    expect(roster.pilots.map((p) => p.id), [43, 42]);
  });
  test('pilot permissions are optional, verified and preserved on refresh', () async {
    final basic = await sso.login();
    expect(basic.pilotAccess, isEmpty);
    final access = PilotAccess.values.toSet();
    requestedScopes = [
      skillsScope,
      queueScope,
      walletScope,
      assetsScope,
      structuresScope,
      ...access.map((p) => p.scope),
    ].join(' ');
    claims['scp'] = requestedScopes.split(' ')..removeLast();
    Future<Session> login() => sso.login(
      wallet: true,
      assets: true,
      structures: true,
      pilotAccess: access,
    );
    await expectLater(login(), throwsA(isA<SignInFailure>()));
    claims['scp'] = requestedScopes;
    final session = await login();
    expect(session.pilotAccess, access);
    expect((await sso.refresh(42, 'old')).pilotAccess, access);
    final esi = Esi(
      MockClient((request) async {
        expect(request.url.path, startsWith('/characters/42/'));
        expect(
          request.headers['Authorization'],
          'Bearer ${request.url.path.endsWith("attributes") ? basic.access : session.access}',
        );
        return switch (request.url.pathSegments.last) {
          'attributes' => Response(
            '{"intelligence":24,"memory":20,"charisma":18,"willpower":21,"perception":23,"last_remap_date":"2024-01-01T00:00:00Z","bonus_remaps":0}',
            200,
          ),
          'fatigue' => Response(
            '{"jump_fatigue_expire_date":"2026-12-20T00:00:00Z"}',
            200,
          ),
          'clones' => Response(
            '{"home_location":{"location_id":432,"location_type":"station"},"jump_clones":[{"jump_clone_id":9,"location_type":"structure","location_id":1234567890123,"implants":[5,6]}]}',
            200,
          ),
          'implants' => Response('[7,8]', 200),
          _ => fail('unexpected resource'),
        };
      }),
    );
    final attributes = await esi.attributes(basic);
    expect(attributes.values['Memory'], 20);
    expect(attributes.bonus, 0);
    expect(attributes.cooldown, isNull);
    expect(attributes.remap, DateTime.utc(2024));
    await expectLater(esi.fatigue(basic), throwsA(isA<SignInFailure>()));
    await expectLater(esi.clones(basic), throwsA(isA<SignInFailure>()));
    await expectLater(esi.implants(basic), throwsA(isA<SignInFailure>()));
    expect((await esi.fatigue(session)).expiry, DateTime.utc(2026, 12, 20));
    final clones = await esi.clones(session);
    expect(clones.home?.structure, isFalse);
    expect(clones.clones.single.location.structure, isTrue);
    expect(clones.clones.single.implants, [5, 6]);
    expect(await esi.implants(session), [7, 8]);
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
  test(
    'Home details require consent and keep credentials off public requests',
    () async {
      final basic = await sso.login();
      expect(basic.homeAccess, isFalse);
      requestedScopes = [skillsScope, queueScope, ...homeScopes].join(' ');
      await expectLater(
        sso.login(homeDetails: true),
        throwsA(isA<SignInFailure>()),
      );
      claims['scp'] = [skillsScope, queueScope, ...homeScopes];
      final session = await sso.login(homeDetails: true);
      final esi = Esi(
        MockClient((request) async {
          final path = request.url.path;
          if (path.startsWith('/characters/42/')) {
            expect(
              request.headers['Authorization'],
              'Bearer ${session.access}',
            );
          } else {
            expect(request.headers.containsKey('Authorization'), isFalse);
          }
          return switch (path) {
            '/characters/42' => Response(
              '{"corporation_id":87,"birthday":"2012-05-09T12:00:00Z","security_status":4.78}',
              200,
            ),
            '/corporations/87' => Response(
              '{"name":"Test Corp","ticker":"TC","member_count":6}',
              200,
            ),
            '/characters/42/wallet' => Response('123456.78', 200),
            '/characters/42/ship' => Response('{"ship_type_id":123}', 200),
            '/characters/42/location' => Response(
              '{"solar_system_id":456}',
              200,
            ),
            '/universe/names' => Response(
              '[{"id":456,"name":"Jita"},{"id":123,"name":"Rifter"}]',
              200,
            ),
            _ => fail('Unexpected request'),
          };
        }),
      );
      expect((await esi.corporation(42))?.name, 'Test Corp');
      expect(esi.profileFor(42), (birthday: '2012-05-09', security: 4.78));
      expect(esi.profileFor(43), isNull);
      await expectLater(esi.homeDetails(basic), throwsStateError);
      expect(await esi.homeDetails(session), (
        balance: 123456.78,
        location: (system: 'Jita', dock: null, docked: false),
        ship: (type: 123, hull: 'Rifter', name: null),
      ));
    },
  );
  test(
    'asset consent preserves wallet scope and requests all inventory pages',
    () async {
      final basic = await sso.login();
      requestedScopes = '$skillsScope $queueScope $walletScope $assetsScope';
      claims['scp'] = [skillsScope, queueScope, walletScope];
      await expectLater(
        sso.login(wallet: true, assets: true),
        throwsA(isA<SignInFailure>()),
      );
      claims['scp'] = requestedScopes.split(' ');
      final session = await sso.login(wallet: true, assets: true);
      expect(session.walletAccess, isTrue);
      final calls = <int>[];
      final esi = Esi(
        MockClient((request) async {
          expect(request.url.path, '/characters/42/assets');
          expect(request.headers['Authorization'], 'Bearer ${session.access}');
          final page = int.parse(request.url.queryParameters['page']!);
          calls.add(page);
          return Response(
            jsonEncode([
              {
                'item_id': page,
                'location_id': 6001,
                'location_flag': 'Hangar',
                'location_type': 'station',
                'type_id': 34,
                'quantity': 20,
                'is_singleton': false,
              },
            ]),
            200,
            headers: {'X-Pages': '2'},
          );
        }),
      );
      await expectLater(esi.assets(basic), throwsA(isA<SignInFailure>()));
      expect(calls, isEmpty);
      expect((await esi.assets(session)).map((a) => a.id), [1, 2]);
      expect(calls, [1, 2]);
      calls.clear();
      await esi.assets(
        session,
        onPage: (page, pages) {
          expect(pages, 2);
          return false;
        },
      );
      expect(calls, [1]);
    },
  );
  test(
    'structure lookup is scoped, handles denial and keeps names private',
    () async {
      final basic = await sso.login();
      requestedScopes =
          '$skillsScope $queueScope $walletScope $assetsScope $structuresScope';
      claims['scp'] = [skillsScope, queueScope, walletScope, assetsScope];
      await expectLater(
        sso.login(wallet: true, assets: true, structures: true),
        throwsA(isA<SignInFailure>()),
      );
      claims['scp'] = requestedScopes.split(' ');
      final session = await sso.login(
        wallet: true,
        assets: true,
        structures: true,
      );
      final calls = <String>[];
      final esi = Esi(
        MockClient((r) async {
          calls.add(r.url.path);
          expect(r.headers['Authorization'], 'Bearer ${session.access}');
          return switch (r.url.path) {
            '/universe/structures/1012345678901' => Response(
              '{"name":"Test citadel","solar_system_id":30000142}',
              200,
            ),
            '/universe/structures/1012345678902' => Response('{}', 403),
            _ => Response('{}', 429),
          };
        }),
      );
      await expectLater(
        esi.structureInfo(basic, 1012345678901),
        throwsA(isA<SignInFailure>()),
      );
      expect(calls, isEmpty);
      expect(await esi.structureInfo(session, 1012345678901), (
        name: 'Test citadel',
        system: 30000142,
      ));
      expect(await esi.structureInfo(session, 1012345678902), isNull);
      await expectLater(
        esi.structureInfo(session, 1012345678903),
        throwsStateError,
      );
      expect(await esi.skillNames([]), isEmpty);
    },
  );
  test('wallet-only consent, journal pages and transaction cursors', () async {
    final basic = await sso.login();
    requestedScopes = '$skillsScope $queueScope $walletScope';
    await expectLater(sso.login(wallet: true), throwsA(isA<SignInFailure>()));
    claims['scp'] = requestedScopes.split(' ');
    final session = await sso.login(wallet: true);
    expect(session.homeAccess, isFalse);
    final seen = <String>[];
    final esi = Esi(
      MockClient((request) async {
        final path = request.url.path;
        seen.add(request.url.query);
        if (path == '/universe/names') {
          expect(request.headers.containsKey('Authorization'), isFalse);
          return Response('[{"id":34,"name":"Tritanium"}]', 200);
        }
        expect(request.headers['Authorization'], 'Bearer ${session.access}');
        const date = '2026-01-01T11:00:00Z';
        if (path == '/characters/42/wallet') return Response('1234.56', 200);
        if (path.endsWith('/journal')) {
          return Response(
            '[{"date":"$date","id":12,"amount":-5,"ref_type":"market_tax","balance":30}]',
            200,
            headers: {'X-Pages': '2'},
          );
        }
        if (request.url.query.isNotEmpty) return Response('[]', 200);
        return Response(
          '[{"date":"$date","transaction_id":17,"type_id":34,"is_buy":true,"quantity":3,"unit_price":2.5},{"date":"2026-01-02T11:00:00Z","transaction_id":18,"type_id":34,"is_buy":false,"quantity":2,"unit_price":6}]',
          200,
        );
      }),
    );
    await expectLater(esi.walletBalance(basic), throwsA(isA<SignInFailure>()));
    expect(seen, isEmpty);
    expect((await esi.homeDetails(session)).balance, 1234.56);
    final journal = await esi.walletPage(session, WalletFeed.journal);
    expect(journal.entries.single.detail, 'Balance 30.00 ISK');
    expect(journal.entries.single.balance, 30);
    expect(journal.next, 2);
    expect(
      (await esi.walletPage(
        session,
        WalletFeed.journal,
        cursor: journal.next,
      )).next,
      isNull,
    );
    final trades = await esi.walletPage(session, WalletFeed.transactions);
    expect(trades.entries.first.title, 'Sold Tritanium');
    expect(trades.entries.map((e) => e.amount), [12, -7.5]);
    expect(trades.next, 17);
    expect(
      (await esi.walletPage(
        session,
        WalletFeed.transactions,
        cursor: trades.next,
      )).next,
      isNull,
    );
    expect(seen, containsAll(['page=1', 'page=2', 'from_id=17']));
  });
  test('corporation scopes are verified and only the selected pilot can read reports', () async {
    final basic = await sso.login();
    final access = CorpReport.values.toSet();
    requestedScopes = [
      skillsScope,
      queueScope,
      for (final r in access) r.scope,
    ].join(' ');
    await expectLater(
      sso.login(reports: access),
      throwsA(isA<SignInFailure>()),
    );
    claims['scp'] = requestedScopes.split(' ');
    final session = await sso.login(reports: access);
    expect(session.reports, access);
    var requests = 0;
    final esi = Esi(
      MockClient((request) async {
        requests++;
        if (request.url.path == '/universe/names') {
          expect(request.headers.containsKey('Authorization'), isFalse);
          return Response(
            '[{"id":11,"name":"Zed"},{"id":12,"name":"Ada"}]',
            200,
          );
        }
        expect(request.headers['Authorization'], 'Bearer ${session.access}');
        return switch (request.url.path) {
          '/corporations/87/members' => Response('[11,12]', 200),
          '/corporations/87/wallets' => Response(
            '[{"division":1,"balance":1234.56}]',
            200,
          ),
          '/corporations/87/divisions' => Response(
            '{"wallet":[{"division":1,"name":"Operations"}]}',
            200,
          ),
          _ => Response('server detail', 403),
        };
      }),
    );
    await expectLater(
      esi.corporationReport(basic, 87, CorpReport.members),
      throwsA(isA<SignInFailure>()),
    );
    expect(requests, 0);
    expect(
      (await esi.corporationReport(
        session,
        87,
        CorpReport.members,
      )).map((r) => r.label),
      ['Ada', 'Zed'],
    );
    expect(
      (await esi.corporationReport(
        session,
        87,
        CorpReport.wallets,
      )).single.balance,
      1234.56,
    );
    expect(
      (await esi.corporationReport(
        session,
        87,
        CorpReport.divisions,
      )).single.value,
      'Operations',
    );
    await expectLater(
      esi.corporationReport(session, 88, CorpReport.wallets),
      throwsA(
        isA<SignInFailure>().having(
          (e) => e.message,
          'safe message',
          allOf(contains('Accountant'), isNot(contains('server detail'))),
        ),
      ),
    );
  });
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
        "training_start_sp":550,"level_end_sp":1415,
        "start_date":"2026-12-18T10:00:00Z","finish_date":"2026-12-18T12:00:00Z"}
      ]''', 200);
      }),
    );
    final queue = await esi.queue(session);
    expect(queue.first.id, 22);
    expect(queue.first.startSp, 550);
    expect(queue.first.endSp, 1415);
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
  test('consent denial does not describe waypoint access as read-only', () async {
    final denied = EveSso(
      MockClient((_) async => fail('No token request after denial')),
      openBrowser: (url) async =>
          '$callback?error=access_denied&state=${url.queryParameters['state']}',
    );
    await expectLater(
      denied.login(pilotAccess: {PilotAccess.waypoint}),
      throwsA(
        isA<SignInFailure>().having(
          (error) => error.message,
          'message',
          isNot(contains('read-only')),
        ),
      ),
    );
  });

  test('release check detects missing routes and unexpected grants', () {
    final paths = <String, dynamic>{};
    for (final entry in audit.requiredGrants.entries) {
      final (method, path) = entry.key;
      paths[path] = {
        method: {
          'security': [
            {
              'OAuth2': [entry.value],
            },
          ],
        },
      };
    }
    final published = audit.requiredGrants.values.toSet();
    expect(audit.compareSpec(paths, published), isEmpty);
    expect(audit.compareSpec(paths, published.difference({skillsScope})), [
      contains(skillsScope),
    ]);
    final grant =
        paths['/characters/{character_id}/wallet']['get']['security'].single;
    grant['ExtraScheme'] = <String>[];
    expect(audit.compareSpec(paths, published), [contains('ExtraScheme')]);
    grant.remove('ExtraScheme');
    paths.remove('/characters/{character_id}/skills');
    paths['/ui/autopilot/waypoint']['post']['security'] = [
      {
        'OAuth2': [skillsScope],
      },
    ];
    expect(audit.compareSpec(paths, published), hasLength(2));
    expect(
      audit.requiredGrants.entries
          .where((e) => e.key.$1 != 'get')
          .map((e) => e.value),
      [PilotAccess.waypoint.scope],
    );
  });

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
