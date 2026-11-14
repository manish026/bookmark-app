import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  late PendingWritesRepository repo;
  late InMemoryUnsyncedAccountsStore marked;

  setUp(() {
    repo = PendingWritesRepository(uid: 'a');
    marked = InMemoryUnsyncedAccountsStore();
  });

  SettleSignedInAccount make() =>
      SettleSignedInAccount(repository: repo, unsynced: repo, accounts: marked);

  test(
    'a marked account is unmarked once its writes reached the server',
    () async {
      marked.uids.addAll({'a', 'b'});

      final r = await make()('a');

      expect(r.isOk, isTrue);
      expect(marked.uids, {'b'});
    },
  );

  test('stays marked while its writes cannot be confirmed', () async {
    marked.uids.add('a');
    repo.offline = true;
    await repo.upsert(bookmark('https://unsent.com/'));

    final r = await make()('a');

    expect(r.failureOrNull, isA<Offline>());
    expect(marked.uids, {'a'});

    repo.offline = false;
    expect((await make()('a')).isOk, isTrue);
    expect(marked.uids, isEmpty);
  });

  test('a refusal still means the server answered: unmarked', () async {
    marked.uids.add('a');
    final bad = bookmark('https://bad.com/');
    repo.rejectLater[bad.id] = const PermissionDenied('rules');
    await repo.upsert(bad);

    expect((await make()('a')).isOk, isTrue);
    expect(marked.uids, isEmpty);
  });

  test('an unmarked account is not waited for', () async {
    expect((await make()('a')).isOk, isTrue);
    expect(repo.waitTimeouts, isEmpty);
  });

  test('replays deletes a cleared cache dropped, so the bookmark does not '
      'come back from the server', () async {
    final b = bookmark('https://gone.com/');
    await repo.upsert(b);
    repo.offline = true;
    await repo.delete(b.id);
    repo.clearLocalCache();
    expect(repo.snapshot.single.id, b.id, reason: 'the server still has it');
    expect(await repo.deletes.idsFor('a'), {b.id});

    repo.offline = false;
    final r = await make()('a');

    expect(r.isOk, isTrue);
    expect(repo.snapshot, isEmpty);
    expect(await repo.deletes.idsFor('a'), isEmpty);
  });
}
