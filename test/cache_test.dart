import 'dart:async';
import 'dart:convert';

import 'package:eve_capsuleer/background_sync.dart';
import 'package:eve_capsuleer/cache_widgets.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_cache.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/fitting_data.dart';
import 'package:eve_capsuleer/skill_plans.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeSso;

class OfflineSso extends FakeSso {
  bool revoked = false;
  Completer<void>? gate;
  @override
  Future<Session> refresh(int id, String token) async {
    await gate?.future;
    if (revoked) throw const SignInFailure('Revoked');
    throw const EveUnavailable('Offline');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DateTime now;
  late EveCache cache;
  final db = <(int, String), Map<dynamic, dynamic>>{};
  var generation = 0;
  setUp(() {
    db.clear();
    now = DateTime.utc(2026, 12, 18);
    cache = EveCache(clock: () => now);
    messenger.setMockMethodCallHandler(EveCache.channel, (call) async {
      final map = call.arguments as Map;
      final pilot = map['pilot'] as int?;
      final key = map['key'] as String?;
      switch (call.method) {
        case 'get':
          return {...?db[(pilot!, key!)], 'generation': generation};
        case 'put':
          if (map['generation'] == generation) db[(pilot!, key!)] = map;
          return null;
        case 'stats':
          return [
            for (final row in db.values)
              {
                'category': row['category'],
                'size': (row['data'] as Uint8List).length,
                'saved': row['saved'],
              },
          ];
        case 'clear':
          generation++;
          db.removeWhere(
            (id, _) =>
                (pilot == null || id.$1 == pilot) &&
                (key == null || id.$2 == key),
          );
          return null;
        default:
          throw StateError('Unknown method');
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(EveCache.channel, null));

  test(
    'quickly reopening Assets does not inherit a cancelled page request',
    () async {
      final session = (FakeSso()..assetPilots.add(1)).issue(1);
      final pending = Completer<void>();
      final sent = Completer<void>();
      var calls = 0;
      final api = Esi(
        MockClient((request) async {
          if (++calls == 1) {
            sent.complete();
            await pending.future;
          }
          return Response(
            jsonEncode([
              {
                'item_id': 1,
                'type_id': 34,
                'quantity': 100,
                'location_id': 60001,
                'location_type': 'station',
                'location_flag': 'Hangar',
              },
            ]),
            200,
          );
        }),
        cache: cache,
      );
      final first = api.assets(session, onPage: (_, _) => false);
      await sent.future;
      final reopened = api.assets(session, onPage: (_, _) => true);
      pending.complete();
      expect(await first, isEmpty);
      expect((await reopened).single.quantity, 100);
      expect((await api.assets(session)).single.quantity, 100);
      expect(calls, 2);
    },
  );

  test('deduplicates overlapping reads, isolates pilots and honors page metadata and ESI expiry', () async {
    var calls = 0;
    Future<Response> send() async => Response(
      '${++calls}',
      200,
      headers: {
        'X-Pages': '5',
        'cache-control': 'private, max-age=120',
        'age': '20',
      },
    );
    Future<Response> get([int id = 1]) =>
        cache.request(id, 'wallet/journal?page=1', send);
    await Future.wait([get(), get()]);
    expect(calls, 1);
    expect((await get()).headers['x-pages'], '5');
    expect((await get(2)).body, '2');
    now = now.add(const Duration(seconds: 99));
    expect((await withCacheMode(CacheMode.refresh, get)).body, '1');
    now = now.add(const Duration(seconds: 2));
    expect((await get()).body, '1');
    expect((await withCacheMode(CacheMode.refresh, get)).body, '3');
    now = now.add(const Duration(minutes: 16));
    expect((await get()).body, '4');
    await cache.clear(pilot: 1);
    expect(db.keys.single.$1, 2);
  });

  test('stale fallback preserves time and never masks a denied request or drives a background sync', () async {
    var status = 200;
    Future<Response> get() =>
        cache.request(1, 'skillqueue', () async => Response('[1]', status));
    await get();
    final before = now;
    now = now.add(const Duration(minutes: 10));
    status = 503;
    expect((await get()).body, '[1]');
    expect(cache.stale(1, 'skillqueue'), isTrue);
    expect(cache.saved.values.single.isAtSameMomentAs(before), isTrue);
    expect((await withCacheMode(CacheMode.sync, get)).statusCode, 503);
    status = 403;
    expect((await get()).statusCode, 403);
    expect(db, isEmpty);
    await expectLater(
      withCacheMode(CacheMode.preview, get),
      throwsA(isA<CacheMiss>()),
    );
  });

  test(
    'clear during an in-flight refresh cannot repopulate the cache',
    () async {
      final started = Completer<void>();
      final reply = Completer<Response>();
      final request = cache.request(1, 'skills', () {
        started.complete();
        return reply.future;
      });
      await started.future;
      await cache.clear();
      reply.complete(Response('{}', 200));
      await request;
      expect(db, isEmpty);
      await cache.request(
        1,
        'wallet',
        () async => Response('10', 200, headers: {'cache-control': 'no-store'}),
      );
      expect(db, isEmpty);
    },
  );

  test(
    'the SQLite inventory snapshot is reused only after every page succeeds',
    () async {
      var run = 1;
      var calls = 0;
      final session = (FakeSso()..assetPilots.add(1)).issue(1);
      final api = Esi(
        MockClient((request) async {
          calls++;
          final page = int.parse(request.url.queryParameters['page']!);
          if (run == 2 && page == 2) return Response('', 503);
          return Response(
            jsonEncode([
              {
                'item_id': page,
                'quantity': run,
                'location_id': 60000001,
                'type_id': 34,
                'location_type': 'station',
                'location_flag': 'Hangar',
              },
            ]),
            200,
            headers: {'x-pages': '2'},
          );
        }),
        cache: cache,
      );
      expect((await api.assets(session)).map((e) => e.quantity), [1, 1]);
      expect((await api.assets(session)).length, 2);
      expect(calls, 2);
      run = 2;
      now = now.add(const Duration(hours: 2));
      expect((await api.assets(session)).map((e) => e.quantity), [1, 1]);
      expect(cache.stale(1, 'assets'), isTrue);
      run = 3;
      expect((await api.assets(session)).map((e) => e.quantity), [3, 3]);
      expect(cache.notice.value, isNull);
      expect(db.length, 1);
    },
  );

  test('a partial calendar cannot replace the last complete schedule or cache the description', () async {
    final session = (FakeSso()..pilotGrants[1] = {PilotAccess.calendar}).issue(
      1,
    );
    var failed = false;
    final api = Esi(
      MockClient((request) async {
        if (request.url.path.endsWith('/calendar/1')) {
          return Response(
            jsonEncode({
              'date': '2030-01-01T00:00:00Z',
              'event_id': 1,
              'duration': 60,
              'owner_name': 'Test',
              'text': 'Private description',
            }),
            200,
          );
        }
        if (request.url.queryParameters.containsKey('from_event')) {
          return failed ? Response('', 503) : Response('[]', 200);
        }
        return Response(
          jsonEncode([
            for (var i = 1; i <= 50; i++)
              {
                'event_id': i,
                'event_date': '2030-01-01T00:00:00Z',
                'title': failed ? 'Changed' : 'Original',
              },
          ]),
          200,
        );
      }),
      cache: cache,
    );
    expect(await api.calendar(session), hasLength(50));
    expect(
      (await api.calendarDetail(session, 1)).description,
      'Private description',
    );
    expect(db.values.single['category'], 'Calendar');
    expect(
      utf8.decode(db.values.single['data'] as Uint8List),
      isNot(contains('Private')),
    );
    failed = true;
    now = now.add(const Duration(hours: 1));
    expect((await api.calendar(session)).first.title, 'Original');
    expect(cache.staleCategory(1, 'Calendar'), isTrue);
    await expectLater(
      withCacheMode(CacheMode.sync, () => api.calendar(session)),
      throwsStateError,
    );
  });

  test(
    'mail bodies and role-restricted corporation responses bypass storage',
    () async {
      final session =
          (FakeSso()
                ..pilotGrants[1] = {PilotAccess.mail}
                ..access[1] = {CorpReport.wallets})
              .issue(1);
      var calls = 0;
      final api = Esi(
        MockClient((request) async {
          calls++;
          return switch (request.url.path) {
            '/characters/1/mail' => Response(
              '[{"mail_id":19,"subject":"Test"}]',
              200,
            ),
            '/characters/1/mail/19' => Response(
              '{"body":"Body is private"}',
              200,
            ),
            '/corporations/77/wallets' => Response(
              '[{"division":1,"balance":567}]',
              200,
            ),
            _ => throw StateError('Unexpected path'),
          };
        }),
        cache: cache,
      );
      for (var i = 0; i < 2; i++) {
        final header = (await api.mailHeaders(session)).rows.single;
        expect(
          (await api.mailMessage(session, header)).body,
          'Body is private',
        );
        expect(
          (await api.corporationReport(
            session,
            77,
            CorpReport.wallets,
          )).single.balance,
          567,
        );
      }
      expect(calls, 5);
      expect(db.values.single['category'], 'Mail headers');
    },
  );

  test(
    'invalid and timed-out refreshes preserve the previous valid report',
    () async {
      await cache.request(1, 'wallet', () async => Response('120', 200));
      now = now.add(const Duration(hours: 1));
      for (final bad in <Future<Response> Function()>[
        () async => Response('<html>', 200),
        () async => throw TimeoutException('timeout'),
        () async => throw ClientException('offline'),
      ]) {
        expect((await cache.request(1, 'wallet', bad)).body, '120');
        expect(cache.notice.value, contains('Wallet'));
      }
      expect(
        (await cache.request(
          1,
          'wallet',
          () async => Response('321', 200),
        )).body,
        '321',
      );
      expect(cache.notice.value, isNull);
    },
  );

  Esi apiFor(EveCache store) => Esi(
    MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/skills')) {
        return Response('{"total_sp":81420,"skills":[]}', 200);
      }
      if (path.endsWith('/skillqueue')) {
        return Response(
          '[{"skill_id":13,"finished_level":3,"queue_position":0}]',
          200,
        );
      }
      if (path.endsWith('/wallet')) return Response('492.12', 200);
      return Response('', 503);
    }),
    cache: store,
  );

  test('cold startup publishes a preview before SSO, offline recovery does not publish alerts, rejection purges private data', () async {
    final first = CharacterRoster(
      FakeSso.saved()..wallets.add(1),
      apiFor(cache),
    );
    await first.load();
    expect(first.points, 81420);
    await first.training;
    await first.summaries[1]!.details;
    first.dispose();
    final raw = db.values
        .map((m) => utf8.decode(m['data'] as Uint8List))
        .join();
    expect(raw, isNot(contains('temporary')));
    expect(raw, isNot(contains('token1')));
    final auth = OfflineSso()..gate = Completer<void>();
    final restarted = CharacterRoster(auth, apiFor(EveCache(clock: () => now)));
    addTearDown(restarted.dispose);
    final preview = Completer<void>();
    restarted.addListener(() {
      if (restarted.busy && restarted.points == 81420 && !preview.isCompleted) {
        preview.complete();
      }
    });
    final done = restarted.load();
    await preview.future.timeout(const Duration(seconds: 3));
    auth.gate!.complete();
    await done;
    expect(restarted.points, 81420);
    expect((await restarted.training)!.single.id, 13);
    final offline = await restarted.walletSession(restarted.active!);
    expect(offline.access, isEmpty);
    expect(await restarted.esi.walletBalance(offline), 492.12);
    expect(restarted.esi.cache!.notice.value, contains('Offline'));
    expect((await queueBatch(restarted))['queues'], isEmpty);
    auth.revoked = true;
    await restarted.refreshHome();
    expect(restarted.points, isNull);
    expect(restarted.hasWallet(restarted.active!), isFalse);
    expect(db.keys.where((id) => id.$1 == 1), isEmpty);
  });

  testWidgets(
    'cache management clears only downloads and leaves characters, plans and fittings intact',
    (tester) async {
      final sso = FakeSso.saved();
      final roster = CharacterRoster(sso, apiFor(cache));
      await roster.load();
      await roster.training;
      const plans = PlanStore(1);
      await plans.save({
        'Mining': {11: 2},
      });
      const local = FitStore(1);
      await local.save([ImportedFit.parse('[Heron, Exploration]')]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ListView(children: [CacheSettings(roster)])),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('saved across all pilots'), findsOneWidget);
      await tester.tap(find.text('Clear cache'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear cache').last);
      await tester.pumpAndSettle();
      expect(db, isEmpty);
      expect(find.text('Cache cleared.'), findsOneWidget);
      expect((await plans.load())['Mining'], {11: 2});
      expect((await local.load()).single.name, 'Exploration');
      final restored = CharacterRoster(sso, apiFor(cache));
      await restored.load(queuesOnly: true);
      expect(restored.active?.id, 1);
      restored.dispose();
      roster.dispose();
    },
  );
}
