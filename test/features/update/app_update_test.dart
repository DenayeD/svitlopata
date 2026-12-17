import 'package:flutter_test/flutter_test.dart';
import 'package:svitlopata/features/update/app_update.dart';

void main() {
  test('isNewerVersion compares numerically', () {
    expect(isNewerVersion('v1.2.3', '1.2.2'), isTrue);
    expect(isNewerVersion('v1.10.0', '1.9.9'), isTrue);
    expect(isNewerVersion('v1.2.2', '1.2.2'), isFalse);
    expect(isNewerVersion('v1.2.1', '1.2.2'), isFalse);
    expect(isNewerVersion('1.3', '1.2.9+22'), isTrue);
  });
}
