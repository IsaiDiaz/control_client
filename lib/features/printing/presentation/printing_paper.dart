import 'package:flutter/material.dart';

typedef Paper = ({String name, Color? color});

Paper paperFor(String category, String? copy) => switch (category) {
  'SOBRES' => (name: 'Ocre', color: const Color(0xffdba251)),
  'ORIGINAL' => (name: 'Blanco', color: Colors.white),
  'PREGUNTAS' => (name: 'Gris', color: const Color(0xffccd1d7)),
  _ => switch (copy) {
    'AMARILLO' => (name: 'Amarillo', color: const Color(0xfff8dd75)),
    'VERDE' => (name: 'Verde', color: const Color(0xff9ad6a7)),
    'CELESTE' => (name: 'Celeste', color: const Color(0xff9ddaf5)),
    'ROSADO' => (name: 'Rosado', color: const Color(0xfff7b6c9)),
    _ => (name: 'Sin datos', color: null),
  },
};

class PaperSample extends StatelessWidget {
  const PaperSample(this.paper, {super.key});
  final Paper paper;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (paper.color != null) ...[
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: Colors.blueGrey),
            color: paper.color,
          ),
        ),
        const SizedBox(width: 6),
      ],
      Flexible(child: Text(paper.name)),
    ],
  );
}

class PaperArt extends CustomPainter {
  const PaperArt(this.category, this.color);
  final String category;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 80, size.height / 70);
    final ink = Paint()
      ..color = const Color(0xff455362)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    void box(Rect rect, Color? fill, [double radius = 0]) {
      final r = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      if (fill != null) canvas.drawRRect(r, Paint()..color = fill);
      canvas.drawRRect(r, ink);
    }

    void line(double x, double y, double end) =>
        canvas.drawLine(Offset(x, y), Offset(end, y), ink);
    void form() {
      box(const Rect.fromLTWH(16, 5, 48, 58), color, 3);
      line(23, 13, 43);
      line(48, 13, 57);
      line(23, 18, 57);
      for (double y = 26; y <= 48; y += 11) {
        box(Rect.fromLTWH(23, y, 5, 5), null);
        line(33, y + 2, 57);
      }
    }

    switch (category) {
      case 'SOBRES':
        box(const Rect.fromLTWH(3, 11, 74, 48), color, 4);
        canvas.drawPath(
          Path()
            ..moveTo(5, 57)
            ..lineTo(31, 34)
            ..moveTo(75, 57)
            ..lineTo(49, 34),
          ink,
        );
        final flap = Path()
          ..moveTo(4, 13)
          ..lineTo(37, 40)
          ..quadraticBezierTo(40, 42, 43, 40)
          ..lineTo(76, 13)
          ..lineTo(73, 11)
          ..lineTo(7, 11)
          ..close();
        canvas.drawPath(flap, Paint()..color = const Color(0xfff3c47e));
        canvas.drawPath(flap, ink);
      case 'PREGUNTAS':
        box(const Rect.fromLTWH(14, 6, 52, 58), Colors.white);
        box(const Rect.fromLTWH(12, 3, 52, 57), color);
        canvas.drawLine(const Offset(19, 3), const Offset(19, 60), ink);
        line(10, 16, 15);
        line(10, 46, 15);
        line(27, 16, 55);
        line(27, 21, 47);
        line(27, 50, 55);
        final question = TextPainter(
          text: TextSpan(
            text: '?',
            style: TextStyle(
              fontFamily: 'Roboto',
              color: ink.color,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        question.paint(
          canvas,
          Offset(41 - question.width / 2, 34 - question.height / 2),
        );
        question.dispose();
      default:
        if (category == 'COPIA') {
          canvas.save();
          canvas.translate(46, 37);
          canvas.rotate(.122);
          canvas.translate(-40, -34);
          form();
          canvas.restore();
          canvas.translate(-5, -1);
        }
        form();
    }
  }

  @override
  bool shouldRepaint(PaperArt oldDelegate) =>
      category != oldDelegate.category || color != oldDelegate.color;
}
