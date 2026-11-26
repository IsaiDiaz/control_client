import 'dart:convert';

import 'package:http/http.dart' as http;

class HealthService {
  HealthService(this.client, String baseUrl)
    : uri = Uri.parse(baseUrl).resolve('/api/health');

  final http.Client client;
  final Uri uri;

  Future<String> getHealth() async {
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Health request failed: ${response.statusCode}');
    }
    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic> ||
        body['message'] is! String ||
        body['data'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid health response');
    }
    return body['message'] as String;
  }
}
