# metadata

`HttpMetadataFetcher` implements `MetadataFetcher` from `bookmarks_domain`.

Strategies, tried in order (each in `lib/src/strategies/`): YouTube oEmbed,
Reddit `.json`, then generic Open Graph / Twitter card / `<title>` from the
document head. A strategy that fails or finds nothing falls through; if none
finds anything the result is `Err(MetadataUnavailable)`.

Safety: http(s) only; localhost, `*.local` and private, loopback or link-local
IPs are refused at every redirect hop; redirects, body size and total time are
capped.

```dart
final fetcher = HttpMetadataFetcher(http.Client());
final result = await fetcher.fetch(Uri.parse('https://example.com'));
```
