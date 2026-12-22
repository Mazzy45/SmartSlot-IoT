import 'dart:math';
import 'package:flutter/material.dart';
import 'theme.dart';

/// Rounded dark card with an icon + title header. Frames every block.
class Panel extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;
  final Color iconColor;
  const Panel({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
    this.iconColor = P.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: P.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: P.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconBadge(icon: icon, color: iconColor, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(title,
                style: const TextStyle(color: P.text, fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          if (trailing != null) trailing!,
        ]),
        const SizedBox(height: 18),
        child,
      ]),
    );
  }
}

/// Icon inside a softly tinted rounded square.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge({super.key, required this.icon, required this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: color, size: size * 0.55),
    );
  }
}

/// Small KPI tile: tinted icon, big value, label.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = P.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: P.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: P.border),
      ),
      child: Row(children: [
        IconBadge(icon: icon, color: color),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(value,
                  key: ValueKey(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: P.text, fontSize: 20, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: P.muted, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

/// Coloured pill with a dot, e.g. "ONLINE".
class StatusPill extends StatelessWidget {
  final String text;
  final Color color;
  final bool pulse;
  const StatusPill({super.key, required this.text, required this.color, this.pulse = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        pulse ? PulseDot(color: color) : Icon(Icons.circle, size: 10, color: color),
        const SizedBox(width: 8),
        Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1)),
      ]),
    );
  }
}

/// Dot that gently pulses: shows the data is live.
class PulseDot extends StatefulWidget {
  final Color color;
  const PulseDot({super.key, required this.color});

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 1.0).animate(_c),
      child: Icon(Icons.circle, size: 10, color: widget.color),
    );
  }
}

/// Ring gauge: fraction of free bays, number in the middle.
class RingGauge extends StatelessWidget {
  final int free;
  final int total;
  final double size;
  const RingGauge({super.key, required this.free, required this.total, this.size = 170});

  @override
  Widget build(BuildContext context) {
    final frac = total == 0 ? 0.0 : free / total;
    final color = free == 0 ? P.busy : (free == 1 ? P.warn : P.free);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: frac),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v, color),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$free',
                  style: TextStyle(color: color, fontSize: size * 0.30, fontWeight: FontWeight.w800, height: 1)),
              Text('of $total free', style: const TextStyle(color: P.muted, fontSize: 13)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double frac;
  final Color color;
  _RingPainter(this.frac, this.color);

  @override
  void paint(Canvas canvas, Size s) {
    const w = 14.0;
    final rect = Rect.fromLTWH(w / 2, w / 2, s.width - w, s.height - w);
    final track = Paint()
      ..color = P.surface2
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * pi, false, track);
    if (frac > 0) canvas.drawArc(rect, -pi / 2, 2 * pi * frac, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.frac != frac || old.color != color;
}

/// Copy of the OLED sign face: arrow eyes point to the recommended zone.
/// mode: 'A' (◄◄), 'B' (►►), 'OFF' (◄►, guidance off), 'FULL' (X eyes, sad mouth).
class SignFace extends StatelessWidget {
  final String mode;
  final String caption;
  const SignFace({super.key, required this.mode, required this.caption});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF3A4766), width: 3),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 200, height: 100, child: CustomPaint(painter: _FacePainter(mode))),
        const SizedBox(height: 6),
        Text(caption,
            style: const TextStyle(
                color: P.oled, fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 2)),
      ]),
    );
  }
}

class _FacePainter extends CustomPainter {
  final String mode;
  _FacePainter(this.mode);

  @override
  void paint(Canvas c, Size s) {
    final fill = Paint()..color = P.oled;
    final line = Paint()
      ..color = P.oled
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final ey = s.height * 0.36;
    final ew = s.width * 0.16;
    final eh = s.height * 0.36;
    final lx = s.width * 0.32;
    final rx = s.width * 0.68;

    void arrow(double cx, bool left) {
      final p = Path();
      if (left) {
        p.moveTo(cx - ew / 2, ey);
        p.lineTo(cx + ew / 2, ey - eh / 2);
        p.lineTo(cx + ew / 2, ey + eh / 2);
      } else {
        p.moveTo(cx + ew / 2, ey);
        p.lineTo(cx - ew / 2, ey - eh / 2);
        p.lineTo(cx - ew / 2, ey + eh / 2);
      }
      p.close();
      c.drawPath(p, fill);
    }

    void cross(double cx) {
      final d = ew * 0.45;
      c.drawLine(Offset(cx - d, ey - d), Offset(cx + d, ey + d), line);
      c.drawLine(Offset(cx - d, ey + d), Offset(cx + d, ey - d), line);
    }

    switch (mode) {
      case 'A':
        arrow(lx, true);
        arrow(rx, true);
        break;
      case 'B':
        arrow(lx, false);
        arrow(rx, false);
        break;
      case 'FULL':
        cross(lx);
        cross(rx);
        break;
      default:
        arrow(lx, true);
        arrow(rx, false);
    }

    final mw = s.width * 0.30;
    if (mode == 'FULL') {
      final r = Rect.fromCenter(center: Offset(s.width / 2, s.height * 0.92), width: mw, height: s.height * 0.32);
      c.drawArc(r, pi * 1.15, pi * 0.7, false, line); // frown
    } else {
      final r = Rect.fromCenter(center: Offset(s.width / 2, s.height * 0.62), width: mw, height: s.height * 0.32);
      c.drawArc(r, pi * 0.15, pi * 0.7, false, line); // smile
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.mode != mode;
}

/// Horizontal progress bar with label and value, animates on change.
class HBar extends StatelessWidget {
  final String label;
  final double value; // 0..max
  final double max;
  final String text;
  final Color color;
  const HBar({
    super.key,
    required this.label,
    required this.value,
    required this.text,
    this.max = 100,
    this.color = P.accent,
  });

  @override
  Widget build(BuildContext context) {
    final frac = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        SizedBox(
            width: 92,
            child: Text(label, style: const TextStyle(color: P.text, fontWeight: FontWeight.w600, fontSize: 13))),
        Expanded(
          child: Container(
            height: 14,
            decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(99)),
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: frac),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => FractionallySizedBox(
                widthFactor: v,
                child: Container(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 70,
          child: Text(text,
              textAlign: TextAlign.right,
              style: const TextStyle(color: P.muted, fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

/// Small legend item for charts.
class LegendDot extends StatelessWidget {
  final Color color;
  final String text;
  final bool dashed;
  const LegendDot({super.key, required this.color, required this.text, this.dashed = false});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 16,
        height: 4,
        decoration: BoxDecoration(
          color: dashed ? Colors.transparent : color,
          borderRadius: BorderRadius.circular(2),
          border: dashed ? Border.all(color: color, width: 1.5) : null,
        ),
      ),
      const SizedBox(width: 6),
      Text(text, style: const TextStyle(color: P.muted, fontSize: 12)),
    ]);
  }
}

/// Lays children side by side on wide screens, stacked on narrow ones.
class ResponsiveRow extends StatelessWidget {
  final List<Widget> children;
  final List<int> flex;
  final bool wide;
  final double gap;
  const ResponsiveRow({
    super.key,
    required this.children,
    required this.flex,
    required this.wide,
    this.gap = 16,
  });

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) out.add(SizedBox(width: gap, height: gap));
      out.add(wide ? Expanded(flex: flex[i], child: children[i]) : children[i]);
    }
    return wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: out)
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

Color alertColor(String level) {
  switch (level) {
    case 'critical':
      return P.busy;
    case 'warning':
      return P.warn;
    default:
      return P.info;
  }
}

IconData alertIcon(String level) {
  switch (level) {
    case 'critical':
      return Icons.error_outline;
    case 'warning':
      return Icons.warning_amber_rounded;
    default:
      return Icons.info_outline;
  }
}

/// "12 s ago", "3 min ago", "2 h ago".
String timeAgo(dynamic iso) {
  final t = DateTime.tryParse(iso?.toString() ?? '');
  if (t == null) return '';
  final d = DateTime.now().toUtc().difference(t.toUtc());
  if (d.inSeconds < 60) return '${max(0, d.inSeconds)} s ago';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

String fmtDuration(dynamic s) {
  if (s == null) return '-';
  final sec = (s as num).toInt();
  if (sec >= 3600) return '${sec ~/ 3600} h ${(sec % 3600) ~/ 60} min';
  return sec >= 60 ? '${sec ~/ 60} min ${sec % 60} s' : '$sec s';
}
