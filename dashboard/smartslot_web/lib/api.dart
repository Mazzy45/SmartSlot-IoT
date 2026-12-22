import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;

/// Change this to your VM's external IP address.
const String apiBase = 'http://136.116.225.61:8000';

/// true  = show built-in fake data (preview the dashboard with no backend).
/// false = read real data from the API at [apiBase].
const bool demoMode = false;

class Api {
  static Future<dynamic> get(String path) async {
    if (demoMode) return _Demo.get(path);
    final res = await http.get(Uri.parse('$apiBase$path'));
    if (res.statusCode != 200) {
      throw Exception('GET $path failed: ${res.statusCode}');
    }
    return json.decode(res.body);
  }

  static Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (demoMode) return _Demo.post(path, body);
    final res = await http.post(
      Uri.parse('$apiBase$path'),
      headers: {'Content-Type': 'application/json'},
      body: json.encode(body),
    );
    if (res.statusCode != 200) {
      throw Exception('POST $path failed: ${res.statusCode} ${res.body}');
    }
    return json.decode(res.body);
  }
}

/// Safe number conversion: JSON numbers may arrive as int, double or null.
double toD(dynamic v) => v == null ? 0 : (v as num).toDouble();

/// Fake data with the same shape as the real API. For previewing the UI only.
class _Demo {
  static final _rng = Random();
  static bool _guidance = true;
  static final Map<String, bool> _bays = {'A1': true, 'A2': false, 'B1': true, 'B2': false};
  static int _entries = 12;
  static int _exits = 10;
  static bool _gateOpen = false;
  static final List<Map<String, dynamic>> _events = [];

  static void _log(String event, [String? detail, num? value]) {
    _events.insert(0, {
      'event': event,
      if (detail != null) 'detail': detail,
      if (value != null) 'value': value,
      'ts': DateTime.now().toUtc().toIso8601String(),
    });
    if (_events.length > 30) _events.removeLast();
  }

  static void _tick() {
    _gateOpen = false;
    if (_rng.nextDouble() < 0.25) {                       // a car parks or leaves now and then
      final k = _bays.keys.elementAt(_rng.nextInt(4));
      _bays[k] = !_bays[k]!;
      _gateOpen = true;
      if (_bays[k]!) {
        _entries++;
        _log('admitted', k[0]);
        _log('parked', k, 5 + _rng.nextInt(10));
      } else {
        _exits++;
        _log('vacated', k, 120 + _rng.nextInt(600));
        _log('exit', null, _exits);
      }
    }
  }

  static Map<String, dynamic> _status() {
    final freeA = ['A1', 'A2'].where((b) => !_bays[b]!).length;
    final freeB = ['B1', 'B2'].where((b) => !_bays[b]!).length;
    final free = freeA + freeB;
    return {
      ..._bays,
      'available': free,
      'available_next': free,
      'zoneA_available': freeA,
      'zoneB_available': freeB,
      'reserved': 0,
      'recommended_zone': free == 0 ? 'FULL' : (freeA >= freeB ? 'A' : 'B'),
      'barrier': _gateOpen ? 'OPEN' : 'CLOSED',
      'state': 'IDLE',
      'car_waiting': false,
      'entries': _entries,
      'exits': _exits,
      'guidance': _guidance,
    };
  }

  static dynamic get(String path) {
    final now = DateTime.now().toUtc();
    if (path.startsWith('/api/status')) {
      _tick();
      return {'online': true, 'age_s': 1.2, 'mode': _guidance ? 'guided' : 'unguided', 'status': _status()};
    }
    if (path.startsWith('/api/events')) {
      return List<Map<String, dynamic>>.from(_events);
    }
    if (path.startsWith('/api/alerts')) {
      final free = _status()['available'] as int;
      return [
        if (free == 0)
          {'level': 'warning', 'code': 'demand', 'message': 'Car park full (demo data).'},
        {'level': 'info', 'code': 'demo', 'message': 'Demo mode: fake data. Set demoMode = false in api.dart.'},
      ];
    }
    if (path.startsWith('/api/occupancy')) {
      var ema = 50.0;
      return List.generate(60, (i) {
        final occ = (50 + 25 * sin(i / 9) + (_rng.nextBool() ? 0 : 25)).clamp(0, 100).toDouble();
        ema = 0.2 * occ + 0.8 * ema;
        return {
          't': now.subtract(Duration(minutes: 59 - i)).toIso8601String(),
          'occupancy': (occ / 25).round() * 25.0,
          'available': 4 - (occ / 25).round(),
          'ema': double.parse(ema.toStringAsFixed(1)),
        };
      });
    }
    if (path.startsWith('/api/forecast')) {
      return {
        'points': List.generate(30, (i) => {
              't': now.add(Duration(minutes: i + 1)).toIso8601String(),
              'occupancy': (60 + i * 1.2).clamp(0, 100),
            }),
        'minutes_to_full': null,
        'method': 'holt (demo)',
      };
    }
    if (path.startsWith('/api/analytics')) {
      return {
        'window_hours': 24,
        'kpis': {
          'available_now': _status()['available'],
          'occupancy_now': 50.0,
          'entries': 37,
          'rejected_full': 4,
          'avg_occupancy': 58.3,
          'peak_hour': 12,
        },
        'utilisation': {
          'bays': {'A1': 61.0, 'A2': 55.5, 'B1': 63.2, 'B2': 52.8},
          'zones': {'A': 58.3, 'B': 58.0},
          'window_s': 86400,
        },
        'durations': {
          'sessions': {'A1': 10, 'A2': 9, 'B1': 10, 'B2': 8},
          'avg_duration_s': {'A1': 410, 'A2': 380, 'B1': 455, 'B2': 360},
          'overall_avg_duration_s': 401,
        },
        'hourly_profile': List.generate(24, (h) => {
              'hour': h,
              'occupancy': (h < 7 || h > 20) ? 10.0 : (h >= 8 && h < 10) || (h >= 12 && h < 14) ? 90.0 : 55.0,
              'samples': 12,
            }),
        'search_time': {
          'guided': {'n': 20, 'mean_s': 7.9, 'median_s': 8.0},
          'unguided': {'n': 20, 'mean_s': 15.2, 'median_s': 13.0},
          'reduction_pct': 48.0,
        },
      };
    }
    return {};
  }

  static dynamic post(String path, Map<String, dynamic> body) {
    if (path.startsWith('/api/experiment')) {
      _guidance = body['guidance'] == true;
      return {'guidance': _guidance};
    }
    return {'sent': body['cmd']};
  }
}
