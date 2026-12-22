import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/exam_models.dart';

class HistoryStore {
  HistoryStore({required String userId})
    : _storageKey = 'toeic_student_exam_history_$userId';

  final String _storageKey;

  Future<List<HistoryEntry>> readAll() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_storageKey);
    if (raw == null) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Lịch sử thi đã lưu không đúng định dạng.');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(HistoryEntry.fromJson)
        .toList(growable: false);
  }

  Future<void> add(HistoryEntry entry) async {
    final history = await readAll();
    final updated = [
      entry,
      ...history.where((item) => item.attemptId != entry.attemptId),
    ];
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _storageKey,
      jsonEncode(updated.map((item) => item.toJson()).toList()),
    );
  }
}
