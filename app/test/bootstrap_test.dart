import 'package:bookmark_app/bootstrap.dart';
import 'package:bookmark_app/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a failing Firebase init shows a clear error screen', (
    tester,
  ) async {
    late final Object passedOptions;
    final app = await bootstrapApp(
      config: const AppConfig(),
      initializeFirebase: (options) async {
        passedOptions = options;
        throw StateError('no Firebase here');
      },
    );

    await tester.pumpWidget(app);

    expect(app, isA<BootstrapErrorApp>());
    expect(find.text('Bookmarks could not start'), findsOneWidget);
    expect(find.textContaining('no Firebase here'), findsOneWidget);
    expect(passedOptions, isNotNull);
  });

  testWidgets('a throwing keychain configurer does not stop startup', (
    tester,
  ) async {
    final groups = <String>[];
    final app = await bootstrapApp(
      config: const AppConfig(keychainGroup: 'TEAM.dev.shared'),
      initializeFirebase: (_) async {},
      configureKeychain: (group) async {
        groups.add(group);
        throw StateError('wrong team id');
      },
    );

    await tester.pumpWidget(app);

    expect(groups, ['TEAM.dev.shared']);
    // Startup went past the keychain: whatever stops this headless test is
    // the (absent) Firebase app, never the keychain failure.
    expect(app, isA<BootstrapErrorApp>());
    expect(find.textContaining('wrong team id'), findsNothing);
    expect(find.textContaining('no-app'), findsOneWidget);
  });

  testWidgets('the error screen uses the app theme in light and dark', (
    tester,
  ) async {
    await tester.pumpWidget(const BootstrapErrorApp(error: 'boom'));

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'Bookmarks');
    expect(app.themeMode, ThemeMode.system);
    expect(app.darkTheme, isNotNull);
  });
}
