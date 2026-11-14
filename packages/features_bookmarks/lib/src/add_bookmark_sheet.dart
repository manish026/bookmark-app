import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/add_bookmark_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class AddBookmarkSheet extends ConsumerStatefulWidget {
  const AddBookmarkSheet({this.initialText, super.key});

  /// Pre-fills the link field (e.g. a URL found on the clipboard).
  final String? initialText;

  static Future<void> show(BuildContext context, {String? initialText}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 720),
        builder: (_) => AddBookmarkSheet(initialText: initialText),
      );

  @override
  ConsumerState<AddBookmarkSheet> createState() => _AddBookmarkSheetState();
}

class _AddBookmarkSheetState extends ConsumerState<AddBookmarkSheet> {
  late final _controller = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
  }

  void _submit() => ref
      .read(addBookmarkControllerProvider.notifier)
      .submit(_controller.text, SavedFrom.add);

  @override
  Widget build(BuildContext context) {
    ref.listen(addBookmarkControllerProvider, (_, next) {
      if (next is AddSuccess) Navigator.of(context).pop();
    });
    final state = ref.watch(addBookmarkControllerProvider);
    final saving = state is AddSaving;
    final error = state is AddError ? state.message : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add link', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            enabled: !saving,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Link',
              hintText: 'https://example.com',
              errorText: error,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Paste',
                icon: const Icon(Icons.content_paste),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: saving ? null : _paste,
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: saving ? null : _submit,
            child: saving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}
