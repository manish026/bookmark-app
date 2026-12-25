import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Summarises bookmarks in the background while mounted: on start, when the
/// list changes and when the app resumes. Debounced, one run at a time. Does
/// nothing when [linkSummarizerProvider] is null.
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
    if (state == AppLifecycleState.resumed) _schedule();
  }

  void _schedule() {
    if (!mounted) return;
    final items = ref.read(bookmarksProvider).value ?? const [];
    if (!items.any(SummarizeBookmarks.needsSummary)) return;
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
    final items = ref.read(bookmarksProvider).value;
    if (summarize == null || items == null) return;
    _running = true;
    try {
      await summarize(items);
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
