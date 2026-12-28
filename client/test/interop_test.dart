import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homenet_bridge/bridge.dart';

void main() {
  final dir = Platform.environment['BRIDGE_INTEROP'];
  test('Dart/Go pinned HTTPS', () async {
    final f = File('$dir/pair.json');
    for (int i = 0; i < 100 && !f.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final d = invite(f.readAsStringSync());
    await expectLater(
      contact({...d, 'pin': '0' * 64}),
      throwsA(isA<HandshakeException>()),
    );
    await contact(d);
    final p = await contact(d, {
      'name': 'Dart',
      'token': d['token'],
      'key': 'BAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    });
    expect(configuration(p), contains('10.71.0.3/32'));
  }, skip: dir == null);
}
