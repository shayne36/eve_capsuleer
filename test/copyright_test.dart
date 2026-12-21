import 'dart:io';

import 'package:eve_capsuleer/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Fenris Creations notice matches README and is readable without sign-in',
    (tester) async {
      expect(File('README.md').readAsStringSync(), contains(fenrisNotice));
      FlutterSecureStorage.setMockInitialValues({});
      await tester.pumpWidget(const EveCapsuleer());
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      final entry = find.text('Copyright and trademarks');
      await tester.scrollUntilVisible(entry, 250);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text(fenrisNotice), findsOneWidget);
    },
  );
}
