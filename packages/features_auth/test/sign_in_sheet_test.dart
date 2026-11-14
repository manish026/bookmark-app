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

class _Opener extends StatelessWidget {
  const _Opener(this.onResult);
  final void Function(bool) onResult;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () async => onResult(await showSignInSheet(context)),
        child: const Text('open'),
      ),
    ),
  );
}

final _button = find.widgetWithText(FilledButton, 'Continue with Google');

void main() {
  late FakeAuthRepository repo;
  bool? result;

  Future<void> openSheet(WidgetTester t, FakeAuthRepository r) async {
    repo = r;
    result = null;
    await t.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: _Opener((v) => result = v),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  tearDown(() => repo.dispose());

  testWidgets('shows the value proposition and actions', (t) async {
    await openSheet(t, FakeAuthRepository());
    expect(find.text('Your links on every device'), findsOneWidget);
    expect(find.text('Never lose a save'), findsOneWidget);
    expect(find.text('Free, one tap'), findsOneWidget);
    expect(_button, findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('Not now closes with false', (t) async {
    await openSheet(t, FakeAuthRepository());
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.byType(SignInSheet), findsNothing);
    expect(result, isFalse);
    expect(repo.signInCalls, 0);
  });

  testWidgets('success closes with true', (t) async {
    await openSheet(t, FakeAuthRepository());
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.byType(SignInSheet), findsNothing);
    expect(result, isTrue);
    expect(repo.signInCalls, 1);
  });

  testWidgets('loading disables the button and shows progress', (t) async {
    final slow = _SlowRepo();
    await openSheet(t, slow);
    await t.tap(_button);
    await t.pump();
    expect(t.widget<FilledButton>(_button).onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    slow.completer.complete(const Err(Cancelled()));
    await t.pumpAndSettle();
  });

  testWidgets('cancelled stays open without an error', (t) async {
    await openSheet(
      t,
      FakeAuthRepository()..signInResult = const Err(Cancelled()),
    );
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.byType(SignInSheet), findsOneWidget);
    expect(find.textContaining('connection'), findsNothing);
    expect(t.widget<FilledButton>(_button).onPressed, isNotNull);
    expect(result, isNull);
  });

  testWidgets('error shows an inline message with semantics', (t) async {
    final handle = t.ensureSemantics();
    await openSheet(
      t,
      FakeAuthRepository()..signInResult = const Err(Offline()),
    );
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.text('No internet connection'), findsOneWidget);
    expect(find.bySemanticsLabel('No internet connection'), findsOneWidget);
    expect(find.byType(SignInSheet), findsOneWidget);
    handle.dispose();
  });

  testWidgets('closes with true when auth becomes signed in elsewhere', (
    t,
  ) async {
    await openSheet(t, FakeAuthRepository());
    repo.emit(const SignedIn(FakeAuthRepository.defaultUser));
    await t.pumpAndSettle();
    expect(find.byType(SignInSheet), findsNothing);
    expect(result, isTrue);
  });
}
