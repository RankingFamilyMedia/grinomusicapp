import 'package:flutter_test/flutter_test.dart';
import 'package:grinobeats/main.dart';

void main() {
  test('Ghana cedi prices use integer minor units', () {
    expect(money(65000), 'GHS 650.00');
    expect(money(101), 'GHS 1.01');
  });
}
