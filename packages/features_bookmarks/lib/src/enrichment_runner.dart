import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Enriches pending bookmarks in the background while mounted.
///
/// Runs on start and whenever the bookmark stream contains pending items,
/// debounced and never concurrently; failures are ignored. Pass
/// `enabled: false` on web, where metadata cannot be fetched.
class EnrichmentRunner extends ConsumerStatefulWidget {
  const EnrichmentRunner({
    required this.child,
    required this.enabled,
    this.debounce = const Duration(milliseconds: 500),
    super.key,
  });

  final Widget child;
  final bool enabled;
  final Duration debounce;

  @override
  ConsumerState<EnrichmentRunner> createState() => _EnrichmentRunnerState();
}

class _EnrichmentRunnerState extends ConsumerState<EnrichmentRunner> {
  Timer? _timer;
  bool _running = false;
  bool _rerun = false;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    ref.listenManual(bookmarksProvider, (_, next) {
      final items = next.value;
      if (items != null &&
          items.any((b) => b.metadataStatus == MetadataStatus.pending)) {
        _schedule();
      }
    });
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(widget.debounce, _run);
  }

  Future<void> _run() async {
    if (!mounted) return;
    if (_running) {
      _rerun = true;
      return;
    }
    _running = true;
    try {
      await ref.read(enrichPendingProvider)();
    } on Object {
      // Enrichment is best effort; any native client can retry later.
    } finally {
      _running = false;
    }
    if (mounted && _rerun) {
      _rerun = false;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
