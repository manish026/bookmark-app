import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SharedPreferencesUnsyncedAccountsStore', () {
    test('marks and unmarks, persisted across instances', () async {
      expect(await SharedPreferencesUnsyncedAccountsStore().load(), isEmpty);
      await SharedPreferencesUnsyncedAccountsStore().add('a');
      await SharedPreferencesUnsyncedAccountsStore().add('b');
      await SharedPreferencesUnsyncedAccountsStore().add('a');
      expect(await SharedPreferencesUnsyncedAccountsStore().load(), {'a', 'b'});
      await SharedPreferencesUnsyncedAccountsStore().remove('a');
      expect(await SharedPreferencesUnsyncedAccountsStore().load(), {'b'});
    });

    test('concurrent changes from one instance are not lost', () async {
      final store = SharedPreferencesUnsyncedAccountsStore();
      await Future.wait([for (var i = 0; i < 10; i++) store.add('u$i')]);
      expect(await store.load(), hasLength(10));
    });

    test('a corrupt value reads as empty and is replaced', () async {
      SharedPreferences.setMockInitialValues({
        SharedPreferencesUnsyncedAccountsStore.storageKey: 'not json',
      });
      final store = SharedPreferencesUnsyncedAccountsStore();
      expect(await store.load(), isEmpty);
      await store.add('a');
      expect(await store.load(), {'a'});
    });
  });

  group('SharedPreferencesPendingDeletesStore', () {
    test('keeps ids per uid, persisted across instances', () async {
      await SharedPreferencesPendingDeletesStore().add('u1', 'x');
      await SharedPreferencesPendingDeletesStore().add('u1', 'y');
      await SharedPreferencesPendingDeletesStore().add('u2', 'x');
      final store = SharedPreferencesPendingDeletesStore();
      expect(await store.idsFor('u1'), {'x', 'y'});
      expect(await store.idsFor('u2'), {'x'});
      await store.remove('u1', 'x');
      expect(await store.idsFor('u1'), {'y'});
      expect(await store.idsFor('u2'), {'x'});
      expect(await store.idsFor('nobody'), isEmpty);
    });

    test('concurrent changes from one instance are not lost', () async {
      final store = SharedPreferencesPendingDeletesStore();
      await Future.wait([for (var i = 0; i < 10; i++) store.add('u', '$i')]);
      expect(await store.idsFor('u'), hasLength(10));
    });
  });

  group('SharedPreferencesSkippedGuestLinksStore', () {
    test('replaces the remembered ids, persisted across instances', () async {
      await SharedPreferencesSkippedGuestLinksStore().save({'a', 'b'});
      expect(await SharedPreferencesSkippedGuestLinksStore().load(), {
        'a',
        'b',
      });
      await SharedPreferencesSkippedGuestLinksStore().save({'b'});
      expect(await SharedPreferencesSkippedGuestLinksStore().load(), {'b'});
    });
  });
}
