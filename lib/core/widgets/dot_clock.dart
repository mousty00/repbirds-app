import 'package:material_ui/material_ui.dart';

/// Timer a matrice di pallini tondi, come il display di un cronometro da
/// palestra. Disegna cifre e ":" su una griglia 5×7; gli altri caratteri
/// lasciano uno spazio. [height] è l'altezza delle cifre.
class DotClock extends StatelessWidget {
  const DotClock(this.text, {super.key, required this.height, required this.color, this.dimOff = true});

  final String text;
  final double height;
  final Color color;

  /// Mostra anche i pallini spenti, appena accennati, come un vero display.
  final bool dimOff;

  @override
  Widget build(BuildContext context) {
    final pitch = height / _rows;
    var cols = 0;
    for (final ch in text.split('')) {
      cols += _width(ch) + 1;
    }
    if (cols > 0) cols -= 1;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: CustomPaint(
        size: Size(cols * pitch, height),
        painter: _DotPainter(text, pitch, color, dimOff),
      ),
    );
  }
}

const _rows = 7;

int _width(String ch) => ch == ':' ? 1 : 5;

/// Cifre 5×7: ogni riga è una stringa di 5 caratteri, '#' = pallino acceso.
const _glyphs = <String, List<String>>{
  '0': [' ### ', '#   #', '#  ##', '# # #', '##  #', '#   #', ' ### '],
  '1': ['  #  ', ' ##  ', '  #  ', '  #  ', '  #  ', '  #  ', ' ### '],
  '2': [' ### ', '#   #', '    #', '   # ', '  #  ', ' #   ', '#####'],
  '3': ['#####', '   # ', '  #  ', '   # ', '    #', '#   #', ' ### '],
  '4': ['   # ', '  ## ', ' # # ', '#  # ', '#####', '   # ', '   # '],
  '5': ['#####', '#    ', '#### ', '    #', '    #', '#   #', ' ### '],
  '6': ['  ## ', ' #   ', '#    ', '#### ', '#   #', '#   #', ' ### '],
  '7': ['#####', '    #', '   # ', '  #  ', ' #   ', ' #   ', ' #   '],
  '8': [' ### ', '#   #', '#   #', ' ### ', '#   #', '#   #', ' ### '],
  '9': [' ### ', '#   #', '#   #', ' ####', '    #', '   # ', ' ##  '],
  ':': [' ', ' ', '#', ' ', '#', ' ', ' '],
};

class _DotPainter extends CustomPainter {
  _DotPainter(this.text, this.pitch, this.color, this.dimOff);

  final String text;
  final double pitch;
  final Color color;
  final bool dimOff;

  @override
  void paint(Canvas canvas, Size size) {
    final on = Paint()..color = color;
    final off = Paint()..color = color.withValues(alpha: 0.1);
    final r = pitch * 0.4;
    var x0 = 0.0;
    for (final ch in text.split('')) {
      final w = _width(ch);
      final glyph = _glyphs[ch];
      for (var row = 0; row < _rows; row++) {
        for (var col = 0; col < w; col++) {
          final lit = glyph != null && glyph[row][col] == '#';
          if (!lit && !dimOff) continue;
          final c = Offset(x0 + col * pitch + pitch / 2, row * pitch + pitch / 2);
          canvas.drawCircle(c, r, lit ? on : off);
        }
      }
      x0 += (w + 1) * pitch;
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.text != text || old.pitch != pitch || old.color != color || old.dimOff != dimOff;
}
