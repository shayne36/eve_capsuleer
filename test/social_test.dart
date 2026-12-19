import 'dart:convert';

import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart' show MoreScreen;
import 'package:eve_capsuleer/social_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'characters_test.dart' show FakeEsi, FakeSso;

class SocialEsi extends FakeEsi {
  final requests = <Request>[];
  int secondPage = 200, labels = 200, agent = 200, standingsStatus = 200;
  bool empty = false;
  static const names = {
    1: 'North Star',
    2: 'Alpha Corp',
    3: 'South Alliance',
    4: 'Example Faction',
    5: 'Mission Group',
    6: 'Test Agent',
    7: 'Test Station',
  };
  late final api = Esi(
    MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      Response reply(Object body, {int status = 200, int? pages}) =>
          Response.bytes(
            utf8.encode(jsonEncode(body)),
            status,
            headers: {if (pages != null) 'X-Pages': pages.toString()},
          );
      switch (path) {
        case '/characters/1/contacts':
          if (empty) return reply([]);
          if (request.url.queryParameters['page'] == '1') {
            return reply([
              {
                'contact_id': 1,
                'contact_type': 'character',
                'standing': 5,
                'label_ids': [9000000000],
                'is_watched': true,
              },
              {'contact_id': 2, 'contact_type': 'corporation', 'standing': 0},
            ], pages: 2);
          }
          return reply([
            {
              'contact_id': 3,
              'contact_type': 'alliance',
              'standing': -10,
              'is_blocked': true,
            },
          ], status: secondPage);
        case '/characters/1/contacts/labels':
          return reply([
            {'label_id': 9000000000, 'label_name': 'Élite'},
          ], status: labels);
        case '/characters/1/standings':
          return reply(
            empty
                ? []
                : [
                    {'from_id': 4, 'from_type': 'faction', 'standing': -1.234},
                    {'from_id': 5, 'from_type': 'npc_corp', 'standing': 1.78},
                    {'from_id': 6, 'from_type': 'agent', 'standing': 5.4},
                  ],
            status: standingsStatus,
          );
        case '/universe/names':
          return reply([
            for (final id in jsonDecode(request.body) as List)
              {'id': id, 'name': names[id]},
          ]);
        case '/tranquility/latest/npcCharacters/6.json':
          return reply({
            'name': {'en': 'Test Agent'},
            'agent': {'level': 4, 'divisionID': 24, 'isLocator': true},
            'corporationID': 5,
            'locationID': 7,
          }, status: agent);
        case '/tranquility/latest/npcCorporationDivisions/24.json':
          return reply({
            'name': {'en': 'Security'},
          });
        default:
          throw StateError('Unexpected path $path');
      }
    }),
  );

  @override
  Future<SocialReport> contacts(Session session) => api.contacts(session);
  @override
  Future<SocialReport> standings(Session session) => api.standings(session);
  @override
  Future<AgentInfo> agentInfo(int id) => api.agentInfo(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSso sso;
  late SocialEsi esi;
  late CharacterRoster roster;
  setUp(() async {
    sso = FakeSso.saved([1, 2])
      ..pilotGrants[1] = {...PilotAccess.social, PilotAccess.mail};
    esi = SocialEsi();
    roster = CharacterRoster(sso, esi);
    await roster.load();
  });
  tearDown(() => roster.dispose());

  test(
    'contacts page completely, preserve unknown flags and support filters',
    () async {
      final data = await roster.social(roster.active!, PilotAccess.contacts);
      expect(
        esi.requests
            .where((r) => r.url.path.endsWith('/contacts'))
            .map((r) => r.url.queryParameters['page']),
        ['1', '2'],
      );
      expect(data.rows, hasLength(3));
      expect(data.rows[1].blocked, isNull);
      expect(data.rows[1].score, '0.00');
      expect(data.filter(sort: SocialSort.name).first.id, 2);
      expect(data.filter(sort: SocialSort.low).first.id, 3);
      expect(data.filter(sort: SocialSort.high).first.id, 1);
      for (final category in ['watched', 9000000000, SocialKind.character]) {
        expect(
          data.filter(sort: SocialSort.name, category: category).single.id,
          1,
        );
      }
      expect(
        data.filter(sort: SocialSort.name, category: 'blocked').single.id,
        3,
      );
      expect(
        data.filter(sort: SocialSort.name, search: ' élite ').single.score,
        '+5.00',
      );
      expect(
        esi.requests
            .where((r) => r.url.path.startsWith('/characters/'))
            .every((r) => r.method == 'GET'),
        isTrue,
      );
    },
  );

  test('missing labels keep contacts but a failed contacts page never returns a partial list', () async {
    esi.labels = 503;
    final data = await esi.contacts(sso.issue(1));
    expect(data.labelsFailed, isTrue);
    expect(data.label(data.rows.first.labels.single), 'Label #9000000000');
    esi.secondPage = 503;
    await expectLater(esi.contacts(sso.issue(1)), throwsStateError);
    esi.secondPage = 403;
    await expectLater(
      esi.contacts(sso.issue(1)),
      throwsA(isA<SignInFailure>()),
    );
  });

  test(
    'only the active pilot can read their social data and grants are preserved',
    () async {
      final one = roster.active!;
      await roster.select(2);
      await expectLater(
        roster.social(one, PilotAccess.contacts),
        throwsA(isA<SignInFailure>()),
      );
      await expectLater(
        esi.standings(sso.issue(2)),
        throwsA(isA<SignInFailure>()),
      );
      expect(esi.requests, isEmpty);
      await roster.select(1);
      await roster.connectSocial(one);
      expect(
        sso.pilotGrants[1],
        containsAll([...PilotAccess.social, PilotAccess.mail]),
      );
    },
  );

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: MoreScreen(roster))),
    );
    await tap(tester, 'Social');
  }

  testWidgets(
    'search and label filter contacts and pilot switching clears rows',
    (tester) async {
      await open(tester);
      expect(find.text('South Alliance'), findsOneWidget);
      expect(find.text('Character · Watched · Élite'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'south');
      await tester.pumpAndSettle();
      expect(find.text('North Star'), findsNothing);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      await tap(tester, 'All contacts');
      await tap(tester, 'Label · Élite');
      expect(find.text('South Alliance'), findsNothing);
      expect(find.text('North Star'), findsOneWidget);
      await roster.select(2);
      await tester.pumpAndSettle();
      expect(find.text('North Star'), findsNothing);
      expect(find.text('The active pilot changed.'), findsOneWidget);
    },
  );

  testWidgets(
    'standings and agents share one request and details are lazy and public',
    (tester) async {
      await open(tester);
      await tap(tester, 'Standings');
      expect(find.text('-1.23'), findsOneWidget);
      expect(find.text('NPC corporation'), findsOneWidget);
      await tap(tester, 'Agents');
      expect(find.text('Test Agent'), findsOneWidget);
      expect(find.text('Example Faction'), findsNothing);
      expect(
        esi.requests.where((r) => r.url.path.endsWith('/standings')),
        hasLength(1),
      );
      expect(
        esi.requests.where((r) => r.url.host == 'sde.evetech.net'),
        isEmpty,
      );
      esi.agent = 503;
      await tap(tester, 'Test Agent');
      expect(find.text('Agent details unavailable.'), findsOneWidget);
      esi.agent = 200;
      await tap(tester, 'Retry');
      expect(find.text('Level 4 · Security · Locator agent'), findsOneWidget);
      expect(find.text('Test Station'), findsOneWidget);
      expect(find.text('Mission Group'), findsOneWidget);
      expect(
        esi.requests
            .where((r) => !r.url.path.startsWith('/characters/'))
            .every((r) => !r.headers.containsKey('Authorization')),
        isTrue,
      );
      await tap(tester, 'Test Agent');
      await tap(tester, 'Test Agent');
      expect(
        esi.requests.where((r) => r.url.path.contains('npcCharacters')),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'failed refresh keeps previous data and denial clears only the affected tab',
    (tester) async {
      await open(tester);
      esi.secondPage = 503;
      await tester.tap(find.byTooltip('Refresh contacts'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Refresh failed'), findsOneWidget);
      expect(find.text('South Alliance'), findsOneWidget);
      esi.secondPage = 403;
      await tap(tester, 'Retry');
      expect(find.text('South Alliance'), findsNothing);
      expect(find.text('Authorize with EVE'), findsOneWidget);
      await tap(tester, 'Standings');
      expect(find.text('Example Faction'), findsOneWidget);
      await tap(tester, 'Contacts');
      esi.secondPage = 200;
      await tap(tester, 'Authorize with EVE');
      expect(find.text('North Star'), findsOneWidget);
    },
  );

  testWidgets('empty reports are distinct from failed requests', (
    tester,
  ) async {
    esi.empty = true;
    await open(tester);
    expect(find.text('No personal contacts.'), findsOneWidget);
    esi.standingsStatus = 503;
    await tap(tester, 'Standings');
    expect(find.text('Could not load NPC standings.'), findsOneWidget);
    esi.standingsStatus = 200;
    await tap(tester, 'Retry');
    expect(find.text('No NPC standings.'), findsOneWidget);
    await tap(tester, 'Agents');
    expect(find.text('No agents in this pilot’s standings.'), findsOneWidget);
  });

  testWidgets(
    'a pilot without either grant sees both permission names before connecting',
    (tester) async {
      await roster.select(2);
      await open(tester);
      for (final access in PilotAccess.social) {
        expect(find.text(access.scope), findsOneWidget);
      }
      expect(esi.requests, isEmpty);
    },
  );
}
