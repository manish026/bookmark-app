import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/digest/digest_store.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';

/// Makes and shows the digest for [day]. Does nothing when no links were
/// planned. One service request at most; without an answer the links are
/// grouped by their tags.
Future<void> runDigestJob(
  String day, {
  required DigestStore store,
  required DigestPlatform platform,
  DigestWriter? writer,
}) async {
  final plan = await store.plan(day);
  if (plan == null || plan.links.isEmpty) return;
  // First, so that a job that is started twice cannot ask twice.
  await store.removePlan(day);
  final written = await writer?.write(plan.links);
  final topics = written?.valueOrNull ?? topicsFromTags(plan.links);
  await store.saveLast((owner: plan.owner, hindi: plan.hindi, topics: topics));
  await platform.show(
    title: digestTitle(topics, hindi: plan.hindi),
    lines: [for (final t in topics) digestLine(t, hindi: plan.hindi)],
  );
}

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
