// Needs firebase_auth as a dev dependency of bookmarks_data (it is already
// resolved in the workspace through the auth package).
// ignore_for_file: depend_on_referenced_packages
//
// Runs against the Firebase emulators with the real security rules:
//
//   firebase emulators:start --only auth,firestore
//   cd packages/bookmarks_data
//   flutter test integration_test/firestore_emulator_test.dart -d macos
//
// Override the hosts with --dart-define=EMULATOR_HOST=10.0.2.2 if needed.

import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _host = String.fromEnvironment(
  'EMULATOR_HOST',
  defaultValue: 'localhost',
);
const _firestorePort = 8080;
const _authPort = 9099;

Bookmark _bookmark(String id, DateTime createdAt) => Bookmark(
  id: id,
  url: 'https://example.com/$id',
  normalizedUrl: 'https://example.com/$id',
  source: BookmarkSource.web,
  metadataStatus: MetadataStatus.pending,
  status: BookmarkStatus.unread,
  createdAt: createdAt,
  updatedAt: createdAt,
  savedFrom: SavedFrom.add,
);

Future<String> _signUp(String email) async {
  final auth = FirebaseAuth.instance;
  final cred = await auth.createUserWithEmailAndPassword(
    email: email,
    password: 'password-123',
  );
  return cred.user!.uid;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late FirebaseFirestore firestore;
  late String uid;
  late FirestoreBookmarkRepository repo;
  final stamp = DateTime.now().microsecondsSinceEpoch;

  setUpAll(() async {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'fake-api-key',
        appId: '1:1:web:1',
        messagingSenderId: '1',
        projectId: 'demo-bookmark',
      ),
    );
    await FirebaseAuth.instance.useAuthEmulator(_host, _authPort);
    firestore = FirebaseFirestore.instance;
    FirestoreBootstrap.configure(
      firestore,
      emulatorHost: _host,
      emulatorPort: _firestorePort,
    );
    uid = await _signUp('owner-$stamp@example.com');
    repo = FirestoreBookmarkRepository(firestore, uid);
  });

  tearDownAll(() async {
    await FirebaseAuth.instance.signOut();
  });

  tearDown(() async {
    final page = await repo.fetchPage(limit: 100);
    for (final b in page.valueOrNull?.items ?? const <Bookmark>[]) {
      await repo.delete(b.id);
    }
  });

  testWidgets('upsert, list newest first, dedupe keeps createdAt', (_) async {
    final t = DateTime.utc(2026, 11, 14, 10);
    expect((await repo.upsert(_bookmark('old', t))).isOk, isTrue);
    expect(
      (await repo.upsert(_bookmark('new', t.add(const Duration(hours: 1)))))
          .isOk,
      isTrue,
    );
    await repo.upsert(_bookmark('old', t.add(const Duration(days: 1))));

    final page = (await repo.fetchPage()).valueOrNull!;
    expect(page.items.map((b) => b.id), ['new', 'old']);
    expect(page.items.last.createdAt, t);
    expect(page.items.last.updatedAt.isAfter(t), isTrue);
  });

  testWidgets('applyMetadata fills null fields only', (_) async {
    final t = DateTime.utc(2026, 11, 14, 10);
    await repo.upsert(_bookmark('m', t));
    await repo.applyMetadata(
      id: 'm',
      patch: const MetadataPatch(
        status: MetadataStatus.partial,
        attempts: 1,
        title: 'First',
      ),
    );
    await repo.applyMetadata(
      id: 'm',
      patch: const MetadataPatch(
        status: MetadataStatus.complete,
        attempts: 2,
        title: 'Second',
        siteName: 'Site',
      ),
    );
    final b = (await repo.fetchPage()).valueOrNull!.items.single;
    expect(b.title, 'First');
    expect(b.siteName, 'Site');
    expect(b.metadataStatus, MetadataStatus.complete);
    expect(b.metadataAttempts, 2);
  });

  testWidgets('delete, restore and pending-write flush', (_) async {
    final b = _bookmark('r', DateTime.utc(2026, 11, 14, 10));
    await repo.upsert(b);
    expect((await repo.delete('r')).isOk, isTrue);
    expect((await repo.delete('r')).isOk, isTrue);
    expect((await repo.restore(b)).isOk, isTrue);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    expect((await repo.fetchPage()).valueOrNull!.items.single, b);
  });

  testWidgets('watchBookmarks emits a local write', (_) async {
    final stream = repo.watchBookmarks();
    final expectation = expectLater(
      stream,
      emitsThrough(predicate<List<Bookmark>>((l) => l.any((b) => b.id == 'w'))),
    );
    await repo.upsert(_bookmark('w', DateTime.utc(2026, 11, 14, 10)));
    await expectation;
  });

  testWidgets('security rules: another user is denied', (_) async {
    await repo.upsert(_bookmark('mine', DateTime.utc(2026, 11, 14, 10)));
    final intruder = FirestoreBookmarkRepository(firestore, 'someone-else');
    final read = await intruder.fetchPage();
    expect(read.failureOrNull, isA<PermissionDenied>());
    final write = await intruder.upsert(
      _bookmark('x', DateTime.utc(2026, 11, 14, 10)),
    );
    expect(write.failureOrNull, isA<PermissionDenied>());
  });
}
