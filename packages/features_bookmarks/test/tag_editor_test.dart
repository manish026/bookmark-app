import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

final _field = find.byKey(const ValueKey('tag-field'));

Finder _chip(String tag) => find.byKey(ValueKey('tag-chip:$tag'));

Finder _suggestion(String tag) => find.byKey(ValueKey('tag-suggestion:$tag'));

List<String> _tagsOf(Harness h, String id) =>
    h.repo.snapshot.firstWhere((b) => b.id == id).tags;

Future<Harness> _open(
  WidgetTester tester, {
  List<String> tags = const [],
  List<String> otherTags = const ['reading', 'dart', 'later'],
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = Harness(
    promptState: const SignInPromptState(dismissedForever: true),
  );
  await h.repo.upsert(makeBookmark('a', title: 'Editing', tags: tags));
  await h.repo.upsert(
    makeBookmark(
      'b',
      title: 'Other',
      tags: otherTags,
      createdAt: epoch.subtract(const Duration(hours: 1)),
    ),
  );
  await h.pump(tester, const BookmarkListScreen());
  await tester.pumpAndSettle();
  final card = find.ancestor(
    of: find.text('Editing'),
    matching: find.byType(BookmarkCard),
  );
  await tester.tap(
    find.descendant(of: card, matching: find.byTooltip('Link options')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit tags'));
  await tester.pumpAndSettle();
  expect(find.byType(TagEditorSheet), findsOneWidget);
  return h;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.pump();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

Future<void> _done(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Done'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the title, current tags and a focused field', (
    tester,
  ) async {
    await _open(tester, tags: ['news', 'ai']);
    expect(
      find.descendant(
        of: find.byType(TagEditorSheet),
        matching: find.text('Tags'),
      ),
      findsOneWidget,
    );
    expect(_chip('news'), findsOneWidget);
    expect(_chip('ai'), findsOneWidget);
    expect(find.text('2/20'), findsOneWidget);
    final editable = tester.widget<EditableText>(
      find.descendant(of: _field, matching: find.byType(EditableText)),
    );
    expect(editable.focusNode.hasFocus, isTrue);
  });

  testWidgets('Enter adds a normalised tag and Done saves it', (tester) async {
    final h = await _open(tester);
    await _type(tester, '  #Machine   Learning ');
    await _submit(tester);
    expect(_chip('machine learning'), findsOneWidget);
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
    await _done(tester);
    expect(find.byType(TagEditorSheet), findsNothing);
    expect(_tagsOf(h, 'a'), ['machine learning']);
  });

  testWidgets('a comma adds the text before it', (tester) async {
    await _open(tester);
    await _type(tester, 'one, two,');
    expect(_chip('one'), findsOneWidget);
    expect(_chip('two'), findsOneWidget);
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
  });

  testWidgets('the Add button adds the typed tag', (tester) async {
    await _open(tester);
    await _type(tester, 'button');
    await tester.tap(
      find.descendant(
        of: find.byType(TagEditorSheet),
        matching: find.widgetWithText(OutlinedButton, 'Add'),
      ),
    );
    await tester.pump();
    expect(_chip('button'), findsOneWidget);
  });

  testWidgets('duplicates are ignored', (tester) async {
    await _open(tester, tags: ['dup']);
    await _type(tester, 'DUP');
    await _submit(tester);
    expect(_chip('dup'), findsOneWidget);
    expect(find.text('1/20'), findsOneWidget);
  });

  testWidgets('a tag over 40 characters shows the limits and is not added', (
    tester,
  ) async {
    final h = await _open(tester);
    await _type(tester, 'x' * 41);
    await _submit(tester);
    expect(find.text(tagLimitMessage), findsOneWidget);
    expect(tagLimitMessage, 'Tags can be up to 40 characters, 20 per link');
    expect(find.text('0/20'), findsOneWidget);
    // Done refuses while the field holds an invalid tag.
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.byType(TagEditorSheet), findsOneWidget);
    expect(_tagsOf(h, 'a'), isEmpty);
    // Fixing the text clears the error.
    await _type(tester, 'x' * 40);
    await _submit(tester);
    expect(find.text(tagLimitMessage), findsNothing);
    expect(_chip('x' * 40), findsOneWidget);
  });

  testWidgets('a 21st tag is refused with the limits message', (tester) async {
    final h = await _open(
      tester,
      tags: [for (var i = 0; i < 20; i++) 't$i'],
      otherTags: const [],
    );
    expect(find.text('20/20'), findsOneWidget);
    await _type(tester, 'one more');
    await _submit(tester);
    expect(find.text(tagLimitMessage), findsOneWidget);
    expect(_chip('one more'), findsNothing);
    await tester.tap(find.byTooltip('Remove t0'));
    await tester.pump();
    await _type(tester, 'one more');
    await _submit(tester);
    expect(_chip('one more'), findsOneWidget);
    await _done(tester);
    expect(_tagsOf(h, 'a'), hasLength(20));
    expect(_tagsOf(h, 'a').last, 'one more');
  });

  testWidgets('removing chips and saving clears tags', (tester) async {
    final h = await _open(tester, tags: ['gone']);
    await tester.tap(find.byTooltip('Remove gone'));
    await tester.pump();
    expect(_chip('gone'), findsNothing);
    await _done(tester);
    expect(_tagsOf(h, 'a'), isEmpty);
  });

  testWidgets('suggests existing tags not on this link; a tap adds one', (
    tester,
  ) async {
    final h = await _open(tester, tags: ['dart']);
    expect(_suggestion('reading'), findsOneWidget);
    expect(_suggestion('later'), findsOneWidget);
    expect(_suggestion('dart'), findsNothing);
    await tester.tap(_suggestion('reading'));
    await tester.pump();
    expect(_chip('reading'), findsOneWidget);
    expect(_suggestion('reading'), findsNothing);
    await _done(tester);
    expect(_tagsOf(h, 'a'), ['dart', 'reading']);
  });

  testWidgets('a pending typed tag is added on Done', (tester) async {
    final h = await _open(tester);
    await _type(tester, 'typed');
    await _done(tester);
    expect(_tagsOf(h, 'a'), ['typed']);
  });

  testWidgets('a failed save keeps the sheet and shows the failure', (
    tester,
  ) async {
    final h = await _open(tester);
    h.repo.setFailure = const Offline();
    await _type(tester, 'x');
    await _done(tester);
    expect(find.byType(TagEditorSheet), findsOneWidget);
    expect(find.text(failureMessage(const Offline())), findsOneWidget);
  });

  test('InvalidInput is explained with the tag limits', () {
    expect(tagFailureMessage(const InvalidInput()), tagLimitMessage);
    expect(tagFailureMessage(const Offline()), failureMessage(const Offline()));
  });

  testWidgets('saved tags appear on the card', (tester) async {
    await _open(tester);
    await _type(tester, 'fresh');
    await _done(tester);
    expect(find.text('#fresh'), findsOneWidget);
  });
}
