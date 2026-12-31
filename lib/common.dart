import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'model.dart';

const navy = Color(0xff22384f),
    green = Color(0xff097845),
    sage = Color(0xff59836f),
    mint = Color(0xffe3f3eb),
    paper = Color(0xfff4f8f6),
    line = Color(0xffcddfd6);
const pad = EdgeInsets.all(16), gap = SizedBox(height: 12);
ThemeData theme() {
  final t = ThemeData(
    useMaterial3: true,
    colorScheme: const ColorScheme.light(
      primary: green,
      secondary: navy,
      surface: Colors.white,
      onSurface: navy,
      onSurfaceVariant: navy,
      error: navy,
      outline: sage,
      secondaryContainer: mint,
    ),
    scaffoldBackgroundColor: paper,
    appBarTheme: const AppBarTheme(
      backgroundColor: navy,
      foregroundColor: Colors.white,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      errorMaxLines: 4,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: mint,
    ),
  );
  return t.copyWith(
    textTheme: t.textTheme
        .apply(bodyColor: navy, displayColor: navy)
        .copyWith(
          bodyMedium: const TextStyle(
            fontSize: 15,
            height: 1.4,
            color: navy,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
  );
}

Widget heading(String s, [double size = 20]) => Text(
  s,
  style: TextStyle(
    fontWeight: FontWeight.w700,
    fontSize: size,
    letterSpacing: -.35,
    color: navy,
  ),
);
Widget tag(String s) => Container(
  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
  decoration: BoxDecoration(
    color: mint,
    borderRadius: BorderRadius.circular(8),
  ),
  child: Text(
    s,
    style: const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: green,
    ),
  ),
);
AppBar bar(String s, [List<Widget> actions = const []]) => AppBar(
  title: Text(
    s,
    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
  ),
  actions: [
    if (demo)
      Padding(padding: const EdgeInsets.only(right: 10), child: tag('DEMO')),
    ...actions,
  ],
);
Widget panel(List<Widget> children, {VoidCallback? tap}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  child: Material(
    clipBehavior: Clip.antiAlias,
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: InkWell(
      onTap: tap,
      child: Padding(
        padding: pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  ),
);
Future<void> push(BuildContext c, Widget page) => Navigator.of(c).push(
  MediaQuery.of(c).disableAnimations
      ? PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => page,
        )
      : MaterialPageRoute<void>(builder: (_) => page),
);
void notice(BuildContext c, Object e) {
  if (c.mounted) {
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 2), content: Text('$e')),
      );
  }
}

Future<bool> confirm(
  BuildContext c,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
String info(Iterable<dynamic> parts) =>
    parts.where((p) => p != null && p != '').join(' · ');
String stamp(dynamic s) =>
    s == null ? '—' : DateTime.parse(s).toLocal().toString().split('.').first;
Widget history(Json report) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final a in rows(report['reviews']))
      if (a['comments'] != null)
        Text(
          "${a['decision']} · ${a['comments']}",
          style: const TextStyle(color: green, fontWeight: FontWeight.bold),
        ),
    for (final v in rows(report['versions']).reversed)
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text("Revision ${v['version_number']} · ${v['overall_result']}"),
        children: [summary(v)],
      ),
  ],
);
Widget summary(Json v) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      info([
        v['calibration_date'],
        'Due ${v['next_due_date']}',
        v['overall_result'],
      ]),
    ),
    gap,
    Text(v['summary'] ?? ''),
    gap,
    for (final pair in (v['environmental_conditions'] as Json? ?? {}).entries)
      if ((pair.value ?? '') != '') Text('${pretty(pair.key)} · ${pair.value}'),
    for (final a in rows(v['standards_used']))
      Text(info(standards.map((n) => a[n]))),
    for (final (i, a) in rows(v['measurements']).indexed) ...[
      const Divider(),
      heading(
        "${i + 1}. ${a['parameter_name']}   ${a['measured_value']} ${a['unit'] ?? ''}",
        16,
      ),
      for (final n in [...measures.skip(3), 'passed', 'deviation'])
        if ((a[n] ?? '') != '') Text('${pretty(n)} · ${a[n]}'),
    ],
  ],
);

class Instrument extends CustomPainter {
  final String name;
  Instrument(this.name);
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 180, s.height / 100);
    final p = Paint()
      ..color = sage.withValues(alpha: .26)
      ..strokeWidth = .6
      ..style = PaintingStyle.stroke;
    void stroke(double x, double y, double u, double v) =>
        c.drawLine(Offset(x, y), Offset(u, v), p);
    for (double i = 0; i <= 180; i += 10) {
      stroke(i, 0, i, 100);
      if (i <= 100) stroke(0, i, 180, i);
    }
    p
      ..color = mint
      ..strokeWidth = 1.5;
    void box(double x, double y, double w, double h) => c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        const Radius.circular(4),
      ),
      p,
    );
    if (name.contains('centrifuge')) {
      box(36, 37, 108, 46);
      box(43, 19, 94, 16);
      box(47, 48, 43, 22);
      stroke(45, 83, 57, 83);
      stroke(123, 83, 135, 83);
      for (double x = 104; x <= 130; x += 13) {
        c.drawCircle(Offset(x, 59), 4, p);
      }
      p.color = const Color(0xff92dfb6);
      stroke(54, 59, 81, 59);
    } else if (name.contains('analyzer') || name.contains('analyser')) {
      box(41, 13, 98, 72);
      box(48, 21, 40, 55);
      box(95, 21, 36, 27);
      stroke(106, 48, 106, 67);
      stroke(111, 48, 111, 67);
      stroke(100, 76, 123, 76);
      for (double x = 56; x <= 80; x += 8) {
        box(x, 44, 5, 24);
        stroke(x - 1, 42, x + 6, 42);
      }
      p.color = const Color(0xff92dfb6);
      stroke(101, 28, 120, 28);
      stroke(101, 34, 124, 34);
      stroke(101, 40, 116, 40);
    } else if (name.contains('pump')) {
      box(66, 8, 48, 80);
      box(72, 15, 36, 22);
      for (double i = 78; i < 108; i += 12) {
        for (double y = 46; y < 72; y += 10) {
          c.drawCircle(Offset(i, y), 2, p);
        }
      }
      stroke(74, 78, 106, 78);
      c.drawPath(
        Path()
          ..moveTo(90, 88)
          ..cubicTo(90, 100, 135, 98, 135, 72)
          ..lineTo(135, 22),
        p,
      );
    } else {
      box(38, 12, 104, 62);
      box(44, 18, 78, 50);
      stroke(80, 74, 80, 86);
      stroke(100, 74, 100, 86);
      stroke(64, 86, 116, 86);
      c.drawCircle(const Offset(132, 58), 4, p);
      for (double i = 23; i < 47; i += 7) {
        stroke(129, i, 135, i);
      }
      p.color = const Color(0xff92dfb6);
      c.drawPath(
        Path()
          ..moveTo(49, 39)
          ..lineTo(60, 39)
          ..lineTo(64, 33)
          ..lineTo(68, 45)
          ..lineTo(73, 24)
          ..lineTo(79, 51)
          ..lineTo(84, 39)
          ..lineTo(96, 39)
          ..lineTo(100, 35)
          ..lineTo(104, 39)
          ..lineTo(116, 39),
        p,
      );
      c.drawPath(
        Path()
          ..moveTo(50, 58)
          ..relativeCubicTo(6, -16, 11, 16, 17, 0)
          ..relativeCubicTo(6, -16, 11, 16, 17, 0)
          ..relativeCubicTo(6, -16, 11, 16, 17, 0),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(Instrument old) => name != old.name;
}

Widget diagram(String name) => ColoredBox(
  color: navy,
  child: Center(
    child: CustomPaint(
      size: const Size(216, 120),
      painter: Instrument(name.toLowerCase()),
    ),
  ),
);
