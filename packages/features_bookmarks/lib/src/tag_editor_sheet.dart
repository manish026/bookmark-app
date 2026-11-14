import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/browse_providers.dart';
import 'package:features_bookmarks/src/failure_message.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shown when a tag is too long or a link would get too many.
const tagLimitMessage =
    'Tags can be up to ${TagNormalizer.maxLength} characters, '
    '${TagNormalizer.maxTags} per link';

/// [failureMessage], with the tag limits spelled out for [InvalidInput].
String tagFailureMessage(Failure failure) =>
    failure is InvalidInput ? tagLimitMessage : failureMessage(failure);

/// Most suggestions offered from the other links' tags.
const maxTagSuggestions = 12;

/// Edits one bookmark's tags: removable chips, a field (Enter, a comma or
/// Add adds), suggestions from existing tags, and Done to save through
/// [SetTags].
class TagEditorSheet extends ConsumerStatefulWidget {
  const TagEditorSheet({required this.bookmark, super.key});

  final Bookmark bookmark;

  static Future<void> show(BuildContext context, Bookmark bookmark) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 720),
        builder: (_) => TagEditorSheet(bookmark: bookmark),
      );

  @override
  ConsumerState<TagEditorSheet> createState() => _TagEditorSheetState();
}

class _TagEditorSheetState extends ConsumerState<TagEditorSheet> {
  late final List<String> _tags = TagNormalizer.normalizeAll(
    widget.bookmark.tags,
  );
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Adds every comma-separated tag in [raw]. Returns false (and shows the
  /// limit message) when one is too long or the link is full; tags before
  /// it are kept.
  bool _addAll(String raw) {
    for (final part in raw.split(',')) {
      if (part.trim().isEmpty) continue;
      final tag = TagNormalizer.normalize(part);
      if (tag == null ||
          (!_tags.contains(tag) && _tags.length >= TagNormalizer.maxTags)) {
        setState(() => _error = tagLimitMessage);
        return false;
      }
      if (!_tags.contains(tag)) setState(() => _tags.add(tag));
    }
    setState(() => _error = null);
    return true;
  }

  void _submitField() {
    if (_addAll(_controller.text)) _controller.clear();
    _focus.requestFocus();
  }

  void _changed(String text) {
    if (!text.contains(',')) return;
    final cut = text.lastIndexOf(',');
    if (_addAll(text.substring(0, cut))) {
      final rest = text.substring(cut + 1);
      _controller.value = TextEditingValue(
        text: rest,
        selection: TextSelection.collapsed(offset: rest.length),
      );
    }
  }

  Future<void> _done() async {
    if (_controller.text.trim().isNotEmpty && !_addAll(_controller.text)) {
      return;
    }
    setState(() => _saving = true);
    final result = await ref.read(setTagsProvider)(widget.bookmark.id, _tags);
    if (!mounted) return;
    final failure = result.failureOrNull;
    if (failure != null) {
      setState(() {
        _saving = false;
        _error = tagFailureMessage(failure);
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = BookmarkPalette.of(context);
    final suggestions = ref
        .watch(tagCountsProvider)
        .map((c) => c.tag)
        .where((t) => !_tags.contains(t))
        .take(maxTagSuggestions)
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Tags',
                      style: serifStyle(
                        22,
                        height: 28,
                        weight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                Text(
                  '${_tags.length}/${TagNormalizer.maxTags}',
                  style: sansStyle(12, color: palette.subtleText),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_tags.isEmpty)
              Text(
                'No tags on this link yet.',
                style: serifStyle(
                  14,
                  italic: true,
                  color: scheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final t in _tags)
                    InputChip(
                      key: ValueKey('tag-chip:$t'),
                      label: Text('#$t'),
                      onDeleted: _saving
                          ? null
                          : () => setState(() {
                              _tags.remove(t);
                              _error = null;
                            }),
                      deleteIcon: const Icon(Icons.close, size: 16),
                      deleteButtonTooltipMessage: 'Remove $t',
                      backgroundColor: palette.mutedFill,
                    ),
                ],
              ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('tag-field'),
                    controller: _controller,
                    focusNode: _focus,
                    autofocus: true,
                    enabled: !_saving,
                    textInputAction: TextInputAction.done,
                    onChanged: _changed,
                    onSubmitted: (_) => _submitField(),
                    decoration: InputDecoration(
                      hintText: 'Add a tag',
                      prefixIcon: const Icon(Icons.tag),
                      errorText: _error,
                      errorMaxLines: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    onPressed: _saving ? null : _submitField,
                    child: const Text('Add'),
                  ),
                ),
              ],
            ),
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Suggestions',
                style: sansStyle(
                  12,
                  weight: FontWeight.w600,
                  color: palette.subtleText,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final t in suggestions)
                    ActionChip(
                      key: ValueKey('tag-suggestion:$t'),
                      label: Text('#$t'),
                      avatar: Icon(Icons.add, size: 16, color: scheme.primary),
                      backgroundColor: palette.mutedFill,
                      onPressed: _saving ? null : () => _addAll(t),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _done,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
