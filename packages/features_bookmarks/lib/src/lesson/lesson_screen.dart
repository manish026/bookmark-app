import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/src/browse_providers.dart';
import 'package:features_bookmarks/src/lesson/lesson_controller.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:features_bookmarks/src/theme/bookmark_palette.dart';
import 'package:features_bookmarks/src/theme/bookmark_text.dart';
import 'package:features_bookmarks/src/topics/topic_providers.dart';
import 'package:features_bookmarks/src/url_opener.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _limitMessage = "Today's limit is reached. Please try again tomorrow.";

/// Why there is no lesson, in the user's words.
String lessonFailureMessage(Failure failure, BookmarkSource source) =>
    switch (failure) {
      InvalidInput() when source == BookmarkSource.youtube =>
        "Couldn't find any speech to learn from in this video.",
      InvalidInput() => "This page doesn't have enough text to learn from.",
      PermissionDenied() => _limitMessage,
      Offline() =>
        "Couldn't make the lesson right now. Check your connection or try "
            'again later.',
      _ => "Couldn't read this link. Please try again.",
    };

/// Why there is no piece for a topic, in the user's words.
String topicFailureMessage(Failure failure) => switch (failure) {
  InvalidInput() =>
    "Couldn't read enough of these links to combine them. Private posts and "
        'videos without subtitles are left out.',
  PermissionDenied() => _limitMessage,
  Offline() =>
    "Couldn't put this together right now. Check your connection or try "
        'again later.',
  _ => "Couldn't put this together. Please try again.",
};

/// Teaches one bookmark, or one piece made from a topic's bookmarks: aloud
/// with the words on screen, or for reading. Opening it is the user's
/// request: nothing is written or spoken before that.
class LessonScreen extends ConsumerStatefulWidget {
  const LessonScreen({
    required Bookmark this.bookmark,
    this.listen = false,
    super.key,
  }) : topic = null;

  const LessonScreen.topic({
    required TopicCard this.topic,
    required this.listen,
    super.key,
  }) : bookmark = null;

  /// The link taught, or null for a [topic].
  final Bookmark? bookmark;

  /// The topic combined, or null for a [bookmark].
  final TopicCard? topic;

  /// Whether it speaks at once. Voice is most of the cost, so otherwise none
  /// is made until the user asks for it.
  final bool listen;

  static Future<void> show(BuildContext context, Bookmark bookmark) =>
      _push(context, LessonScreen(bookmark: bookmark));

  static Future<void> showTopic(
    BuildContext context,
    TopicCard topic, {
    required bool listen,
  }) => _push(context, LessonScreen.topic(topic: topic, listen: listen));

  static Future<void> _push(BuildContext context, LessonScreen screen) {
    // The route is built outside the session's scope, so hand that on.
    final container = ProviderScope.containerOf(context, listen: false);
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            UncontrolledProviderScope(container: container, child: screen),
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
    final topics = ref.read(topicsProvider);
    final topic = widget.topic;
    if (topic != null && topics == null) return;
    final links = topic?.links ?? [widget.bookmark!];
    final bookmark = links.first;
    final setTags = ref.read(setTagsProvider);
    final setStatus = ref.read(setBookmarkStatusProvider);
    final phoneLanguage = View.of(context).platformDispatcher.locale;
    _controller = LessonController(
      id: topic?.topic.id ?? bookmark.id,
      title: topic?.topic.en ?? bookmark.title ?? bookmark.normalizedUrl,
      write: topic == null
          ? (language) => lessons.service.write(bookmark, language)
          : (language) => WriteTopicPiece(
              service: topics!.service,
              store: topics.store,
            )(links, language),
      autoPlay: widget.listen,
      fits: topic == null
          ? null
          : (lesson) => isSameTopic(
              lesson.sources.map((s) => s.id),
              links.map((b) => b.id),
            ),
      service: lessons.service,
      store: lessons.store,
      player: lessons.player,
      defaultLanguage: phoneLanguage.languageCode == 'hi'
          ? LessonLanguage.hi
          : LessonLanguage.en,
      onWritten: (lesson) {
        if (topic == null && bookmark.tags.isEmpty && lesson.tags.isNotEmpty) {
          unawaited(setTags(bookmark.id, lesson.tags));
        }
      },
      onFinished: () {
        final sources = _controller?.lesson?.sources ?? const [];
        for (final link in links) {
          final heard =
              topic == null || sources.any((s) => s.used && s.id == link.id);
          if (heard && link.status == BookmarkStatus.unread) {
            unawaited(setStatus(link.id, BookmarkStatus.read));
          }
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
    if (controller.silent) return;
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
    final topic = widget.topic;
    final hindi = controller.language == LessonLanguage.hi;
    final lesson = controller.lesson;
    final failure = controller.failure;
    final locale = Locale(controller.language.name);
    final message = sansStyle(16, height: 25, color: palette.titleText);
    final sources = lesson?.sources ?? const <LessonSource>[];
    final added = topic == null || lesson == null
        ? 0
        : topic.links
              .take(maxTopicSources)
              .where((b) => sources.every((s) => s.id != b.id))
              .length;
    void openUrl(String url) =>
        unawaited(ref.read(urlOpenerProvider).open(Uri.parse(url)));
    return Scaffold(
      appBar: AppBar(
        title: Text(topic == null ? 'Learn' : 'For you'),
        actions: [
          TextButton(
            onPressed: () => controller.switchLanguage(
              hindi ? LessonLanguage.en : LessonLanguage.hi,
            ),
            child: Text(hindi ? 'English' : 'हिन्दी'),
          ),
          if (bookmark != null)
            IconButton(
              tooltip: 'Open original',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => openUrl(bookmark.normalizedUrl),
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
                      bookmark == null
                          ? lesson?.title ??
                                (hindi ? topic!.topic.hi : topic!.topic.en)
                          : bookmark.title ?? bookmark.normalizedUrl,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: headlineStyle(
                        20,
                        height: 26,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                  if (topic != null && lesson != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Text(
                        'Written by AI from '
                        '${sources.where((s) => s.used).length} of your '
                        'links. Check important details in the originals.',
                        style: sansStyle(
                          13,
                          height: 18,
                          color: palette.subtitleText,
                        ),
                      ),
                    ),
                  if (added > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: controller.rewrite,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(
                          added == 1
                              ? 'Update with 1 new link'
                              : 'Update with $added new links',
                        ),
                      ),
                    ),
                  if (lesson != null) ...[
                    for (final (i, part) in lesson.parts.indexed)
                      _PartText(
                        key: i == controller.part ? _current : null,
                        part: part,
                        sources: sources,
                        locale: locale,
                        current:
                            i == controller.part &&
                            !controller.finished &&
                            !controller.silent,
                        // A stray tap while reading must not cost speech.
                        onTap: controller.silent
                            ? null
                            : () => controller.playPart(i),
                        onSource: (s) => openUrl(s.url),
                      ),
                    if (sources.isNotEmpty)
                      _References(sources, onOpen: (s) => openUrl(s.url)),
                  ] else if (failure != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bookmark == null
                                ? topicFailureMessage(failure)
                                : lessonFailureMessage(
                                    failure,
                                    bookmark.source,
                                  ),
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
                      bookmark == null
                          ? 'Going through your links and putting them '
                                'together…'
                          : bookmark.source == BookmarkSource.youtube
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
    required this.part,
    required this.sources,
    required this.locale,
    required this.current,
    required this.onTap,
    required this.onSource,
    super.key,
  });

  final LessonPart part;
  final List<LessonSource> sources;
  final Locale locale;
  final bool current;
  final VoidCallback? onTap;
  final ValueChanged<LessonSource> onSource;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    final heading = part.heading;
    final refs = part.refs.where((r) => r < sources.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
            child: Semantics(
              header: true,
              child: Text(
                heading,
                locale: locale,
                style: headlineStyle(17, height: 23, color: palette.titleText),
              ),
            ),
          ),
        _text(palette),
        if (refs.isNotEmpty)
          Wrap(
            children: [
              for (final r in refs)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 40),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => onSource(sources[r]),
                  child: Text(
                    '[${r + 1}]',
                    semanticsLabel: 'Reference ${r + 1}: ${sources[r].title}',
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _text(BookmarkPalette palette) {
    return Semantics(
      selected: current,
      button: onTap != null,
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
              part.text,
              locale: locale,
              style: sansStyle(17, height: 27, color: palette.titleText),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bookmarks a piece was made from, numbered as in the text.
class _References extends StatelessWidget {
  const _References(this.sources, {required this.onOpen});

  final List<LessonSource> sources;
  final ValueChanged<LessonSource> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = BookmarkPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 20, 8, 4),
          child: Semantics(
            header: true,
            child: Text(
              'References',
              style: headlineStyle(17, height: 23, color: palette.titleText),
            ),
          ),
        ),
        for (final (i, s) in sources.indexed)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: Text(s.used ? '[${i + 1}]' : '–'),
            title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              s.used
                  ? Uri.tryParse(s.url)?.host ?? s.url
                  : "Left out: couldn't be read",
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => onOpen(s),
          ),
      ],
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
        ? problem is PermissionDenied
              ? "Today's listening limit is used up. You can still read it."
              : problem is Offline
              ? 'You need internet to hear this part.'
              : "Couldn't play this part."
        : controller.finished
        ? 'Finished'
        : controller.silent
        ? 'Listen to this'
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
