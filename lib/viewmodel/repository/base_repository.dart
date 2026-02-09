import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class BaseRepository {
  String? _token;

  void setToken(String token) {
    _token = token;
  }

  Map<String, String> getHeader() {
    final Map<String, String> headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (_token != null && _token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_token';
    }

    return headers;
  }

  T handleResponse<T>(http.Response response, T Function(dynamic) parser) {
    try {
      final dynamic jsonResponse = jsonDecode(response.body);
      return parser(jsonResponse);
    } catch (exception) {
      debugPrint('[Exception] handleResponse $exception');
      rethrow;
    }
  }
}
