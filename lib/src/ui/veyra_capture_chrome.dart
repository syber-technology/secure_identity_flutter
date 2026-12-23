import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models.dart';
import '../widgets.dart' show documentFrameForSize, faceFrameForSize;
import 'veyra_theme.dart';

const _alignedGreen = Color(0xff22c55e);

/// Option C camera guide for document surfaces: rounded L-corners that turn
/// bright green (#22C55E) when aligned, keeping geometry bound to
/// [documentFrameForSize] so capture cropping and guidance stay exact.
class VeyraDocumentGuidePainter extends CustomPainter {
  final CaptureKind kind;
  final bool accepted;
  final double progress;
  final Color primaryColor;
  final Color maskColor;
  final Color guideColor;
  final double borderRadius;

  VeyraDocumentGuidePainter({
    required this.kind,
    required this.accepted,
    required this.progress,
    required this.primaryColor,
    required this.maskColor,
    required this.guideColor,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final frame = documentFrameForSize(size, kind);
    final radius = Radius.circular(borderRadius.clamp(10.0, 20.0));
    final rrect = RRect.fromRectAndRadius(frame, radius);
    final path = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = maskColor);

    final edge = accepted ? _alignedGreen : guideColor;
    canvas.drawRRect(
        rrect,
        Paint()
          ..color = edge.withValues(alpha: accepted ? .55 : .28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);

    // Option C rounded L-brackets around the document frame.
    final outer = frame.inflate(math.min(18, frame.width * .05));
    final arm = math.min(outer.width, outer.height) * .15;
    const cornerR = 10.0;
    final bracket = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(outer.left, outer.top + arm)
        ..lineTo(outer.left, outer.top + cornerR)
        ..quadraticBezierTo(
            outer.left, outer.top, outer.left + cornerR, outer.top)
        ..lineTo(outer.left + arm, outer.top),
      bracket,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(outer.right - arm, outer.top)
        ..lineTo(outer.right - cornerR, outer.top)
        ..quadraticBezierTo(
            outer.right, outer.top, outer.right, outer.top + cornerR)
        ..lineTo(outer.right, outer.top + arm),
      bracket,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(outer.left, outer.bottom - arm)
        ..lineTo(outer.left, outer.bottom - cornerR)
        ..quadraticBezierTo(
            outer.left, outer.bottom, outer.left + cornerR, outer.bottom)
        ..lineTo(outer.left + arm, outer.bottom),
      bracket,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(outer.right - arm, outer.bottom)
        ..lineTo(outer.right - cornerR, outer.bottom)
        ..quadraticBezierTo(
            outer.right, outer.bottom, outer.right, outer.bottom - cornerR)
        ..lineTo(outer.right, outer.bottom - arm),
      bracket,
    );

    final cue = Paint()
      ..color = Colors.white.withValues(alpha: .32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final inset = frame.deflate(frame.width * .06);
    if (kind == CaptureKind.nationalIdBack) {
      for (final f in const [.70, .80, .90]) {
        final y = inset.top + inset.height * f;
        canvas.drawLine(Offset(inset.left, y), Offset(inset.right, y), cue);
      }
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(inset.left, inset.top + inset.height * .08,
              inset.width * .24, inset.height * .48),
          const Radius.circular(6),
        ),
        cue,
      );
      final textStart = inset.left + inset.width * .33;
      for (final f in const [.18, .31, .44]) {
        final y = inset.top + inset.height * f;
        canvas.drawLine(Offset(textStart, y), Offset(inset.right, y), cue);
      }
      if (kind == CaptureKind.passport) {
        for (final f in const [.74, .85]) {
          final y = inset.top + inset.height * f;
          canvas.drawLine(Offset(inset.left, y), Offset(inset.right, y), cue);
        }
      }
    }
    if (progress > 0 && !accepted) {
      canvas.drawRRect(
          rrect,
          Paint()
            ..color = _alignedGreen.withValues(alpha: (progress * .9).clamp(.15, .9))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4);
    }
  }

  @override
  bool shouldRepaint(covariant VeyraDocumentGuidePainter o) =>
      kind != o.kind ||
      accepted != o.accepted ||
      progress != o.progress ||
      primaryColor != o.primaryColor ||
      maskColor != o.maskColor ||
      guideColor != o.guideColor ||
      borderRadius != o.borderRadius;
}

/// Blur only the surroundings; the camera stream and evidence are untouched.
class VeyraSelfieBackdropBlur extends StatelessWidget {
  const VeyraSelfieBackdropBlur({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ClipPath(
          clipper: const VeyraOutsideFaceClipper(),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: const SizedBox.expand(),
          ),
        ),
      );
}

class VeyraOutsideFaceClipper extends CustomClipper<Path> {
  const VeyraOutsideFaceClipper();

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(faceFrameForSize(size));

  @override
  bool shouldReclip(covariant VeyraOutsideFaceClipper oldClipper) => false;
}

/// Option C oval selfie guide with client-accent progress arc and optional
/// directional turn arrow badge on the left or right edge.
class VeyraFaceGuidePainter extends CustomPainter {
  final bool accepted;
  final double progress;
  final Color primaryColor;
  final Color onPrimaryColor;
  final Color maskColor;
  final Color guideColor;
  final String? direction; // 'left' | 'right' | null

  VeyraFaceGuidePainter({
    required this.accepted,
    required this.progress,
    required this.primaryColor,
    this.onPrimaryColor = const Color(0xff141210),
    required this.maskColor,
    required this.guideColor,
    this.direction,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final frame = faceFrameForSize(size);
    canvas.drawPath(
        Path()
          ..addRect(Offset.zero & size)
          ..addOval(frame)
          ..fillType = PathFillType.evenOdd,
        Paint()..color = maskColor);
    canvas.drawOval(
      frame,
      Paint()
        ..color = accepted ? _alignedGreen : guideColor.withValues(alpha: .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6,
    );
    if (progress > 0 || accepted) {
      canvas.drawArc(
        frame,
        -math.pi / 2,
        2 * math.pi * (accepted ? 1.0 : progress.clamp(0.05, 1.0)),
        false,
        Paint()
          ..color = accepted ? _alignedGreen : primaryColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.5
          ..strokeCap = StrokeCap.round,
      );
    }
    if (direction == 'left' || direction == 'right') {
      final isRight = direction == 'right';
      final center = Offset(isRight ? frame.right : frame.left, frame.center.dy);
      canvas.drawCircle(center, 18, Paint()..color = primaryColor);
      final arrow = Paint()
        ..color = onPrimaryColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final dir = isRight ? 1.0 : -1.0;
      canvas.drawLine(
          center.translate(-6 * dir, 0), center.translate(6 * dir, 0), arrow);
      canvas.drawLine(
          center.translate(1 * dir, -5), center.translate(6 * dir, 0), arrow);
      canvas.drawLine(
          center.translate(1 * dir, 5), center.translate(6 * dir, 0), arrow);
    }
  }

  @override
  bool shouldRepaint(covariant VeyraFaceGuidePainter o) =>
      accepted != o.accepted ||
      progress != o.progress ||
      primaryColor != o.primaryColor ||
      onPrimaryColor != o.onPrimaryColor ||
      maskColor != o.maskColor ||
      guideColor != o.guideColor ||
      direction != o.direction;
}

/// Title shown at the top of camera screens.
class VeyraCameraTitle extends StatelessWidget {
  final String text;
  final Color color;
  const VeyraCameraTitle({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Text(
        text,
        textAlign: TextAlign.center,
        style:
            TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w700),
      );
}

/// Option C status pill over the camera frame.
class VeyraHintPill extends StatelessWidget {
  final VeyraTheme theme;
  final String text;
  final bool success;
  const VeyraHintPill(
      {super.key,
      required this.theme,
      required this.text,
      this.success = false});

  @override
  Widget build(BuildContext context) {
    final fill = success
        ? const Color(0xeb16a34a)
        : const Color(0xb8141210);
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: theme.fontFamily,
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Option C live 3-chip document capture readiness bar (In frame, No glare, Sharp/Focusing).
class VeyraDocumentStatusChips extends StatelessWidget {
  final VeyraTheme theme;
  final bool inFrame;
  final bool noGlare;
  final bool sharp;
  const VeyraDocumentStatusChips({
    super.key,
    required this.theme,
    required this.inFrame,
    required this.noGlare,
    required this.sharp,
  });

  @override
  Widget build(BuildContext context) {
    final chips = [
      (inFrame, theme.t('In frame', 'داخل الإطار')),
      (noGlare, theme.t('No glare', 'بدون وهج')),
      (
        sharp,
        sharp
            ? theme.t('Sharp', 'واضح')
            : theme.t('Focusing', 'جارٍ التركيز'),
      ),
    ];
    return Semantics(
      liveRegion: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (ok, label) in chips)
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: ok
                    ? const Color(0xd916a34a)
                    : const Color(0xb8141210),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: ok
                      ? const Color(0xff4ade80).withValues(alpha: .5)
                      : Colors.white.withValues(alpha: .16),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    ok ? Icons.check_rounded : Icons.schedule_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: theme.fontFamily,
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Round shutter button in the client's accent color.
class VeyraShutterButton extends StatelessWidget {
  final VeyraTheme theme;
  final VoidCallback? onPressed;
  final String semanticLabel;
  const VeyraShutterButton({
    super.key,
    required this.theme,
    required this.onPressed,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final ring = theme.foreground;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onPressed,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: enabled ? 1 : .45,
          child: Container(
            width: 78,
            height: 78,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ring, width: 3),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Option C liveness instruction block: single-line bold prompt + 4 move chips.
class VeyraLivenessPrompt extends StatelessWidget {
  final VeyraTheme theme;
  final String instruction;
  final int? step;
  final int total;
  const VeyraLivenessPrompt({
    super.key,
    required this.theme,
    required this.instruction,
    this.step,
    this.total = 4,
  });

  @override
  Widget build(BuildContext context) {
    final chips = [
      theme.t('Look straight', 'انظر للأمام'),
      theme.t('Turn left', 'استدر يسارًا'),
      theme.t('Turn right', 'استدر يمينًا'),
      theme.t('Blink', 'ارمش'),
    ];
    final currentIdx = step != null ? (step! - 1).clamp(0, chips.length - 1) : 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(instruction,
              textAlign: TextAlign.center,
              style: theme.heading
                  .copyWith(fontSize: 22, shadows: _legibilityShadows)),
        ),
        if (step != null) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < chips.length; i++)
                _MoveChip(
                  label: chips[i],
                  done: i < currentIdx,
                  active: i == currentIdx,
                  theme: theme,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MoveChip extends StatelessWidget {
  final String label;
  final bool done;
  final bool active;
  final VeyraTheme theme;
  const _MoveChip({
    required this.label,
    required this.done,
    required this.active,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final bg = done
        ? const Color(0xffdcfce7)
        : active
            ? theme.primary
            : Colors.white.withValues(alpha: .16);
    final fg = done
        ? const Color(0xff15803d)
        : active
            ? theme.onPrimary
            : Colors.white.withValues(alpha: .85);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (done) ...[
            Icon(Icons.check_rounded, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: TextStyle(
                  color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Soft dark halo keeping overlay text legible over a live camera scene.
const _legibilityShadows = [
  Shadow(color: Color(0xcc000000), blurRadius: 12),
  Shadow(color: Color(0x99000000), blurRadius: 3),
];
