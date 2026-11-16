import 'package:flutter_test/flutter_test.dart';
import 'package:grinobeats/api.dart';

void main() {
  test('server address accepts an HTTPS origin', () {
    expect(
      Api.normalizeServerUrl(' https://beats.example.com/ '),
      'https://beats.example.com',
    );
  });
  test('debug LAN endpoint can be configured', () {
    expect(
      Api.normalizeServerUrl('http://192.168.1.10:8000', requireHttps: false),
      'http://192.168.1.10:8000',
    );
  });
  test('release refuses insecure transport', () {
    expect(
      () => Api.normalizeServerUrl(
        'http://beats.example.com',
        requireHttps: true,
      ),
      throwsA(isA<ApiException>()),
    );
  });
  test('server address refuses credentials, queries and API paths', () {
    for (final invalid in [
      'https://user:password@beats.example.com',
      'https://beats.example.com?token=private',
      'https://beats.example.com/api',
      'file:///tmp/server',
    ]) {
      expect(
        () => Api.normalizeServerUrl(invalid),
        throwsA(isA<ApiException>()),
      );
    }
  });
}
