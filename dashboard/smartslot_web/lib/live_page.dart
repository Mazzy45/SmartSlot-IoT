import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'lot.dart';
import 'theme.dart';
import 'widgets.dart';

/// Live view: sign preview, free-bay gauge, car park map, alerts, activity, controls.
/// Polls every 2 s.
class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  Map<String, dynamic>? _status;
  List<dynamic> _alerts = [];
  List<dynamic> _events = [];
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _fetch());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    try {
      final s = await Api.get('/api/status');
      final a = await Api.get('/api/alerts');
      final e = await Api.get('/api/events?limit=12');
      if (!mounted) return;
      setState(() {
        _status = s as Map<String, dynamic>;
        _alerts = a as List<dynamic>;
        _events = e as List<dynamic>;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Cannot reach the API at $apiBase\n$e');
    }
  }

  Future<void> _send(String cmd) async {
    try {
      await Api.post('/api/command', {'cmd': cmd});
      _toast('Command sent: $cmd');
    } catch (e) {
      _toast('Failed: $e');
    }
  }

  Future<void> _setGuidance(bool on) async {
    try {
      await Api.post('/api/experiment', {'guidance': on});
      _toast(on ? 'Guidance ON (guided run)' : 'Guidance OFF (baseline run)');
      _fetch();
    } catch (e) {
      _toast('Failed: $e');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    if (_status == null) {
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

    final online = _status!['online'] == true;
    final guided = _status!['mode'] != 'unguided';
    final s = (_status!['status'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final free = (s['available'] ?? 0) as num;
    final next = (s['available_next'] ?? free) as num;
    final rec = (s['recommended_zone'] ?? '-').toString();
    final state = (s['state'] ?? '-').toString();
    final full = rec == 'FULL' || next == 0;

    final signMode = full ? 'FULL' : (guided ? rec : 'OFF');
    final caption = full
        ? 'FULL'
        : guided
            ? 'GO ZONE $rec'
            : 'NEXT CAR: $next FREE';

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1000;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) _banner('Connection lost. Showing the last data received.'),

          // ---------- hero: gauge | sign | stats ----------
          ResponsiveRow(wide: wide, flex: const [4, 4, 5], children: [
            Panel(
              title: 'Availability',
              icon: Icons.local_parking_rounded,
              iconColor: P.free,
              trailing: StatusPill(
                  text: online ? 'LIVE' : 'OFFLINE', color: online ? P.free : P.busy, pulse: online),
              child: Center(
                child: Column(children: [
                  RingGauge(free: free.toInt(), total: 4),
                  const SizedBox(height: 14),
                  Text('Next car can get: $next',
                      style: TextStyle(
                          color: next == 0 ? P.busy : P.text, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Updated ${_status!['age_s'] ?? '-'} s ago',
                      style: const TextStyle(color: P.muted, fontSize: 12)),
                ]),
              ),
            ),
            Panel(
              title: 'Entrance sign',
              icon: Icons.tv_rounded,
              trailing: StatusPill(
                  text: guided ? 'GUIDED' : 'UNGUIDED', color: guided ? P.accent : P.muted),
              child: Center(
                child: Column(children: [
                  const SizedBox(height: 8),
                  SignFace(mode: signMode, caption: caption),
                  const SizedBox(height: 16),
                  Text(
                    full
                        ? 'Gate stays closed. Drivers are told to go elsewhere.'
                        : guided
                            ? 'Arrow eyes point drivers to Zone $rec.'
                            : 'Guidance off: sign shows the free count only.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: P.muted, fontSize: 13),
                  ),
                ]),
              ),
            ),
            Column(children: [
              Row(children: [
                Expanded(
                    child: StatTile(
                        label: 'Barrier',
                        value: '${s['barrier'] ?? '-'}',
                        icon: s['barrier'] == 'OPEN' ? Icons.lock_open_rounded : Icons.lock_rounded,
                        color: s['barrier'] == 'OPEN' ? P.warn : P.info)),
                const SizedBox(width: 12),
                Expanded(
                    child: StatTile(
                        label: 'Controller state',
                        value: state,
                        icon: Icons.memory_rounded,
                        color: state == 'FAULT' ? P.busy : P.accent)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: StatTile(
                        label: 'Entries since boot',
                        value: '${s['entries'] ?? 0}',
                        icon: Icons.login_rounded,
                        color: P.free)),
                const SizedBox(width: 12),
                Expanded(
                    child: StatTile(
                        label: 'Exits since boot',
                        value: '${s['exits'] ?? 0}',
                        icon: Icons.logout_rounded,
                        color: P.busy)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: StatTile(
                        label: 'Zone A free',
                        value: '${s['zoneA_available'] ?? '-'} / 2',
                        icon: Icons.west_rounded,
                        color: P.accent)),
                const SizedBox(width: 12),
                Expanded(
                    child: StatTile(
                        label: 'Zone B free',
                        value: '${s['zoneB_available'] ?? '-'} / 2',
                        icon: Icons.east_rounded,
                        color: P.accent)),
              ]),
            ]),
          ]),
          const SizedBox(height: 16),

          // ---------- map | alerts + activity ----------
          ResponsiveRow(wide: wide, flex: const [3, 2], children: [
            Panel(
              title: 'Car park map',
              icon: Icons.map_rounded,
              trailing: const Row(mainAxisSize: MainAxisSize.min, children: [
                LegendDot(color: P.free, text: 'Free'),
                SizedBox(width: 12),
                LegendDot(color: P.busy, text: 'Occupied'),
                SizedBox(width: 12),
                LegendDot(color: P.accent, text: 'Recommended'),
              ]),
              child: ParkingLot(s: s, guided: guided),
            ),
            Column(children: [
              _alertsPanel(),
              const SizedBox(height: 16),
              _activityPanel(),
            ]),
          ]),
          const SizedBox(height: 16),
          _controlsPanel(guided),
        ]),
      );
    });
  }

  Widget _banner(String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: P.busy.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: P.busy.withValues(alpha: 0.5)),
        ),
        child: Row(children: [
          const Icon(Icons.cloud_off_rounded, color: P.busy),
          const SizedBox(width: 10),
          Text(text, style: const TextStyle(color: P.busy)),
        ]),
      );

  Widget _alertsPanel() {
    return Panel(
      title: 'Alerts',
      icon: Icons.notifications_active_rounded,
      iconColor: _alerts.isEmpty ? P.free : P.warn,
      trailing: Text('${_alerts.length}', style: const TextStyle(color: P.muted, fontWeight: FontWeight.w700)),
      child: _alerts.isEmpty
          ? const Row(children: [
              Icon(Icons.check_circle_rounded, color: P.free),
              SizedBox(width: 10),
              Text('All sensors and the gate are normal.', style: TextStyle(color: P.muted)),
            ])
          : Column(children: [
              for (final a in _alerts)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: alertColor('${a['level']}').withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border(left: BorderSide(color: alertColor('${a['level']}'), width: 4)),
                  ),
                  child: Row(children: [
                    Icon(alertIcon('${a['level']}'), color: alertColor('${a['level']}'), size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${a['message']}', style: const TextStyle(color: P.text, fontSize: 13))),
                  ]),
                ),
            ]),
    );
  }

  Widget _activityPanel() {
    return Panel(
      title: 'Recent activity',
      icon: Icons.timeline_rounded,
      iconColor: P.info,
      child: _events.isEmpty
          ? const Text('No events yet.', style: TextStyle(color: P.muted))
          : Column(children: [
              for (final e in _events.take(8)) _eventRow(e as Map<String, dynamic>),
            ]),
    );
  }

  Widget _eventRow(Map<String, dynamic> e) {
    final (icon, color, text) = describeEvent(e);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        IconBadge(icon: icon, color: color, size: 30),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: const TextStyle(color: P.text, fontSize: 13))),
        Text(timeAgo(e['ts']), style: const TextStyle(color: P.muted, fontSize: 12)),
      ]),
    );
  }

  Widget _controlsPanel(bool guided) {
    return Panel(
      title: 'Operator controls',
      icon: Icons.tune_rounded,
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: () => _send('reset'),
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Reset fault'),
          ),
          OutlinedButton.icon(
            onPressed: () => _send('open'),
            icon: const Icon(Icons.lock_open_rounded),
            label: const Text('Open gate'),
          ),
          OutlinedButton.icon(
            onPressed: () => _send('close'),
            icon: const Icon(Icons.lock_rounded),
            label: const Text('Close gate'),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: P.surface2,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.alt_route_rounded, color: P.accent),
              const SizedBox(width: 10),
              const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Zone guidance', style: TextStyle(color: P.text, fontWeight: FontWeight.w600)),
                Text('Experiment switch: off = baseline run', style: TextStyle(color: P.muted, fontSize: 12)),
              ]),
              const SizedBox(width: 12),
              Switch(value: guided, onChanged: _setGuidance),
            ]),
          ),
        ],
      ),
    );
  }
}

/// Icon, colour and sentence for one event from /api/events.
(IconData, Color, String) describeEvent(Map<String, dynamic> e) {
  final ev = '${e['event']}';
  final d = e['detail'];
  final v = e['value'];
  switch (ev) {
    case 'admitted':
      return (Icons.login_rounded, P.accent, 'Car admitted, sent to Zone ${d ?? '-'}');
    case 'parked':
      return (Icons.local_parking_rounded, P.free, 'Parked in ${d ?? '-'}${v == null ? '' : ' (search ${v}s)'}');
    case 'occupied':
      return (Icons.directions_car_rounded, P.busy, 'Bay ${d ?? '-'} occupied');
    case 'vacated':
      return (Icons.check_circle_outline_rounded, P.free, 'Bay ${d ?? '-'} vacated after ${fmtDuration(v)}');
    case 'entry':
      return (Icons.arrow_upward_rounded, P.info, 'Car passed the gate (entry #${v ?? '-'})');
    case 'exit_open':
      return (Icons.logout_rounded, P.info, 'Exiting car at the gate');
    case 'exit':
      return (Icons.waving_hand_rounded, P.info, 'Car left the car park (exit #${v ?? '-'})');
    case 'rejected_full':
      return (Icons.block_rounded, P.warn, 'Car turned away: car park full');
    case 'fault':
      return (Icons.error_outline_rounded, P.busy, 'Gate fault: ${d ?? ''}');
    case 'reset':
      return (Icons.restart_alt_rounded, P.free, 'Fault reset');
    case 'park_alert':
      return (Icons.warning_amber_rounded, P.warn, 'Admitted car has not parked yet');
    case 'offline':
      return (Icons.wifi_off_rounded, P.busy, 'Device went offline');
    case 'operator_cmd':
      return (Icons.touch_app_rounded, P.accent, 'Operator command: ${d ?? ''}');
    default:
      return (Icons.bolt_rounded, P.muted, '$ev${d == null ? '' : ' $d'}');
  }
}
