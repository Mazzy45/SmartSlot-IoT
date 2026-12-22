import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'api.dart';
import 'theme.dart';
import 'widgets.dart';

/// Analytics view: KPIs, occupancy trend + EMA + forecast, busy-hours heat strip,
/// bay utilisation, parking duration and the guided-vs-unguided experiment. Polls every 10 s.
class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key});

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  List<dynamic> _occ = [];
  Map<String, dynamic>? _fc;
  Map<String, dynamic>? _an;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _fetch());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    try {
      final occ = await Api.get('/api/occupancy?minutes=60');
      final fc = await Api.get('/api/forecast?horizon=30');
      final an = await Api.get('/api/analytics?hours=24');
      if (!mounted) return;
      setState(() {
        _occ = occ as List<dynamic>;
        _fc = fc as Map<String, dynamic>;
        _an = an as Map<String, dynamic>;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Cannot load analytics from $apiBase\n$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_an == null) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : Panel(
                title: 'No connection',
                icon: Icons.cloud_off_rounded,
                iconColor: P.busy,
                child: Text(_error!, style: const TextStyle(color: P.muted)),
              ),
      );
    }

    final k = (_an!['kpis'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final dur = (_an!['durations'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final toFull = _fc?['minutes_to_full'];

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1000;
      final tileW = wide ? (c.maxWidth - 48 - 5 * 12) / 6 : (c.maxWidth - 48 - 12) / 2;
      final tiles = <Widget>[
        StatTile(label: 'Entries (24 h)', value: '${k['entries'] ?? 0}', icon: Icons.login_rounded, color: P.free),
        StatTile(
            label: 'Avg occupancy (24 h)',
            value: '${k['avg_occupancy'] ?? '-'}%',
            icon: Icons.donut_large_rounded,
            color: P.accent),
        StatTile(
            label: 'Peak hour',
            value: k['peak_hour'] == null ? '-' : '${k['peak_hour']}:00',
            icon: Icons.schedule_rounded,
            color: P.info),
        StatTile(
            label: 'Turned away (full)',
            value: '${k['rejected_full'] ?? 0}',
            icon: Icons.block_rounded,
            color: P.warn),
        StatTile(
            label: 'Avg parking time',
            value: fmtDuration(dur['overall_avg_duration_s']),
            icon: Icons.timer_outlined,
            color: P.busy),
        StatTile(
            label: 'Full in (forecast)',
            value: toFull == null ? 'Not soon' : '~$toFull min',
            icon: Icons.trending_up_rounded,
            color: toFull == null ? P.free : P.warn),
      ];

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (final t in tiles) SizedBox(width: tileW, child: t),
          ]),
          const SizedBox(height: 16),
          Panel(
            title: 'Occupancy: last 60 min and next 30 min',
            icon: Icons.show_chart_rounded,
            trailing: Wrap(spacing: 14, children: [
              const LegendDot(color: P.muted, text: 'Raw'),
              const LegendDot(color: P.accent, text: 'EMA (smoothed)'),
              LegendDot(color: P.warn, text: 'Forecast (${_fc?['method'] ?? '-'})', dashed: true),
            ]),
            child: _occ.isEmpty
                ? const Text('No data yet.', style: TextStyle(color: P.muted))
                : _occupancyChart(),
          ),
          const SizedBox(height: 16),
          ResponsiveRow(wide: wide, flex: const [3, 2], children: [
            _busyHoursPanel(),
            _utilisationPanel(),
          ]),
          const SizedBox(height: 16),
          ResponsiveRow(wide: wide, flex: const [3, 2], children: [
            _experimentPanel(),
            _durationPanel(dur),
          ]),
        ]),
      );
    });
  }

  // ---------- occupancy line chart ----------
  Widget _occupancyChart() {
    final n = _occ.length;
    final raw = [for (var i = 0; i < n; i++) FlSpot(i.toDouble(), toD(_occ[i]['occupancy']))];
    final ema = [for (var i = 0; i < n; i++) FlSpot(i.toDouble(), toD(_occ[i]['ema']))];
    final pts = (_fc?['points'] ?? []) as List<dynamic>;
    final fc = <FlSpot>[
      if (n > 0) FlSpot((n - 1).toDouble(), toD(_occ[n - 1]['ema'])),
      for (var i = 0; i < pts.length; i++) FlSpot((n + i).toDouble(), toD(pts[i]['occupancy'])),
    ];
    final maxX = max(1, n + pts.length - 1).toDouble();

    return SizedBox(
      height: 280,
      child: LineChart(LineChartData(
        minY: 0,
        maxY: 100,
        minX: 0,
        maxX: maxX,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 25,
          getDrawingHorizontalLine: (v) => FlLine(color: P.border, strokeWidth: 1),
        ),
        extraLinesData: ExtraLinesData(verticalLines: [
          if (n > 0) VerticalLine(x: (n - 1).toDouble(), color: P.muted, strokeWidth: 1, dashArray: [4, 4]),
        ]),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: 25,
              getTitlesWidget: (v, meta) =>
                  Text('${v.toInt()}%', style: const TextStyle(color: P.muted, fontSize: 11)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 15,
              reservedSize: 26,
              getTitlesWidget: (v, meta) {
                final m = (v - (n - 1)).round();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(m == 0 ? 'now' : (m > 0 ? '+$m min' : '$m min'),
                      style: TextStyle(color: m == 0 ? P.text : P.muted, fontSize: 11)),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: raw,
            isStepLineChart: true,
            color: P.muted.withValues(alpha: 0.6),
            barWidth: 1.2,
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: ema,
            isCurved: true,
            preventCurveOverShooting: true,
            color: P.accent,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [P.accent.withValues(alpha: 0.35), P.accent.withValues(alpha: 0.0)],
              ),
            ),
          ),
          LineChartBarData(
            spots: fc,
            isCurved: true,
            preventCurveOverShooting: true,
            color: P.warn,
            barWidth: 3,
            dashArray: [7, 5],
            dotData: const FlDotData(show: false),
          ),
        ],
      )),
    );
  }

  // ---------- busy hours heat strip ----------
  Widget _busyHoursPanel() {
    final profile = (_an!['hourly_profile'] ?? []) as List<dynamic>;
    final byHour = <int, double>{for (final p in profile) (p['hour'] as num).toInt(): toD(p['occupancy'])};
    final peak = byHour.values.isEmpty ? 0.0 : byHour.values.reduce(max);
    return Panel(
      title: 'Busy hours (avg occupancy by hour, MYT)',
      icon: Icons.grid_view_rounded,
      iconColor: P.busy,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (var h = 0; h < 24; h++)
            Expanded(
              child: Tooltip(
                message: '${h.toString().padLeft(2, '0')}:00  ·  ${byHour[h]?.toStringAsFixed(0) ?? '-'}%',
                child: Container(
                  height: 64,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: Color.lerp(P.surface2, P.busy, ((byHour[h] ?? 0) / 100).clamp(0.0, 1.0)),
                    borderRadius: BorderRadius.circular(6),
                    border: byHour[h] != null && byHour[h] == peak && peak > 0
                        ? Border.all(color: P.warn, width: 2)
                        : null,
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          for (var h = 0; h < 24; h++)
            Expanded(
              child: Text(h % 3 == 0 ? '$h' : '',
                  textAlign: TextAlign.center, style: const TextStyle(color: P.muted, fontSize: 11)),
            ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          const Text('Quiet', style: TextStyle(color: P.muted, fontSize: 12)),
          const SizedBox(width: 8),
          for (var i = 0; i <= 4; i++)
            Container(
              width: 22,
              height: 10,
              margin: const EdgeInsets.only(right: 3),
              decoration: BoxDecoration(
                color: Color.lerp(P.surface2, P.busy, i / 4),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const SizedBox(width: 5),
          const Text('Busy', style: TextStyle(color: P.muted, fontSize: 12)),
          const Spacer(),
          const Icon(Icons.crop_square_rounded, color: P.warn, size: 14),
          const SizedBox(width: 4),
          const Text('Peak hour', style: TextStyle(color: P.muted, fontSize: 12)),
        ]),
      ]),
    );
  }

  // ---------- bay utilisation ----------
  Widget _utilisationPanel() {
    final util = (_an!['utilisation'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final bays = (util['bays'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final zones = (util['zones'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    return Panel(
      title: 'Bay utilisation (24 h)',
      icon: Icons.stacked_bar_chart_rounded,
      iconColor: P.free,
      child: Column(children: [
        for (final b in ['A1', 'A2', 'B1', 'B2'])
          HBar(
            label: 'Bay $b',
            value: toD(bays[b]),
            text: '${toD(bays[b]).toStringAsFixed(0)}%',
            color: b.startsWith('A') ? P.accent : P.free,
          ),
        const Divider(color: P.border, height: 24),
        HBar(label: 'Zone A', value: toD(zones['A']), text: '${toD(zones['A']).toStringAsFixed(0)}%', color: P.accent),
        HBar(label: 'Zone B', value: toD(zones['B']), text: '${toD(zones['B']).toStringAsFixed(0)}%', color: P.free),
      ]),
    );
  }

  // ---------- guided vs unguided experiment ----------
  Widget _experimentPanel() {
    final st = (_an!['search_time'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final g = (st['guided'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final u = (st['unguided'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final gm = toD(g['mean_s']);
    final um = toD(u['mean_s']);
    final top = max(max(gm, um), 1.0) * 1.1;
    final red = st['reduction_pct'];

    return Panel(
      title: 'Experiment: time to find a bay',
      icon: Icons.science_rounded,
      iconColor: P.warn,
      trailing: red == null
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: P.free.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('$red% faster with guidance',
                  style: const TextStyle(color: P.free, fontWeight: FontWeight.w700, fontSize: 12)),
            ),
      child: (g['n'] ?? 0) == 0 && (u['n'] ?? 0) == 0
          ? const Text(
              'No experiment runs yet. Park cars with guidance ON, then OFF, to fill this chart.',
              style: TextStyle(color: P.muted))
          : Column(children: [
              _expRow('Guided', g, gm, top, P.accent, Icons.alt_route_rounded),
              const SizedBox(height: 14),
              _expRow('Unguided', u, um, top, P.muted, Icons.shuffle_rounded),
              const SizedBox(height: 10),
              const Text('Mean seconds from passing the gate to parking. Real runs only (simulator data excluded).',
                  style: TextStyle(color: P.muted, fontSize: 12)),
            ]),
    );
  }

  Widget _expRow(String label, Map<String, dynamic> d, double mean, double top, Color color, IconData icon) {
    return Row(children: [
      IconBadge(icon: icon, color: color == P.muted ? P.info : color, size: 34),
      const SizedBox(width: 12),
      SizedBox(
        width: 90,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: P.text, fontWeight: FontWeight.w600)),
          Text('n = ${d['n'] ?? 0}', style: const TextStyle(color: P.muted, fontSize: 12)),
        ]),
      ),
      Expanded(
        child: Container(
          height: 30,
          decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(8)),
          alignment: Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: (mean / top).clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => FractionallySizedBox(
              widthFactor: v,
              child: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
                child: v > 0.15
                    ? Text('${mean.toStringAsFixed(1)} s',
                        style: const TextStyle(color: P.bg, fontWeight: FontWeight.w800))
                    : null,
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  // ---------- parking duration per bay ----------
  Widget _durationPanel(Map<String, dynamic> dur) {
    final avg = (dur['avg_duration_s'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final sessions = (dur['sessions'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    return Panel(
      title: 'Average parking time',
      icon: Icons.hourglass_bottom_rounded,
      iconColor: P.busy,
      child: GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.2,
        children: [
          for (final b in ['A1', 'A2', 'B1', 'B2'])
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: P.surface2, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                Text('Bay $b', style: const TextStyle(color: P.muted, fontSize: 12)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(fmtDuration(avg[b]),
                      style: const TextStyle(color: P.text, fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                Text('${sessions[b] ?? 0} sessions', style: const TextStyle(color: P.muted, fontSize: 11)),
              ]),
            ),
        ],
      ),
    );
  }
}
