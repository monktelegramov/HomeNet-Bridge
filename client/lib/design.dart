import 'dart:math';

import 'package:material_ui/material_ui.dart';

const bg = Color(0xff080e19),
    panel = Color(0xff111c2c),
    mint = Color(0xff64f5cc),
    ice = Color(0xff87aaff),
    muted = Color(0xff9caec6);
ThemeData theme() => ThemeData(
  brightness: Brightness.dark,
  useMaterial3: true,
  scaffoldBackgroundColor: bg,
  colorScheme: ColorScheme.fromSeed(
    seedColor: mint,
    brightness: Brightness.dark,
  ).copyWith(primary: mint, onPrimary: bg, surface: panel),
  inputDecorationTheme: const InputDecorationTheme(
    border: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 52),
      textStyle: const TextStyle(
        fontFamily: "Roboto",
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    ),
  ),
);
Widget box(Widget child) => Container(
  width: double.infinity,
  margin: const EdgeInsets.only(bottom: 14),
  padding: const EdgeInsets.all(18),
  decoration: BoxDecoration(
    color: panel,
    borderRadius: BorderRadius.circular(22),
    border: Border.all(color: Colors.white.withValues(alpha: .065)),
  ),
  child: child,
);
Widget label(String s) =>
    Text(s, style: const TextStyle(color: muted, fontSize: 13, height: 1.55));
Widget title(String s) => Text(
  s,
  style: const TextStyle(
    fontSize: 25,
    fontWeight: FontWeight.w700,
    letterSpacing: -.75,
  ),
);
String bytes(num b) {
  int k = 0;
  while (b >= 1024 && k < 4) {
    k++;
    b = b / 1024;
  }
  return '${b.toStringAsFixed(k == 0 ? 0 : 1)} ${["Б", "КБ", "МБ", "ГБ", "ТБ"][k]}';
}

class Orbit extends CustomPainter {
  final bool active;
  Orbit(this.active);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          (active ? mint : ice).withValues(alpha: .23),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, paint);
    paint.shader = null;
    for (int k = 0; k < 4; k++) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = (active ? mint : ice).withValues(alpha: .32 - k * .074);
      canvas.drawCircle(c, r * (.64 + k * .115), paint);
    }
    for (int i = 0; i < 96; i++) {
      final a = i * pi / 48;
      paint
        ..color = (active ? mint : ice).withValues(
          alpha: i % 8 == 0 ? 0.8 : .32,
        )
        ..strokeWidth = 1.5;
      canvas.drawLine(
        c + Offset.fromDirection(a, r * .825),
        c + Offset.fromDirection(a, r * (i % 8 == 0 ? 0.885 : .85)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(Orbit old) => active != old.active;
}

class Graph extends CustomPainter {
  final List<double> samples;
  final Color color;
  Graph(this.samples, this.color);
  @override
  void paint(Canvas canvas, Size s) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final p = Path();
    final high = samples.fold<double>(1, max);
    for (var i = 0; i < samples.length; i++) {
      final x = s.width * (60 - samples.length + i) / 59;
      final y = s.height * (1 - .92 * samples[i] / high);
      if (i == 0) {
        p.moveTo(x, y);
      } else {
        p.lineTo(x, y);
      }
    }
    canvas.drawPath(p, line);
    if (samples.length > 1) {
      p
        ..lineTo(s.width, s.height)
        ..lineTo(s.width * (60 - samples.length) / 59, s.height)
        ..close();
      canvas.drawPath(
        p,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: .24), Colors.transparent],
          ).createShader(Offset.zero & s),
      );
    }
  }

  @override
  bool shouldRepaint(Graph old) => true;
}

Widget meter(bool down, int? count, List<double> rates) => Expanded(
  child: box(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          down ? Icons.south_west_rounded : Icons.north_east_rounded,
          color: down ? mint : ice,
        ),
        const SizedBox(height: 8),
        label(down ? 'Загрузка' : 'Отдача'),
        FittedBox(
          child: Text(
            rates.isEmpty ? '—' : '${bytes(rates.last)}/с',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 16),
        CustomPaint(
          size: const Size(double.infinity, 42),
          painter: Graph(rates, down ? mint : ice),
        ),
        const SizedBox(height: 8),
        label(count == null ? 'Нет замеров' : bytes(count)),
      ],
    ),
  ),
);
