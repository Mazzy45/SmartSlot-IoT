import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:fl_chart/fl_chart.dart';
import 'api.dart';
import 'widgets.dart';

/// Analytics view: occupancy trend + EMA + forecast, hourly profile, utilisation,
/// parking duration and the guided-vs-unguided search-time experiment. Polls every 10 s.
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
      setState(() => _error = 'Cannot load analytics: $e');
    }
  }

  // ---------- chart 1: occupancy (raw + EMA) and forecast ----------
  Widget _occupancyChart() {
    final n = _occ.length;
    final raw = [for (var i = 0; i < n; i++) FlSpot(i.toDouble(), toD(_occ[i]['occupancy']))];
    final ema = [for (var i = 0; i < n; i++) FlSpot(i.toDouble(), toD(_occ[i]['ema']))];
    final pts = (_fc?['points'] ?? []) as List<dynamic>;
    final fc = <FlSpot>[
      if (n > 0) FlSpot((n - 1).toDouble(), toD(_occ[n - 1]['ema'])),
      for (var i = 0; i < pts.length; i++) FlSpot((n + i).toDouble(), toD(pts[i]['occupancy'])),
    ];
    return AspectRatio(
      aspectRatio: 2.6,
      child: LineChart(LineChartData(
        minY: 0,
        maxY: 100,
        minX: 0,
        maxX: n + pts.length > 1 ? (n + pts.length - 1).toDouble() : 1,
        gridData: FlGridData(show: true),
        titlesData: FlTitlesData(
          topTitles: AxisTitles(),
          rightTitles: AxisTitles(),
          leftTitles: AxisTitles(
            axisNameWidget: const Text('Occupancy (%)'),
            sideTitles: SideTitles(showTitles: true, reservedSize: 40, interval: 25),
          ),
          bottomTitles: AxisTitles(
            axisNameWidget: const Text('Minutes from now'),
            sideTitles: SideTitles(
              showTitles: true,
              interval: 15,
              getTitlesWidget: (v, meta) {
                final m = (v - (n - 1)).round();
                return Text(m == 0 ? 'now' : (m > 0 ? '+$m' : '$m'), style: const TextStyle(fontSize: 11));
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(spots: raw, isStepLineChart: true, color: Colors.grey, barWidth: 1,
              dotData: FlDotData(show: false)),
          LineChartBarData(spots: ema, isCurved: true, preventCurveOverShooting: true,
              color: Colors.indigo, barWidth: 3, dotData: FlDotData(show: false)),
          LineChartBarData(spots: fc, color: Colors.orange, barWidth: 3, dashArray: [6, 4],
              dotData: FlDotData(show: false)),
        ],
      ), duration: Duration.zero),
    );
  }

  // ---------- generic bar chart ----------
  Widget _bars(List<String> labels, List<double> values, {double maxY = 100, Color? color, String? unit}) {
    return AspectRatio(
      aspectRatio: 2.2,
      child: BarChart(BarChartData(
        maxY: maxY,
        gridData: FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: AxisTitles(),
          rightTitles: AxisTitles(),
          leftTitles: AxisTitles(
            axisNameWidget: unit == null ? null : Text(unit),
            sideTitles: SideTitles(showTitles: true, reservedSize: 40),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                return Text(i >= 0 && i < labels.length ? labels[i] : '', style: const TextStyle(fontSize: 11));
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < values.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(toY: values[i], width: 14, color: color ?? Colors.indigo,
                  borderRadius: BorderRadius.circular(3)),
            ]),
        ],
      )),
    );
  }

  String _fmtDuration(dynamic s) {
    if (s == null) return '-';
    final sec = (s as num).toInt();
    return sec >= 60 ? '${sec ~/ 60} min ${sec % 60} s' : '$sec s';
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _an == null) {
      return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));
    }
    if (_an == null) return const Center(child: CircularProgressIndicator());

    final k = _an!['kpis'] as Map<String, dynamic>;
    final util = _an!['utilisation'] as Map<String, dynamic>;
    final bays = util['bays'] as Map<String, dynamic>;
    final zones = util['zones'] as Map<String, dynamic>;
    final dur = _an!['durations'] as Map<String, dynamic>;
    final profile = _an!['hourly_profile'] as List<dynamic>;
    final st = _an!['search_time'] as Map<String, dynamic>;
    final g = (st['guided'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final u = (st['unguided'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final toFull = _fc?['minutes_to_full'];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(children: [
          KpiCard(label: 'Entries (24 h)', value: '${k['entries'] ?? 0}', icon: Icons.login),
          KpiCard(label: 'Avg occupancy (24 h)', value: '${k['avg_occupancy'] ?? '-'} %', icon: Icons.donut_large),
          KpiCard(label: 'Peak hour', value: k['peak_hour'] == null ? '-' : '${k['peak_hour']}:00', icon: Icons.schedule),
          KpiCard(label: 'Turned away (full)', value: '${k['rejected_full'] ?? 0}', icon: Icons.block,
              color: (k['rejected_full'] ?? 0) > 0 ? Colors.orange : null),
          KpiCard(label: 'Avg parking duration', value: _fmtDuration(dur['overall_avg_duration_s']), icon: Icons.timer),
          KpiCard(label: 'Full in (forecast)', value: toFull == null ? 'Not soon' : '~$toFull min',
              icon: Icons.trending_up, color: toFull == null ? null : Colors.orange),
        ]),
        SectionCard(
          title: 'Occupancy: last 60 min and next 30 min',
          trailing: Text('grey = raw · indigo = EMA · orange = forecast (${_fc?['method'] ?? '-'})',
              style: const TextStyle(fontSize: 12)),
          child: _occ.isEmpty ? const Text('No data yet.') : _occupancyChart(),
        ),
        SectionCard(
          title: 'Average occupancy by hour of day (MYT)',
          child: _bars(
            [for (final p in profile) (p['hour'] as num) % 3 == 0 ? '${p['hour']}' : ''],
            [for (final p in profile) toD(p['occupancy'])],
            unit: '%',
          ),
        ),
        Wrap(children: [
          SizedBox(
            width: 520,
            child: SectionCard(
              title: 'Bay utilisation (24 h)  ·  Zone A ${zones['A']}%  ·  Zone B ${zones['B']}%',
              child: _bars(['A1', 'A2', 'B1', 'B2'], [for (final b in ['A1', 'A2', 'B1', 'B2']) toD(bays[b])],
                  unit: '% of time occupied', color: Colors.teal),
            ),
          ),
          SizedBox(
            width: 520,
            child: SectionCard(
              title: 'Search time: guided vs unguided'
                  '${st['reduction_pct'] == null ? '' : '  ·  ${st['reduction_pct']}% shorter with guidance'}',
              child: Column(children: [
                _bars(['Guided (n=${g['n'] ?? 0})', 'Unguided (n=${u['n'] ?? 0})'],
                    [toD(g['mean_s']), toD(u['mean_s'])],
                    maxY: ([toD(g['mean_s']), toD(u['mean_s']), 10.0].reduce((a, b) => a > b ? a : b) * 1.2),
                    unit: 'mean seconds', color: Colors.deepOrange),
              ]),
            ),
          ),
        ]),
      ]),
    );
  }
}
