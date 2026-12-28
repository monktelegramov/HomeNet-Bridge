import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homenet_bridge/main.dart';
import 'package:homenet_bridge/bridge.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('Only valid routes and typed invitations', () {
    expect(cidr('::/0'), isTrue);
    expect(cidr('1.1.1.1/33'), isFalse);
    expect(cidr('192.168.0.1/24\nPostUp=x'), isFalse);
    expect(() => invite('{}'), throwsFormatException);
    final p = {
      'address': '10.71.0.2/32,fd71::2/128',
      'dns': '1.1.1.1',
      'endpoint': 'home.test:51820',
      'serverKey': 'BAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      'routes': ['10.0.0.0/8'],
    };
    expect(configuration(p), contains('1.1.1.1/32'));
    expect(
      () => configuration({...p, 'endpoint': 'home.test:5\nTable = 1'}),
      throwsA(anything),
    );
  });
  for (final width in [390, 1120]) {
    testWidgets('Empty client $width', (tester) async {
      tester.view.physicalSize = ui.Size(width.toDouble(), 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = sqlite3.openInMemory();
      addTearDown(db.close);
      const capture = bool.fromEnvironment('CAPTURE');
      if (capture) {
        for (final pair in {
          'Roboto': 'segoeui',
          'MaterialIcons': 'MaterialIcons-Regular',
        }.entries) {
          final font = File(
            pair.key == 'Roboto'
                ? r'C:\Windows\Fonts\segoeui.ttf'
                : '${Platform.environment["FLUTTER_ROOT"]}/bin/cache/artifacts/material_fonts/${pair.value}.otf',
          );
          final loader = FontLoader(pair.key)
            ..addFont(
              Future.value(ByteData.sublistView(font.readAsBytesSync())),
            );
          await loader.load();
        }
      }
      await tester.pumpWidget(App(Profiles(db)));
      await tester.pumpAndSettle();
      Future<void> shot(String name) async {
        if (!capture) return;
        final b = tester.renderObject<RenderRepaintBoundary>(
          find.byType(RepaintBoundary).first,
        );
        await tester.runAsync(() async {
          final img = await b.toImage();
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('../docs/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      expect(find.text('Добавить сервер'), findsOneWidget);
      if (width == 390) await shot('welcome');
      await tester.tap(find.text('Перейти к обзору'));
      await tester.pumpAndSettle();
      expect(find.text('Не проверен'), findsOneWidget);
      if (width == 1120) await shot('dashboard');
      await tester.tap(find.text('Добавить'));
      await tester.pumpAndSettle();
      expect(find.text('Сопрячь устройство'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
