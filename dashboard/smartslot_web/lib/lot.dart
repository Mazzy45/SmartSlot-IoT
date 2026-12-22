import 'package:flutter/material.dart';
import 'theme.dart';

/// Top-down drawing of the car park: Zone A | lane | Zone B, gate at the bottom.
class ParkingLot extends StatelessWidget {
  final Map<String, dynamic> s; // device status
  final bool guided;
  const ParkingLot({super.key, required this.s, required this.guided});

  bool _occ(String b) => s[b] == true;

  @override
  Widget build(BuildContext context) {
    final rec = (s['recommended_zone'] ?? '').toString();
    final gateOpen = s['barrier'] == 'OPEN';
    final waiting = s['car_waiting'] == true;
    final state = (s['state'] ?? '').toString();

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      decoration: BoxDecoration(
        color: P.asphalt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: P.border),
      ),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: _Zone(
              name: 'A',
              arrow: Icons.arrow_back_rounded,
              bays: const ['A1', 'A2'],
              occ: _occ,
              highlight: guided && rec == 'A',
            ),
          ),
          const _Lane(),
          Expanded(
            child: _Zone(
              name: 'B',
              arrow: Icons.arrow_forward_rounded,
              bays: const ['B1', 'B2'],
              occ: _occ,
              highlight: guided && rec == 'B',
            ),
          ),
        ]),
        const SizedBox(height: 14),
        _Gate(open: gateOpen, waiting: waiting, exiting: state == 'EXIT_PASS'),
      ]),
    );
  }
}

class _Zone extends StatelessWidget {
  final String name;
  final IconData arrow;
  final List<String> bays;
  final bool Function(String) occ;
  final bool highlight;
  const _Zone({
    required this.name,
    required this.arrow,
    required this.bays,
    required this.occ,
    required this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    final free = bays.where((b) => !occ(b)).length;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? P.accent.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: highlight ? P.accent : Colors.transparent, width: 2),
        boxShadow: highlight
            ? [BoxShadow(color: P.accent.withValues(alpha: 0.35), blurRadius: 24, spreadRadius: 1)]
            : const [],
      ),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (name == 'A') Icon(arrow, color: highlight ? P.accent : P.muted, size: 18),
          const SizedBox(width: 4),
          Text('ZONE $name',
              style: TextStyle(
                  color: highlight ? P.accent : P.text, fontWeight: FontWeight.w800, letterSpacing: 2)),
          const SizedBox(width: 4),
          if (name == 'B') Icon(arrow, color: highlight ? P.accent : P.muted, size: 18),
        ]),
        const SizedBox(height: 2),
        Text(highlight ? 'Recommended  ·  $free free' : '$free free',
            style: TextStyle(color: highlight ? P.accent : P.muted, fontSize: 12)),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final b in bays) _Bay(name: b, occupied: occ(b)),
        ]),
      ]),
    );
  }
}

class _Bay extends StatelessWidget {
  final String name;
  final bool occupied;
  const _Bay({required this.name, required this.occupied});

  @override
  Widget build(BuildContext context) {
    final c = occupied ? P.busy : P.free;
    const line = BorderSide(color: Color(0xFFCBD5E1), width: 2);
    return Tooltip(
      message: '$name: ${occupied ? 'occupied' : 'free'}',
      child: Container(
        width: 86,
        height: 138,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: const BoxDecoration(border: Border(left: line, right: line, top: line)),
        child: Column(children: [
          const SizedBox(height: 8),
          Text(name, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 16)),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              transitionBuilder: (child, a) => SlideTransition(
                position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(a),
                child: FadeTransition(opacity: a, child: child),
              ),
              child: occupied
                  ? const _CarTop(key: ValueKey('car'))
                  : Center(
                      key: const ValueKey('free'),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.local_parking_rounded, color: P.free.withValues(alpha: 0.35), size: 34),
                        const Text('FREE',
                            style: TextStyle(
                                color: P.free, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 2)),
                      ]),
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Simple top view of a car.
class _CarTop extends StatelessWidget {
  const _CarTop({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 46,
        height: 82,
        decoration: BoxDecoration(
          color: P.busy,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [BoxShadow(color: P.busy.withValues(alpha: 0.4), blurRadius: 14)],
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _glass(16),
          Container(width: 34, height: 22, decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(5))),
          _glass(12),
        ]),
      ),
    );
  }

  Widget _glass(double h) => Container(
        width: 34,
        height: h,
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(5),
        ),
      );
}

class _Lane extends StatelessWidget {
  const _Lane();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 34,
      height: 200,
      child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (var i = 0; i < 6; i++)
          Container(width: 4, height: 16, decoration: BoxDecoration(
            color: P.warn.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(2))),
      ]),
    );
  }
}

/// Gate at the bottom: barrier arm swings up when open.
class _Gate extends StatelessWidget {
  final bool open;
  final bool waiting;
  final bool exiting;
  const _Gate({required this.open, required this.waiting, required this.exiting});

  @override
  Widget build(BuildContext context) {
    final label = exiting
        ? 'Car exiting'
        : open
            ? 'Gate open'
            : waiting
                ? 'Car waiting at gate'
                : 'Gate closed';
    final color = open ? P.warn : (waiting ? P.info : P.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Text('ENTRY / EXIT',
            style: TextStyle(color: P.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 2)),
        const SizedBox(width: 16),
        Container(width: 10, height: 26, decoration: BoxDecoration(
          color: const Color(0xFF64748B), borderRadius: BorderRadius.circular(3))),
        SizedBox(
          width: 120,
          height: 40,
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedRotation(
              turns: open ? -0.20 : 0,
              alignment: Alignment.centerLeft,
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOutBack,
              child: Container(
                width: 110,
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: const LinearGradient(
                    colors: [P.busy, Colors.white, P.busy, Colors.white, P.busy, Colors.white],
                    stops: [0, 0.2, 0.4, 0.6, 0.8, 1],
                    tileMode: TileMode.repeated,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        AnimatedOpacity(
          opacity: waiting || exiting ? 1 : 0.15,
          duration: const Duration(milliseconds: 300),
          child: Icon(exiting ? Icons.logout_rounded : Icons.directions_car_rounded,
              color: waiting || exiting ? P.info : P.muted, size: 26),
        ),
        const Spacer(),
        Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
