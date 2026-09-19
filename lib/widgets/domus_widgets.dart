import 'package:flutter/material.dart';

import '../theme/domus_theme.dart';

/// Logo/ícone SVG do Domus — arco dourado + ponto índigo.
/// Corresponde ao SVG do mockup (viewBox 32×32).
class DomusLogo extends StatelessWidget {
  const DomusLogo({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _DomusLogoPainter(),
    );
  }
}

class _DomusLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 32.0;
    canvas.scale(scale, scale);

    // Arco âmbar
    final arcPaint = Paint()
      ..color = DomusColors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final arcPath = Path();
    // M6 26H26V16C26 10.477 21.523 6 16 6C10.477 6 6 10.477 6 16V26Z
    arcPath.moveTo(6, 26);
    arcPath.lineTo(26, 26);
    arcPath.lineTo(26, 16);
    arcPath.cubicTo(26, 10.477, 21.523, 6, 16, 6);
    arcPath.cubicTo(10.477, 6, 6, 10.477, 6, 16);
    arcPath.lineTo(6, 26);
    arcPath.close();
    canvas.drawPath(arcPath, arcPaint);

    // Linha vertical âmbar
    final linePaint = Paint()
      ..color = DomusColors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(16, 6), const Offset(16, 13), linePaint);

    // Círculo índigo
    final dotPaint = Paint()
      ..color = DomusColors.indigo
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(16, 20), 3, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Ícone Google SVG — os 4 paths coloridos canônicos (20×20).
class GoogleIcon extends StatelessWidget {
  const GoogleIcon({super.key, this.size = 20, this.opacity = 1.0});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: CustomPaint(
        size: Size(size, size),
        painter: _GoogleIconPainter(),
      ),
    );
  }
}

class _GoogleIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 20.0;
    canvas.scale(scale, scale);


    // Azul

    final p1 = Path();
    p1.moveTo(18.75, 10.19);
    p1.lineTo(10.18, 10.19);
    p1.lineTo(10.18, 11.65);
    p1.lineTo(15.1, 11.65);
    p1.cubicTo(14.9, 12.46, 14.47, 13.68, 13.27, 14.49);
    p1.lineTo(13.26, 14.6);
    p1.lineTo(15.91, 16.61);
    p1.lineTo(16.09, 16.63);
    p1.cubicTo(17.78, 15.1, 18.75, 12.86, 18.75, 10.19);
    p1.close();
    canvas.drawPath(p1, Paint()..color = const Color(0xFF4285F4));

    // Verde
    final p2 = Path();
    p2.moveTo(10.18, 18.75);
    p2.cubicTo(12.59, 18.75, 14.61, 17.97, 16.09, 16.63);
    p2.lineTo(13.27, 14.49);
    p2.cubicTo(12.52, 15.01, 11.51, 15.37, 10.18, 15.37);
    p2.cubicTo(7.82, 15.37, 5.81, 13.84, 5.10, 11.73);
    p2.lineTo(4.99, 11.74);
    p2.lineTo(2.24, 13.83);
    p2.lineTo(2.20, 13.93);
    p2.cubicTo(3.67, 16.79, 6.69, 18.75, 10.18, 18.75);
    p2.close();
    canvas.drawPath(p2, Paint()..color = const Color(0xFF34A853));

    // Amarelo
    final p3 = Path();
    p3.moveTo(5.10, 11.73);
    p3.cubicTo(4.91, 11.19, 4.80, 10.60, 4.80, 10.0);
    p3.cubicTo(4.80, 9.40, 4.91, 8.81, 5.09, 8.27);
    p3.lineTo(5.09, 8.15);
    p3.lineTo(2.29, 6.03);
    p3.lineTo(2.20, 6.07);
    p3.cubicTo(1.60, 7.26, 1.25, 8.59, 1.25, 10.0);
    p3.cubicTo(1.25, 11.41, 1.60, 12.74, 2.20, 13.93);
    p3.lineTo(5.10, 11.73);
    p3.close();
    canvas.drawPath(p3, Paint()..color = const Color(0xFFFBBC05));

    // Vermelho
    final p4 = Path();
    p4.moveTo(10.18, 4.63);
    p4.cubicTo(11.86, 4.63, 12.99, 5.34, 13.63, 5.94);
    p4.lineTo(16.15, 3.53);
    p4.cubicTo(14.60, 2.12, 12.59, 1.25, 10.18, 1.25);
    p4.cubicTo(6.69, 1.25, 3.67, 3.21, 2.20, 6.07);
    p4.lineTo(5.09, 8.27);
    p4.cubicTo(5.81, 6.16, 7.82, 4.63, 10.18, 4.63);
    p4.close();
    canvas.drawPath(p4, Paint()..color = const Color(0xFFEB4335));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Botão Google padronizado, conforme o mockup.
class GoogleButton extends StatelessWidget {
  const GoogleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.enabled = true,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool enabled;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final active = enabled && !loading && onPressed != null;
    return SizedBox(
      height: 52,
      child: Material(
        color: active
            ? Colors.white.withAlpha(10)
            : Colors.white.withAlpha(10),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: active ? onPressed : null,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: DomusColors.border),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GoogleIcon(opacity: active ? 1.0 : 0.5),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    fontFamily: 'Outfit',
                    color: active
                        ? Colors.white.withAlpha(230)
                        : Colors.white.withAlpha(115),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Divisor "Ou" entre métodos de login.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider(color: DomusColors.border, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'Ou',
            style: const TextStyle(fontSize: 13, color: DomusColors.textMuted),
          ),
        ),
        const Expanded(child: Divider(color: DomusColors.border, height: 1)),
      ],
    );
  }
}

/// Campo de texto padronizado com label e indicador de obrigatório.
class DomusTextField extends StatefulWidget {
  const DomusTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.obscureText = false,
    this.required = true,
    this.textInputAction,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool required;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  State<DomusTextField> createState() => _DomusTextFieldState();
}

class _DomusTextFieldState extends State<DomusTextField> {
  late bool _obscure;

  @override
  void initState() {
    super.initState();
    _obscure = widget.obscureText;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            text: widget.label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: DomusColors.textSecondary,
              fontFamily: 'Outfit',
            ),
            children: widget.required
                ? const [TextSpan(text: '*', style: TextStyle(color: DomusColors.error))]
                : [],
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: widget.controller,
          keyboardType: widget.keyboardType,
          obscureText: _obscure,
          textInputAction: widget.textInputAction,
          onSubmitted: widget.onSubmitted,
          style: const TextStyle(fontSize: 15, color: DomusColors.textPrimary),
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: const TextStyle(color: DomusColors.textMuted),
            suffixIcon: widget.obscureText
                ? IconButton(
                    icon: Icon(
                      _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      color: DomusColors.textMuted,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

/// Banner de erro inline.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: DomusColors.errorSubtle,
        border: Border.all(color: DomusColors.error.withAlpha(64)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: DomusColors.error, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 13, color: DomusColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Botão de voltar com seta e texto.
class BackToLoginButton extends StatelessWidget {
  const BackToLoginButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.chevron_left, color: DomusColors.textSecondary, size: 20),
          SizedBox(width: 4),
          Text(
            'Voltar ao login',
            style: TextStyle(fontSize: 14, color: DomusColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
