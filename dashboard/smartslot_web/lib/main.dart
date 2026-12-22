import 'dart:async';
import 'package:flutter/material.dart';
import 'analytics_page.dart';
import 'api.dart';
import 'live_page.dart';
import 'theme.dart';

void main() => runApp(const SmartSlotApp());

class SmartSlotApp extends StatelessWidget {
  const SmartSlotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SmartSlot',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _Header(
            tab: _tab,
            onTab: (i) => setState(() => _tab = i),
          ),
          Expanded(
            child: IndexedStack(index: _tab, children: const [LivePage(), AnalyticsPage()]),
          ),
        ]),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onTab;
  const _Header({required this.tab, required this.onTab});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 12,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: const LinearGradient(colors: [P.accent, P.free]),
              ),
              child: const Text('S',
                  style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 14),
            const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SmartSlot',
                  style: TextStyle(color: P.text, fontSize: 22, fontWeight: FontWeight.w800)),
              Text('Smart parking guidance  ·  SDG 11 Sustainable Cities',
                  style: TextStyle(color: P.muted, fontSize: 12)),
            ]),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            _Tabs(tab: tab, onTab: onTab),
            const SizedBox(width: 16),
            const _Clock(),
          ]),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onTab;
  const _Tabs({required this.tab, required this.onTab});

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String text) {
      final on = tab == i;
      return GestureDetector(
        onTap: () => onTab(i),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: on ? P.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: on ? Colors.white : P.muted),
              const SizedBox(width: 8),
              Text(text,
                  style: TextStyle(color: on ? Colors.white : P.muted, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: P.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: P.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        item(0, Icons.sensors_rounded, 'Live'),
        item(1, Icons.insights_rounded, 'Analytics'),
      ]),
    );
  }
}

/// Local clock + demo-mode badge.
class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _t;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String two(int v) => v.toString().padLeft(2, '0');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (demoMode)
        Container(
          margin: const EdgeInsets.only(right: 12),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: P.warn.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(99),
          ),
          child: const Text('DEMO DATA',
              style: TextStyle(color: P.warn, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
        ),
      const Icon(Icons.schedule_rounded, color: P.muted, size: 18),
      const SizedBox(width: 6),
      Text('${two(_now.hour)}:${two(_now.minute)}:${two(_now.second)}',
          style: const TextStyle(color: P.text, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
    ]);
  }
}
