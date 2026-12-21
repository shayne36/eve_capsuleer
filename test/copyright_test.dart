import 'dart:io';

import 'package:eve_capsuleer/main.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'home_navigation.dart';

void main() {
  testWidgets(
    'Fenris Creations notice matches README and is readable without sign-in',
    (tester) async {
      expect(File('README.md').readAsStringSync(), contains(fenrisNotice));
      FlutterSecureStorage.setMockInitialValues({});
      await tester.pumpWidget(const EveCapsuleer());
      await tester.pumpAndSettle();
      await tester.openHomeDestination('Copyright and trademarks');
      await tester.pumpAndSettle();
      expect(find.text(fenrisNotice), findsOneWidget);
    },
  );
}
