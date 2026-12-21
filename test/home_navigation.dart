import 'package:eve_capsuleer/character_navigation.dart';
import 'package:eve_capsuleer/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

extension HomeNavigation on WidgetTester {
  Future<void> showPilotMenu(CharacterRoster roster, String label) async {
    await pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(),
          drawer: PilotDrawer(roster, roster.active!, null),
        ),
      ),
    );
    await tap(find.byIcon(Icons.menu));
    await pumpAndSettle();
    await scrollUntilVisible(find.text(label), 220);
    await pumpAndSettle();
  }

  Future<void> openPilotTool(String pilot, String label) async {
    await tap(find.text(pilot));
    await pumpAndSettle();
    await tap(find.text(label));
    await pumpAndSettle();
  }

  Future<void> openDemoSkills() async {
    await tap(find.text('Demo Capsuleer'));
    await pumpAndSettle();
  }

  Future<void> openHomeDestination(String label) async {
    await tap(find.byIcon(Icons.menu));
    await pumpAndSettle();
    final item = find.descendant(
      of: find.byType(Drawer),
      matching: find.text(label),
    );
    await ensureVisible(item);
    await pumpAndSettle();
    await tap(item);
    await pumpAndSettle();
  }
}
