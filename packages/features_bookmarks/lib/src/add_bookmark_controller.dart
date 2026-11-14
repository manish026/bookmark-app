import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/failure_message.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

sealed class AddBookmarkState {
  const AddBookmarkState();
}

final class AddIdle extends AddBookmarkState {
  const AddIdle();
}

final class AddSaving extends AddBookmarkState {
  const AddSaving();
}

final class AddSuccess extends AddBookmarkState {
  const AddSuccess(this.bookmark);

  final Bookmark bookmark;
}

final class AddError extends AddBookmarkState {
  const AddError(this.message);

  final String message;
}

class AddBookmarkController extends Notifier<AddBookmarkState> {
  @override
  AddBookmarkState build() => const AddIdle();

  Future<void> submit(String url, SavedFrom from) async {
    if (state is AddSaving) return;
    state = const AddSaving();
    final result = await ref.read(saveBookmarkProvider)(url, from);
    if (!ref.mounted) return;
    state = result.when(
      ok: AddSuccess.new,
      err: (failure) => AddError(failureMessage(failure)),
    );
  }
}

final addBookmarkControllerProvider =
    NotifierProvider.autoDispose<AddBookmarkController, AddBookmarkState>(
      AddBookmarkController.new,
      dependencies: [saveBookmarkProvider],
    );
