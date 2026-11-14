import 'package:http/http.dart' as http;
import 'package:metadata/src/host_check.dart';

/// Browsers cannot resolve names themselves; metadata is never fetched on web.
Future<List<String>> systemResolve(String host) =>
    Future.error(UnsupportedError('DNS resolution is unavailable here'));

/// The platform client; on web the browser enforces its own network rules.
http.Client createSafeHttpClient({
  HostResolver resolver = systemResolve,
  Duration resolveTimeout = const Duration(seconds: 3),
}) => http.Client();
