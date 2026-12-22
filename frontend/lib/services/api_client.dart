import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/exam_models.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      baseUrl =
          (baseUrl ??
                  (_configuredBaseUrl.isNotEmpty
                      ? _configuredBaseUrl
                      : !kIsWeb &&
                            defaultTargetPlatform == TargetPlatform.android
                      ? 'http://10.0.2.2:8000/api/v1'
                      : 'http://127.0.0.1:8000/api/v1'))
              .replaceAll(RegExp(r'/$'), '');

  static const _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const _tokenKey = 'toeic_student_access_token';

  final http.Client _client;
  final String baseUrl;
  String? _token;

  String? get token => _token;

  Future<void> restoreToken() async {
    final preferences = await SharedPreferences.getInstance();
    _token = preferences.getString(_tokenKey);
  }

  Future<void> login(String email, String password) async {
    final response = await _client
        .post(
          Uri.parse('$baseUrl/login/access-token'),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'username': email, 'password': password},
        )
        .timeout(const Duration(seconds: 20));
    final data = _decodeResponse(response);
    final accessToken = data['access_token'];
    if (accessToken is! String || accessToken.isEmpty) {
      throw const ApiException('Máy chủ không trả về mã đăng nhập hợp lệ.');
    }
    _token = accessToken;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_tokenKey, accessToken);
  }

  Future<void> register({
    required String email,
    required String password,
    required String fullName,
  }) async {
    await _request(
      'POST',
      '/users/signup',
      body: {
        'email': email,
        'password': password,
        if (fullName.trim().isNotEmpty) 'full_name': fullName.trim(),
      },
      authenticated: false,
    );
    await login(email, password);
  }

  Future<StudentProfile> getCurrentUser() async {
    final data = await _request('GET', '/users/me');
    return StudentProfile.fromJson(data);
  }

  Future<void> logout() async {
    _token = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_tokenKey);
  }

  Future<List<ExamSummary>> getPublishedExams() async {
    final response = await _requestList('GET', '/exams/published');
    return response.map(ExamSummary.fromJson).toList(growable: false);
  }

  Future<AttemptSession> startAttempt(int examId) async {
    final data = await _request('POST', '/exams/$examId/start');
    return AttemptSession.fromJson(data);
  }

  Future<void> saveAnswers(int attemptId, Map<int, String?> answers) async {
    await _request(
      'PUT',
      '/exams/attempts/$attemptId/answers',
      body: {
        'answers': answers.entries
            .map(
              (entry) => {
                'question_id': entry.key,
                'selected_label': entry.value,
              },
            )
            .toList(growable: false),
      },
    );
  }

  Future<AttemptResult> submitAttempt(
    int attemptId,
    Map<int, String?> answers,
  ) async {
    final data = await _request(
      'POST',
      '/exams/attempts/$attemptId/submit',
      body: {
        'answers': answers.entries
            .map(
              (entry) => {
                'question_id': entry.key,
                'selected_label': entry.value,
              },
            )
            .toList(growable: false),
      },
    );
    return AttemptResult.fromJson(data);
  }

  Future<AttemptResult> getAttemptResult(int attemptId) async {
    final data = await _request('GET', '/exams/attempts/$attemptId/result');
    return AttemptResult.fromJson(data);
  }

  Future<JsonMap> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final response = await _send(
      method,
      path,
      body: body,
      authenticated: authenticated,
    );
    return _decodeResponse(response);
  }

  Future<List<JsonMap>> _requestList(String method, String path) async {
    final response = await _send(method, path);
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw ApiException(
        'Máy chủ trả về dữ liệu không đọc được (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded is Map<String, dynamic>
          ? decoded['detail']?.toString()
          : null;
      throw ApiException(
        detail ?? 'Yêu cầu thất bại (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! List) {
      throw const ApiException('Máy chủ trả về dữ liệu không đúng định dạng.');
    }
    return decoded.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (authenticated && _token != null) {
      headers['Authorization'] = 'Bearer $_token';
    }
    try {
      final uri = Uri.parse('$baseUrl$path');
      final requestBody = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'GET':
          return await _client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
        case 'POST':
          return await _client
              .post(uri, headers: headers, body: requestBody)
              .timeout(const Duration(seconds: 20));
        case 'PUT':
          return await _client
              .put(uri, headers: headers, body: requestBody)
              .timeout(const Duration(seconds: 20));
        default:
          throw ApiException('Phương thức API không được hỗ trợ: $method');
      }
    } on ApiException {
      rethrow;
    } on Exception catch (error) {
      throw ApiException('Không kết nối được máy chủ: $error');
    }
  }

  JsonMap _decodeResponse(http.Response response) {
    dynamic decoded;
    try {
      decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
    } on FormatException {
      throw ApiException(
        'Máy chủ trả về dữ liệu không đọc được (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded is Map<String, dynamic>
          ? decoded['detail']?.toString()
          : null;
      throw ApiException(
        detail ?? 'Yêu cầu thất bại (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ApiException('Máy chủ trả về dữ liệu không đúng định dạng.');
    }
    return decoded;
  }
}
