import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

Future<void> _mount(WidgetTester tester, Harness h, {bool enabled = true}) =>
    tester.pumpWidget(
      h.app(EnrichmentRunner(enabled: enabled, child: const Text('child'))),
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
  await tester.pump();
}

class _SlowFetcher extends FakeMetadataFetcher {
  final _gates = <Completer<void>>[];
  int inFlight = 0;
  int maxInFlight = 0;
  int fetchCount = 0;

  void release() {
    for (final g in _gates) {
      if (!g.isCompleted) g.complete();
    }
  }

  @override
  Future<Result<Metadata>> fetch(Uri url) async {
    fetchCount++;
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    final gate = Completer<void>();
    _gates.add(gate);
    await gate.future;
    inFlight--;
    return const Result.ok(Metadata(title: 'T'));
  }
}

void main() {
  testWidgets('renders its child', (tester) async {
    final h = Harness();
    await _mount(tester, h);
    expect(find.text('child'), findsOneWidget);
  });

  testWidgets('runs on start and enriches pending bookmarks', (tester) async {
    final h = Harness();
    await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
    h.fetcher.script(
      'https://example.com/a',
      const Result.ok(Metadata(title: 'Got it')),
    );
    await _mount(tester, h);
    await _settle(tester);
    expect(h.fetcher.calls, hasLength(1));
    expect(h.repo.snapshot.single.title, 'Got it');
    expect(
      h.repo.snapshot.single.metadataStatus,
      isNot(MetadataStatus.pending),
    );
  });

  testWidgets('runs when a pending bookmark arrives later, debounced', (
    tester,
  ) async {
    final h = Harness();
    await _mount(tester, h);
    await _settle(tester);
    expect(h.fetcher.calls, isEmpty);
    h.fetcher.fallback = const Result.ok(Metadata(title: 'T'));
    await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
    await h.repo.upsert(makeBookmark('b', status: MetadataStatus.pending));
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.fetcher.calls, isEmpty);
    await _settle(tester);
    expect(h.fetcher.calls, hasLength(2));
  });

  testWidgets('does not run when disabled', (tester) async {
    final h = Harness();
    await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
    await _mount(tester, h, enabled: false);
    await _settle(tester);
    await h.repo.upsert(makeBookmark('b', status: MetadataStatus.pending));
    await _settle(tester);
    expect(h.fetcher.calls, isEmpty);
  });

  testWidgets('ignores bookmarks that are not pending', (tester) async {
    final h = Harness();
    await _mount(tester, h);
    await _settle(tester);
    await h.repo.upsert(makeBookmark('a'));
    await _settle(tester);
    expect(h.fetcher.calls, isEmpty);
  });

  testWidgets('ignores failures and retries on later emissions', (
    tester,
  ) async {
    final h = Harness();
    h.repo.findFailure = const Offline();
    await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
    await _mount(tester, h);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(h.fetcher.calls, isEmpty);
    h.repo.findFailure = null;
    h.fetcher.fallback = const Result.ok(Metadata(title: 'T'));
    await h.repo.upsert(makeBookmark('b', status: MetadataStatus.pending));
    await _settle(tester);
    expect(h.fetcher.calls, hasLength(2));
  });

  testWidgets('never runs concurrently; coalesces into one follow-up', (
    tester,
  ) async {
    final slow = _SlowFetcher();
    final h = Harness(fetcher: slow);
    await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
    await _mount(tester, h);
    await tester.pump(const Duration(milliseconds: 600));
    expect(slow.inFlight, 1);
    // New pending arrives while the first run is still in flight.
    await h.repo.upsert(makeBookmark('b', status: MetadataStatus.pending));
    await tester.pump(const Duration(milliseconds: 600));
    expect(slow.maxInFlight, 1);
    slow.release();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    slow.release();
    await tester.pump();
    await tester.pump();
    expect(slow.maxInFlight, 1);
    expect(slow.fetchCount, greaterThanOrEqualTo(2));
  });

  testWidgets('disposing cancels a pending debounce', (tester) async {
    final h = Harness();
    await h.repo.upsert(makeBookmark('a', status: MetadataStatus.pending));
    await _mount(tester, h);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(h.fetcher.calls, isEmpty);
  });
}
