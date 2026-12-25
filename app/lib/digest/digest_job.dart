import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/digest/digest_store.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';

/// How long after its time the job may still run. Then the alarm shows a plain
/// notification instead.
const digestGrace = Duration(minutes: 3);

/// Whether [now] is too late for the digest of [due].
bool digestIsLate(DateTime due, DateTime now) =>
    !now.isBefore(due.add(digestGrace));

/// Makes and shows the digest for [day]. Does nothing when no links were
/// planned.
Future<void> runDigestJob(
  String day, {
  required DigestStore store,
  required DigestPlatform platform,
  DigestWriter? writer,
}) async {
  final digest = await writeDigest(day, store: store, writer: writer);
  if (digest == null) return;
  await platform.show(
    title: digestTitle(digest.topics, hindi: digest.hindi),
    lines: [for (final t in digest.topics) digestLine(t, hindi: digest.hindi)],
  );
}

/// Turns the plan for [day] into the latest digest; null without a plan. One
/// service request at most; without an answer the links are grouped by their
/// tags.
Future<DailyDigest?> writeDigest(
  String day, {
  required DigestStore store,
  DigestWriter? writer,
}) async {
  final plan = await store.plan(day);
  if (plan == null || plan.links.isEmpty) return null;
  // First, so that a job that is started twice cannot ask twice.
  await store.removePlan(day);
  final written = await writer?.write(plan.links);
  final topics = written?.valueOrNull ?? topicsFromTags(plan.links);
  final digest = (owner: plan.owner, hindi: plan.hindi, topics: topics);
  await store.saveLast(digest);
  return digest;
}

/// Title of the notification made without the service.
String plainTitle(int count, {required bool hindi}) {
  if (hindi) return 'आज $count लिंक सेव किए';
  return count == 1 ? '1 link saved today' : '$count links saved today';
}

/// Its text: what a tap does, then the titles.
List<String> plainLines(List<DigestLink> links, {required bool hindi}) => [
  if (hindi)
    'विषय के अनुसार देखने के लिए टैप करें'
  else
    'Tap to see them by topic',
  for (final l in links.take(6)) '• ${l.title}',
];

/// Such as "Today: AI, Travel and 2 more".
String digestTitle(List<DigestTopic> topics, {required bool hindi}) {
  final names = topics.take(3).map((t) => t.name).join(', ');
  final more = topics.length - 3;
  if (hindi) return 'आज: $names${more > 0 ? ' और $more अन्य' : ''}';
  return 'Today: $names${more > 0 ? ' and $more more' : ''}';
}

/// Such as "AI (3): Agents and neural networks."
String digestLine(DigestTopic topic, {required bool hindi}) {
  final summary = (hindi ? topic.hi : null) ?? topic.en;
  final text = summary ?? topic.links.map((l) => l.title).join(', ');
  return '${topic.name} (${topic.links.length}): $text';
}
