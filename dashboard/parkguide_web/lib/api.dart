import 'dart:convert';
import 'package:http/http.dart' as http;

/// Change this to your VM's external IP address.
const String apiBase = 'http://<Your External IP>:8000';

class Api {
  static Future<dynamic> get(String path) async {
    final res = await http.get(Uri.parse('$apiBase$path'));
    if (res.statusCode != 200) {
      throw Exception('GET $path failed: ${res.statusCode}');
    }
    return json.decode(res.body);
  }

  static Future<dynamic> post(String path, Map<String, dynamic> body) async {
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
