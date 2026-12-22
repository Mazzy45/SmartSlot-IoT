import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'api.dart';
import 'widgets.dart';

/// Live view: car park map, gate state, alerts, operator controls. Polls every 2 s.
class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  Map<String, dynamic>? _status;
  List<dynamic> _alerts = [];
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
      if (!mounted) return;
      setState(() {
        _status = s as Map<String, dynamic>;
        _alerts = a as List<dynamic>;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Cannot reach the API: $e');
    }
  }

  Future<void> _send(String cmd) async {
    try {
      await Api.post('/api/command', {'cmd': cmd});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Command sent: $cmd')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
    }
  }

  Future<void> _setGuidance(bool on) async {
    await Api.post('/api/experiment', {'guidance': on});
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _status == null) {
      return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));
    }
    if (_status == null) return const Center(child: CircularProgressIndicator());

    final online = _status!['online'] == true;
    final guided = _status!['mode'] == 'guided';
    final s = (_status!['status'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    bool occ(String b) => s[b] == true;
    final rec = (s['recommended_zone'] ?? '-').toString();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // ---- connection + KPIs ----
        Wrap(children: [
          KpiCard(
              label: 'Device',
              value: online ? 'Online' : 'Offline',
              icon: online ? Icons.wifi : Icons.wifi_off,
              color: online ? Colors.green : Colors.red),
          KpiCard(label: 'Free bays', value: '${s['available'] ?? '-'} / 4', icon: Icons.local_parking),
          KpiCard(
              label: 'Free for next car',
              value: '${s['available_next'] ?? s['available'] ?? '-'}',
              icon: Icons.queue,
              color: (s['available_next'] ?? 1) == 0 ? Colors.red : null),
          KpiCard(
              label: 'Guidance shows',
              value: rec == 'FULL' ? 'FULL' : (guided ? 'Zone $rec' : 'Off'),
              icon: Icons.alt_route),
          KpiCard(
              label: 'Barrier',
              value: '${s['barrier'] ?? '-'}',
              icon: Icons.fence,
              color: s['barrier'] == 'OPEN' ? Colors.orange : null),
          KpiCard(label: 'Entries (since boot)', value: '${s['entries'] ?? 0}', icon: Icons.login),
          KpiCard(
              label: 'Controller state',
              value: '${s['state'] ?? '-'}',
              icon: Icons.memory,
              color: s['state'] == 'FAULT' ? Colors.red : null),
        ]),

        // ---- car park map ----
        SectionCard(
          title: 'Car park map',
          trailing: Text('Updated ${_status!['age_s'] ?? '-'} s ago'),
          child: Wrap(alignment: WrapAlignment.center, spacing: 40, children: [
            Column(children: [
              const Text('Zone A  ←', style: TextStyle(fontWeight: FontWeight.bold)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                BayTile(name: 'A1', occupied: occ('A1')),
                BayTile(name: 'A2', occupied: occ('A2')),
              ]),
            ]),
            Column(children: [
              const Text('→  Zone B', style: TextStyle(fontWeight: FontWeight.bold)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                BayTile(name: 'B1', occupied: occ('B1')),
                BayTile(name: 'B2', occupied: occ('B2')),
              ]),
            ]),
          ]),
        ),

        // ---- alerts ----
        SectionCard(
          title: 'Alerts (${_alerts.length})',
          child: _alerts.isEmpty
              ? const Text('No alerts. All sensors and the gate are normal.')
              : Column(
                  children: _alerts.map((a) {
                    final c = alertColor(a['level'].toString());
                    return ListTile(
                      dense: true,
                      leading: Icon(Icons.warning_amber, color: c),
                      title: Text(a['message'].toString()),
                      subtitle: Text(a['level'].toString().toUpperCase(), style: TextStyle(color: c)),
                    );
                  }).toList(),
                ),
        ),

        // ---- operator controls ----
        SectionCard(
          title: 'Operator controls',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                  onPressed: () => _send('reset'), icon: const Icon(Icons.restart_alt), label: const Text('Reset fault')),
              OutlinedButton.icon(
                  onPressed: () => _send('open'), icon: const Icon(Icons.lock_open), label: const Text('Open gate')),
              OutlinedButton.icon(
                  onPressed: () => _send('close'), icon: const Icon(Icons.lock), label: const Text('Close gate')),
            ]),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Zone guidance (experiment switch)'),
              subtitle: const Text('Off = baseline run: the sign shows only the free count.'),
              value: guided,
              onChanged: _setGuidance,
            ),
          ]),
        ),
      ]),
    );
  }
}
