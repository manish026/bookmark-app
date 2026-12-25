import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Summarises bookmarks in the background while mounted: on start, when the
/// list changes and when the app resumes. Debounced, one run at a time. A link
/// that failed is tried again only after the next resume or start, so a busy
/// site is not asked three times in a row. Does nothing when
/// [linkSummarizerProvider] is null.
class SummaryRunner extends ConsumerStatefulWidget {
  const SummaryRunner({
    required this.child,
    this.debounce = const Duration(milliseconds: 500),
    super.key,
  });

  final Widget child;
  final Duration debounce;

  @override
  ConsumerState<SummaryRunner> createState() => _SummaryRunnerState();
}

class _SummaryRunnerState extends ConsumerState<SummaryRunner>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _running = false;
  bool _rerun = false;

  /// Links handled since the app was last resumed.
  final _handled = <String>{};

  /// Links to summarise now. One without a used attempt was never really
  /// tried (offline), so it stays in.
  List<Bookmark> get _due => [
    for (final b in ref.read(bookmarksProvider).value ?? const <Bookmark>[])
      if (SummarizeBookmarks.needsSummary(b) &&
          (b.summaryAttempts == 0 || !_handled.contains(b.id)))
        b,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(summarizeBookmarksProvider) == null) return;
    ref.listenManual(
      bookmarksProvider,
      (_, _) => _schedule(),
      fireImmediately: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _handled.clear();
    _schedule();
  }

  void _schedule() {
    if (!mounted || _due.isEmpty) return;
    _timer?.cancel();
    _timer = Timer(widget.debounce, _run);
  }

  Future<void> _run() async {
    if (!mounted) return;
    if (_running) {
      _rerun = true;
      return;
    }
    final summarize = ref.read(summarizeBookmarksProvider);
    if (summarize == null) return;
    final due = _due.take(SummarizeBookmarks.batchSize).toList();
    _running = true;
    _handled.addAll(due.map((b) => b.id));
    try {
      await summarize(due);
    } on Object {
      // Best effort: the link itself is already saved.
    } finally {
      _running = false;
    }
    if (_rerun) {
      _rerun = false;
      _schedule();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
