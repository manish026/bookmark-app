import 'dart:async';

import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:features_auth/features_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _SlowRepo extends FakeAuthRepository {
  final completer = Completer<Result<AuthUser>>();
  @override
  Future<Result<AuthUser>> signInWithGoogle() => completer.future;
}

Widget _app(FakeAuthRepository repo, {ThemeMode mode = ThemeMode.light}) =>
    ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        themeMode: mode,
        home: const AuthGate(child: Text('HOME')),
      ),
    );

final _button = find.widgetWithText(FilledButton, 'Continue with Google');

void main() {
  late FakeAuthRepository repo;
  tearDown(() => repo.dispose());

  testWidgets('unknown shows splash progress only', (t) async {
    repo = FakeAuthRepository(initialState: const AuthUnknown());
    await t.pumpWidget(_app(repo));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
    expect(_button, findsNothing);
  });

  testWidgets('signed out shows sign-in screen', (t) async {
    repo = FakeAuthRepository();
    await t.pumpWidget(_app(repo));
    await t.pump();
    expect(
      find.text('One inbox for everything you want to read later'),
      findsOneWidget,
    );
    expect(_button, findsOneWidget);
    expect(t.widget<FilledButton>(_button).onPressed, isNotNull);
    expect(find.text('HOME'), findsNothing);
  });

  testWidgets('signed in shows child', (t) async {
    repo = FakeAuthRepository(
      initialState: const SignedIn(FakeAuthRepository.defaultUser),
    );
    await t.pumpWidget(_app(repo));
    await t.pump();
    expect(find.text('HOME'), findsOneWidget);
    expect(_button, findsNothing);
  });

  testWidgets('dark theme renders', (t) async {
    repo = FakeAuthRepository();
    await t.pumpWidget(_app(repo, mode: ThemeMode.dark));
    await t.pump();
    expect(_button, findsOneWidget);
  });

  testWidgets('content is constrained to 420 wide', (t) async {
    repo = FakeAuthRepository();
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(repo));
    await t.pump();
    expect(t.getSize(_button).width, lessThanOrEqualTo(420));
  });

  testWidgets('loading disables button and shows progress', (t) async {
    final slow = _SlowRepo();
    repo = slow;
    await t.pumpWidget(_app(repo));
    await t.pump();
    await t.tap(_button);
    await t.pump();
    expect(t.widget<FilledButton>(_button).onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    slow.completer.complete(const Ok(FakeAuthRepository.defaultUser));
    await t.pump();
  });

  testWidgets('cancelled leaves no error and re-enables', (t) async {
    repo = FakeAuthRepository()..signInResult = const Err(Cancelled());
    await t.pumpWidget(_app(repo));
    await t.pump();
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('connection'), findsNothing);
    expect(t.widget<FilledButton>(_button).onPressed, isNotNull);
    expect(repo.signInCalls, 1);
  });

  testWidgets('offline shows inline error with semantics', (t) async {
    final handle = t.ensureSemantics();
    repo = FakeAuthRepository()..signInResult = const Err(Offline());
    await t.pumpWidget(_app(repo));
    await t.pump();
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.text('No internet connection'), findsOneWidget);
    expect(find.bySemanticsLabel('No internet connection'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
    handle.dispose();
  });

  testWidgets('success flips the gate to the child', (t) async {
    repo = FakeAuthRepository();
    await t.pumpWidget(_app(repo));
    await t.pump();
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(_button, findsNothing);
  });

  testWidgets('external sign-out returns to sign-in', (t) async {
    repo = FakeAuthRepository(
      initialState: const SignedIn(FakeAuthRepository.defaultUser),
    );
    await t.pumpWidget(_app(repo));
    await t.pump();
    repo.emit(const SignedOut());
    await t.pump();
    expect(_button, findsOneWidget);
    expect(find.text('HOME'), findsNothing);
  });
}
