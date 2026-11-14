import 'package:metadata/src/url_safety.dart';
import 'package:test/test.dart';

void main() {
  group('isSafeUrl blocks', () {
    const blocked = <String>[
      'ftp://example.com/file',
      'file:///etc/passwd',
      'javascript:alert(1)',
      'http://localhost/',
      'http://LOCALHOST:8080/x',
      'http://localhost./',
      'http://api.localhost/',
      'http://printer.local/',
      'http://nas.local./',
      'http://10.0.0.1/',
      'http://10.255.255.255/',
      'http://172.16.0.1/',
      'http://172.31.255.255/',
      'http://192.168.1.1/',
      'http://127.0.0.1/',
      'http://127.8.9.10/',
      'http://169.254.169.254/latest/meta-data',
      'http://0.0.0.0/',
      'http://[::1]/',
      'http://[::]/',
      'http://[fc00::1]/',
      'http://[fd12:3456::1]/',
      'http://[fe80::1]/',
      'http://[febf::1]/',
      'http://[::ffff:127.0.0.1]/',
      'http://[::ffff:192.168.0.5]/',
      'http://2130706433/',
      'http://0x7f.0.0.1/',
      'http://017700000001/',
      'http:///nohost',
      'http://224.0.0.1/',
      'http://239.255.255.250/',
      'http://240.0.0.1/',
      'http://255.255.255.255/',
      'http://192.0.0.8/',
      'http://198.18.0.1/',
      'http://198.19.255.255/',
      'http://[ff02::1]/',
      'http://[2001:db8::1]/',
      'http://[2002:7f00:1::]/',
      'http://[2002:c0a8:101::1]/',
      'http://[64:ff9b::7f00:1]/',
      'http://[64:ff9b::a00:1]/',
      'http://[64:ff9b:1::1]/',
      'http://[::ffff:10.0.0.1]/',
      'http://[::ffff:169.254.169.254]/',
    ];
    for (final url in blocked) {
      test(url, () => expect(isSafeUrl(Uri.parse(url)), isFalse));
    }
  });

  group('isSafeUrl allows', () {
    const allowed = <String>[
      'http://example.com/',
      'https://example.com/a?b=c',
      'https://sub.example.co.uk:8443/',
      'http://8.8.8.8/',
      'http://172.15.255.255/',
      'http://172.32.0.1/',
      'http://192.169.0.1/',
      'http://169.253.0.1/',
      'http://[2606:4700::1111]/',
      'http://[fec0::1]/',
      'http://223.255.255.254/',
      'http://198.20.0.1/',
      'http://192.0.1.1/',
      'http://[2002:808:808::1]/',
      'http://[64:ff9b::808:808]/',
      'http://[::ffff:8.8.8.8]/',
      'https://locally.example.com/',
      'https://notlocalhost.com/',
    ];
    for (final url in allowed) {
      test(url, () => expect(isSafeUrl(Uri.parse(url)), isTrue));
    }
  });
}
