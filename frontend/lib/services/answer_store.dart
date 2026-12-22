import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class AnswerStore {
  static String _keyFor(int attemptId) => 'toeic_attempt_${attemptId}_answers';

  /// Phân biệt "chưa lưu gì" với "đã bỏ chọn hết".
  static Future<bool> exists(int attemptId) async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.containsKey(_keyFor(attemptId));
  }

  static Future<Map<int, String>> read(
    int attemptId, {
    required Set<int> questionIds,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_keyFor(attemptId));
    if (raw == null) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Câu trả lời lưu tạm không đúng định dạng.');
    }

    return {
      for (final entry in decoded.entries)
        if (int.tryParse(entry.key) case final int questionId
            when questionIds.contains(questionId) &&
                entry.value is String &&
                const {'A', 'B', 'C', 'D'}.contains(entry.value))
          questionId: entry.value as String,
    };
  }

  static Future<void> write(int attemptId, Map<int, String> answers) async {
    final preferences = await SharedPreferences.getInstance();
    final serializable = {
      for (final entry in answers.entries) '${entry.key}': entry.value,
    };
    await preferences.setString(_keyFor(attemptId), jsonEncode(serializable));
  }

  static Future<void> clear(int attemptId) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_keyFor(attemptId));
  }
}
