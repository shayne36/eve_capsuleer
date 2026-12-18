import 'package:eve_capsuleer/characters.dart';
import 'package:eve_capsuleer/eve_sso.dart';
import 'package:eve_capsuleer/main.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'characters_test.dart' show FakeSso, FakeEsi;

void main() {
  testWidgets('Demo, five tabs and configured EVE login button', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const EveCapsuleer());
    await tester.pumpAndSettle();
    expect(find.text('Demo Capsuleer'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage Characters'));
    await tester.pumpAndSettle();
    expect(find.textContaining('EVE_CLIENT_ID'), findsNothing);
    expect(tester.widget<TextButton>(find.byType(TextButton)).enabled, isTrue);
  });

  testWidgets('Missing client ID shows setup instructions', (tester) async {
    final client = http.Client();
    addTearDown(client.close);
    final roster = CharacterRoster(EveSso(client, clientId: ''), Esi(client));
    addTearDown(roster.dispose);
    await tester.pumpWidget(MaterialApp(home: MainScreen(characters: roster)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage Characters'));
    await tester.pumpAndSettle();
    expect(find.textContaining('EVE_CLIENT_ID'), findsOneWidget);
    expect(
      find.textContaining('eveauth-capsuleer://sso/callback'),
      findsOneWidget,
    );
  });

  testWidgets('Manage pilots and keep sample data separate', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final sso = FakeSso();
    final characters = CharacterRoster(sso, FakeEsi());
    await tester.pumpWidget(
      MaterialApp(home: MainScreen(characters: characters)),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('More'));
    await tap(find.text('Manage Characters'));
    await tap(find.byType(TextButton));
    sso.next = 2;
    await tap(find.byType(TextButton));
    await tap(find.text('Pilot 1'));
    expect(characters.active?.id, 1);
    await tap(find.byTooltip('Remove Pilot 2'));
    await tap(find.text('Remove'));
    expect(find.text('Pilot 2'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Home'));
    expect(find.text('Pilot 1'), findsOneWidget);
    expect(find.text('100 SP'), findsOneWidget);
    expect(find.text('4.82 Billion ISK'), findsNothing);
  });
}
