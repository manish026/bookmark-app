import 'dart:async';

import 'package:bookmark_app/digest/digest_job.dart';
import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/digest/digest_sheet.dart';
import 'package:bookmark_app/digest/digest_store.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps tonight's digest in step with the saved links, and opens the digest
/// when its notification is tapped. Sits inside the navigator and the session.
class DigestHost extends ConsumerStatefulWidget {
  /// Creates the host; [platform] null turns the digest off.
  const DigestHost({
    required this.platform,
    required this.time,
    required this.child,
    this.writer,
    this.store = const DigestStore(),
    this.now = DateTime.now,
    super.key,
  });

  /// The phone's notifications and background work.
  final DigestPlatform? platform;

  /// Groups the links when a tap comes before the job could.
  final DigestWriter? writer;

  /// Local time of the digest.
  final ({int hour, int minute}) time;

  /// Where plans and the last digest are kept.
  final DigestStore store;

  /// Clock, for tests.
  final DateTime Function() now;

  /// The app's home.
  final Widget child;

  @override
  ConsumerState<DigestHost> createState() => _DigestHostState();
}

class _DigestHostState extends ConsumerState<DigestHost> {
  Timer? _timer;
  bool? _allowed;
  Future<void> _work = Future.value();

  @override
  void initState() {
    super.initState();
    final platform = widget.platform;
    if (platform == null) return;
    platform.opened.addListener(_open);
    ref.listenManual(bookmarksProvider, (_, next) {
      if (!next.hasValue) return;
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 1), () {
        // One at a time, so an older list never overwrites a newer one.
        _work = _work.then((_) => _plan(platform)).catchError((Object _) {});
      });
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  DateTime get _due => nextDigestAt(
    widget.now(),
    hour: widget.time.hour,
    minute: widget.time.minute,
  );

  Future<void> _plan(DigestPlatform platform) async {
    if (!mounted) return;
    final bookmarks = ref.read(bookmarksProvider).value;
    if (bookmarks == null) return;
    final owner = ref.read(currentUidProvider);
    final hindi = Localizations.maybeLocaleOf(context)?.languageCode == 'hi';
    final due = _due;
    final day = digestDay(due);
    final links = digestLinks(bookmarks, due);
    if (links.isEmpty) {
      await widget.store.removePlan(day);
      await platform.cancel(day);
      return;
    }
    // Asked once a link is saved, when it is clear what it is for. Without
    // permission nothing is planned, so no request is wasted.
    if (!(_allowed ??= await platform.allowNotifications())) return;
    await widget.store.savePlan(day, (
      owner: owner,
      hindi: hindi,
      links: links,
    ));
    await platform.schedule(
      day,
      due,
      title: plainTitle(links.length, hindi: hindi),
      lines: plainLines(links, hindi: hindi),
    );
  }

  Future<void> _open() async {
    final opened = widget.platform!.opened;
    if (!mounted || !opened.value) return;
    opened.value = false;
    final owner = ref.read(currentUidProvider);
    // The job may have been held back (battery saver): make the digest now.
    final next = _due;
    final day = digestDay(DateTime(next.year, next.month, next.day - 1));
    final plan = await widget.store.plan(day);
    final Future<DailyDigest?> digest;
    if (plan != null) {
      if (plan.owner != owner) return;
      digest = writeDigest(day, store: widget.store, writer: widget.writer);
    } else {
      final last = await widget.store.last();
      if (last == null || last.owner != owner) return;
      digest = Future.value(last);
    }
    if (mounted) await DigestSheet.show(context, digest);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.platform?.opened.removeListener(_open);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
