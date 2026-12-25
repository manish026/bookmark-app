import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/browse_providers.dart';
import 'package:features_bookmarks/src/lesson/lesson_controller.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:features_bookmarks/src/url_opener.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Why there is no lesson, in the user's words.
String lessonFailureMessage(Failure failure, BookmarkSource source) =>
    switch (failure) {
      InvalidInput() when source == BookmarkSource.youtube =>
        "Couldn't find any speech to learn from in this video.",
      InvalidInput() => "This page doesn't have enough text to learn from.",
      Offline() =>
        "Couldn't make the lesson right now. Check your connection or try "
            'again later.',
      _ => "Couldn't read this link. Please try again.",
    };

/// Teaches one bookmark aloud, with the words on screen. Opening it is the
/// user's request: nothing is written or spoken before that.
class LessonScreen extends ConsumerStatefulWidget {
  const LessonScreen({required this.bookmark, super.key});

  final Bookmark bookmark;

  static Future<void> show(BuildContext context, Bookmark bookmark) {
    // The route is built outside the session's scope, so hand that on.
    final container = ProviderScope.containerOf(context, listen: false);
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UncontrolledProviderScope(
          container: container,
          child: LessonScreen(bookmark: bookmark),
        ),
      ),
    );
  }

  @override
  ConsumerState<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends ConsumerState<LessonScreen> {
  LessonController? _controller;
  final _current = GlobalKey();
  int? _shownPart;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final lessons = ref.read(lessonsProvider);
    if (lessons == null) return;
    final bookmark = widget.bookmark;
    final setTags = ref.read(setTagsProvider);
    final setStatus = ref.read(setBookmarkStatusProvider);
    final phoneLanguage = View.of(context).platformDispatcher.locale;
    _controller = LessonController(
      bookmark: bookmark,
      service: lessons.service,
      store: lessons.store,
      player: lessons.player,
      defaultLanguage: phoneLanguage.languageCode == 'hi'
          ? LessonLanguage.hi
          : LessonLanguage.en,
      onWritten: (lesson) {
        if (bookmark.tags.isEmpty && lesson.tags.isNotEmpty) {
          unawaited(setTags(bookmark.id, lesson.tags));
        }
      },
      onFinished: () {
        if (bookmark.status == BookmarkStatus.unread) {
          unawaited(setStatus(bookmark.id, BookmarkStatus.read));
        }
      },
    )..addListener(_follow);
    unawaited(_controller!.start());
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// Keeps the part being spoken in view, without fighting the user's own
  /// scrolling in between.
  void _follow() {
    final controller = _controller!;
    if (controller.lesson == null) _shownPart = null;
    if (controller.lesson == null || controller.part == _shownPart) return;
    _shownPart = controller.part;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _current.currentContext;
      if (context == null || !context.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignment: 0.15,
          duration: const Duration(milliseconds: 300),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const Scaffold();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _content(context, controller),
    );
  }

  Widget _content(BuildContext context, LessonController controller) {
    final palette = BookmarkPalette.of(context);
    final bookmark = widget.bookmark;
    final hindi = controller.language == LessonLanguage.hi;
    final lesson = controller.lesson;
    final failure = controller.failure;
    final locale = Locale(controller.language.name);
    final message = sansStyle(16, height: 25, color: palette.titleText);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Learn'),
        actions: [
          TextButton(
            onPressed: () => controller.switchLanguage(
              hindi ? LessonLanguage.en : LessonLanguage.hi,
            ),
            child: Text(hindi ? 'English' : 'हिन्दी'),
          ),
          IconButton(
            tooltip: 'Open original',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => ref
                .read(urlOpenerProvider)
                .open(Uri.parse(bookmark.normalizedUrl)),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    child: Text(
                      bookmark.title ?? bookmark.normalizedUrl,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: headlineStyle(
                        20,
                        height: 26,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                  if (lesson != null)
                    for (final (i, part) in lesson.parts.indexed)
                      _PartText(
                        key: i == controller.part ? _current : null,
                        text: part.text,
                        locale: locale,
                        current: i == controller.part && !controller.finished,
                        onTap: () => controller.playPart(i),
                      )
                  else if (failure != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            lessonFailureMessage(failure, bookmark.source),
                            style: message,
                          ),
                          // The same link will not have more a second later.
                          if (failure is! InvalidInput)
                            TextButton(
                              onPressed: controller.retry,
                              child: const Text('Try again'),
                            ),
                        ],
                      ),
                    )
                  else
                    _Waiting(
                      bookmark.source == BookmarkSource.youtube
                          ? 'Going through the video to explain it to you…'
                          : 'Reading the page to explain it to you…',
                      style: message,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: lesson == null
          ? null
          : _Controls(controller, partCount: lesson.parts.length),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    ),
  );
}

/// One part of the lesson; tapping it plays from there.
class _PartText extends StatelessWidget {
  const _PartText({
    required this.text,
    required this.locale,
    required this.current,
    required this.onTap,
    super.key,
  });

  final String text;
  final Locale locale;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return Semantics(
      selected: current,
      button: true,
      child: Material(
        color: current
            ? palette.accentText.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text(
              text,
              locale: locale,
              style: sansStyle(17, height: 27, color: palette.titleText),
            ),
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls(this.controller, {required this.partCount});

  final LessonController controller;
  final int partCount;

  String get _speedText {
    final speed = controller.speed;
    return '${speed == speed.roundToDouble() ? speed.toInt() : speed}x';
  }

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final small = sansStyle(13, height: 18, color: palette.titleText);
    final problem = controller.speechFailure;
    final status = problem != null
        ? problem is Offline
              ? 'You need internet to hear this part.'
              : "Couldn't play this part."
        : controller.finished
        ? 'Finished'
        : controller.waiting
        ? 'Getting the voice ready…'
        : 'Part ${controller.part + 1} of $partCount';
    return Material(
      elevation: 3,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: controller.progress,
              semanticsLabel: 'Lesson progress',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  if (problem != null)
                    TextButton(
                      onPressed: controller.retry,
                      child: const Text('Try again'),
                    )
                  else
                    IconButton.filled(
                      iconSize: 32,
                      tooltip: controller.finished
                          ? 'Play again'
                          : controller.playing
                          ? 'Pause'
                          : 'Play',
                      onPressed: controller.toggle,
                      icon: Icon(
                        controller.finished
                            ? Icons.replay
                            : controller.playing
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(status, style: small),
                    ),
                  ),
                  TextButton(
                    onPressed: controller.nextSpeed,
                    child: Text(
                      _speedText,
                      semanticsLabel: 'Speed $_speedText',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
