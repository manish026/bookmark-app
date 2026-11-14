import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  late FakeAuthRepository auth;
  late InMemoryPendingQueue queue;
  late InMemoryBookmarkRepository repo;

  setUp(() {
    auth = FakeAuthRepository(
      initialState: const SignedIn(FakeAuthRepository.defaultUser),
    );
    queue = InMemoryPendingQueue();
    repo = InMemoryBookmarkRepository();
  });

  SignOutSafely make({bool withRepo = true}) => SignOutSafely(
    auth: auth,
    queue: queue,
    repository: withRepo ? repo : null,
  );

  test('clean sign-out when nothing is unsynced', () async {
    final r = await make()(uid: 'u1');
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(auth.signOutCalls, 1);
  });

  test('works without a repository', () async {
    final r = await make(withRepo: false)(uid: 'u1');
    expect(r.valueOrNull, isA<SignedOutCleanly>());
  });

  test('drains the native inbox and warns about those entries', () async {
    queue.nativeInbox = [share('https://a.com/', uid: 'u1')];
    final r = await make()(uid: 'u1');
    expect(queue.drainCalls, 1);
    final outcome = r.valueOrNull;
    expect(outcome, isA<NeedsConfirmation>());
    expect((outcome! as NeedsConfirmation).unsyncedCount, 1);
    expect(auth.signOutCalls, 0);
  });

  test('queued entries need confirmation, counting only this uid', () async {
    await queue.enqueue(share('https://a.com/', uid: 'u1'));
    await queue.enqueue(share('https://b.com/', uid: 'u1'));
    await queue.enqueue(share('https://c.com/', uid: 'u2'));
    final r = await make()(uid: 'u1');
    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 2);
    expect(auth.signOutCalls, 0);
  });

  test('force signs out despite leftovers and keeps them queued', () async {
    await queue.enqueue(share('https://a.com/', uid: 'u1'));
    final r = await make()(uid: 'u1', force: true);
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(auth.signOutCalls, 1);
    expect(await queue.countFor('u1'), 1);
  });

  test('failed write flush (offline) needs confirmation', () async {
    repo.waitForPendingWritesFailure = const Offline();
    final r = await make()(uid: 'u1');
    final outcome = r.valueOrNull! as NeedsConfirmation;
    expect(outcome.unsyncedCount, greaterThanOrEqualTo(1));
    expect(auth.signOutCalls, 0);
  });

  test('failed write flush with force signs out', () async {
    repo.waitForPendingWritesFailure = const Offline();
    final r = await make()(uid: 'u1', force: true);
    expect(r.valueOrNull, isA<SignedOutCleanly>());
  });

  test('auth failure is returned', () async {
    auth.signOutResult = const Err(Unknown('boom'));
    final r = await make()(uid: 'u1');
    expect(r.failureOrNull, const Unknown('boom'));
  });
}
