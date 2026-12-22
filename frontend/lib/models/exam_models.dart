typedef JsonMap = Map<String, dynamic>;

dynamic jsonValue(JsonMap json, String key) {
  if (json.containsKey(key)) return json[key];
  // Backend trả cả PascalCase (tên cột SQL) lẫn snake_case.
  final normalized = _normalizeKey(key);
  for (final entry in json.entries) {
    if (_normalizeKey(entry.key) == normalized) return entry.value;
  }
  return null;
}

String _normalizeKey(String key) => key.replaceAll('_', '').toLowerCase();

int jsonInt(JsonMap json, String key, {int fallback = 0}) {
  final value = jsonValue(json, key);
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? fallback;
}

String jsonString(JsonMap json, String key, {String fallback = ''}) {
  final value = jsonValue(json, key);
  return value == null ? fallback : '$value';
}

class StudentProfile {
  const StudentProfile({required this.id, required this.email, this.fullName});

  final String id;
  final String email;
  final String? fullName;

  factory StudentProfile.fromJson(JsonMap json) => StudentProfile(
    id: jsonString(json, 'id'),
    email: jsonString(json, 'email'),
    fullName: jsonValue(json, 'full_name') as String?,
  );
}

class ExamSummary {
  const ExamSummary({
    required this.id,
    required this.title,
    required this.durationMinutes,
    required this.questionCount,
    this.description,
  });

  final int id;
  final String title;
  final int durationMinutes;
  final int questionCount;
  final String? description;

  factory ExamSummary.fromJson(JsonMap json) => ExamSummary(
    id: jsonInt(json, 'id'),
    title: jsonString(json, 'title', fallback: 'Đề TOEIC Reading'),
    durationMinutes: jsonInt(json, 'duration_minutes'),
    questionCount: jsonInt(json, 'question_count'),
    description: jsonValue(json, 'description') as String?,
  );
}

class AttemptOption {
  const AttemptOption({required this.displayLabel, required this.content});

  final String displayLabel;
  final String content;

  factory AttemptOption.fromJson(JsonMap json) => AttemptOption(
    displayLabel: jsonString(json, 'display_label'),
    content: jsonString(json, 'content'),
  );
}

class AttemptQuestion {
  const AttemptQuestion({
    required this.id,
    required this.displayNo,
    required this.content,
    required this.options,
  });

  final int id;
  final int displayNo;
  final String content;
  final List<AttemptOption> options;

  factory AttemptQuestion.fromJson(JsonMap json) => AttemptQuestion(
    id: jsonInt(json, 'id'),
    displayNo: jsonInt(json, 'display_no'),
    content: jsonString(json, 'content'),
    options: (jsonValue(json, 'options') as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AttemptOption.fromJson)
        .toList(growable: false),
  );
}

class AttemptPassage {
  const AttemptPassage({required this.title, required this.contentHtml});

  final String title;
  final String contentHtml;

  factory AttemptPassage.fromJson(JsonMap json) => AttemptPassage(
    title: jsonString(json, 'title'),
    contentHtml: jsonString(json, 'content_html'),
  );
}

class AttemptQuestionGroup {
  const AttemptQuestionGroup({
    required this.title,
    required this.passages,
    required this.questions,
  });

  final String title;
  final List<AttemptPassage> passages;
  final List<AttemptQuestion> questions;

  factory AttemptQuestionGroup.fromJson(JsonMap json) => AttemptQuestionGroup(
    title: jsonString(json, 'title'),
    passages: (jsonValue(json, 'passages') as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AttemptPassage.fromJson)
        .toList(growable: false),
    questions: (jsonValue(json, 'questions') as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AttemptQuestion.fromJson)
        .toList(growable: false),
  );
}

class AttemptPart {
  const AttemptPart({
    required this.partNumber,
    required this.direction,
    required this.questions,
    required this.groups,
  });

  final int partNumber;
  final String direction;
  final List<AttemptQuestion> questions;
  final List<AttemptQuestionGroup> groups;

  factory AttemptPart.fromJson(JsonMap json) => AttemptPart(
    partNumber: jsonInt(json, 'part_number'),
    direction: jsonString(json, 'direction'),
    questions: (jsonValue(json, 'questions') as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AttemptQuestion.fromJson)
        .toList(growable: false),
    groups: (jsonValue(json, 'groups') as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AttemptQuestionGroup.fromJson)
        .toList(growable: false),
  );
}

class AttemptQuestionEntry {
  const AttemptQuestionEntry({
    required this.partNumber,
    required this.direction,
    required this.question,
    this.group,
  });

  final int partNumber;
  final String direction;
  final AttemptQuestion question;
  final AttemptQuestionGroup? group;
}

class AttemptSession {
  const AttemptSession({
    required this.id,
    required this.examId,
    required this.title,
    required this.durationMinutes,
    required this.deadlineAt,
    required this.parts,
    this.savedAnswers = const {},
  });

  /// Đáp án server đã lưu, khi làm tiếp một lượt đang dở.
  final Map<int, String> savedAnswers;

  final int id;
  final int examId;
  final String title;
  final int durationMinutes;
  final DateTime deadlineAt;
  final List<AttemptPart> parts;

  List<AttemptQuestionEntry> get questions {
    final result = <AttemptQuestionEntry>[];
    for (final part in parts) {
      result.addAll(
        part.questions.map(
          (question) => AttemptQuestionEntry(
            partNumber: part.partNumber,
            direction: part.direction,
            question: question,
          ),
        ),
      );
      for (final group in part.groups) {
        result.addAll(
          group.questions.map(
            (question) => AttemptQuestionEntry(
              partNumber: part.partNumber,
              direction: part.direction,
              question: question,
              group: group,
            ),
          ),
        );
      }
    }
    result.sort((a, b) => a.question.displayNo.compareTo(b.question.displayNo));
    return result;
  }

  factory AttemptSession.fromJson(JsonMap json) {
    final exam = jsonValue(json, 'exam') as Map<String, dynamic>? ?? const {};
    return AttemptSession(
      id: jsonInt(json, 'attempt_id'),
      examId: jsonInt(exam, 'id'),
      title: jsonString(exam, 'title', fallback: 'Đề TOEIC Reading'),
      durationMinutes: jsonInt(exam, 'duration_minutes'),
      deadlineAt: DateTime.parse(jsonString(json, 'deadline_at')).toUtc(),
      savedAnswers: {
        for (final item
            in (jsonValue(json, 'saved_answers') as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>())
          jsonInt(item, 'question_id'): jsonString(item, 'selected_label'),
      },
      parts: (jsonValue(json, 'parts') as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AttemptPart.fromJson)
          .toList(growable: false),
    );
  }
}

class QuestionResult {
  const QuestionResult({
    required this.questionId,
    required this.hint,
    required this.displayNo,
    required this.originalNo,
    required this.selectedLabel,
    required this.correctLabel,
    required this.isCorrect,
  });

  final int questionId;
  final String hint;
  final int displayNo;
  final int originalNo;
  final String? selectedLabel;
  final String correctLabel;
  final bool? isCorrect;

  factory QuestionResult.fromJson(JsonMap json) {
    final rawCorrect = jsonValue(json, 'is_correct');
    return QuestionResult(
      questionId: jsonInt(json, 'question_id'),
      hint: jsonString(json, 'hint'),
      displayNo: jsonInt(json, 'display_no'),
      originalNo: jsonInt(
        json,
        'original_no',
        fallback: jsonInt(json, 'question_no'),
      ),
      selectedLabel: jsonValue(json, 'selected_label') as String?,
      correctLabel: jsonString(json, 'correct_label'),
      isCorrect: rawCorrect is bool
          ? rawCorrect
          : rawCorrect == null
          ? null
          : rawCorrect == 1 || rawCorrect == '1',
    );
  }
}

class AttemptResult {
  const AttemptResult({
    required this.attemptId,
    required this.correct,
    required this.wrong,
    required this.skipped,
    required this.results,
  });

  final int attemptId;
  final int correct;
  final int wrong;
  final int skipped;
  final List<QuestionResult> results;

  int get total => correct + wrong + skipped;

  factory AttemptResult.fromJson(JsonMap json) => AttemptResult(
    attemptId: jsonInt(json, 'attempt_id'),
    correct: jsonInt(json, 'correct'),
    wrong: jsonInt(json, 'wrong'),
    skipped: jsonInt(json, 'skipped'),
    results: (jsonValue(json, 'results') as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(QuestionResult.fromJson)
        .toList(growable: false),
  );
}

class HistoryEntry {
  const HistoryEntry({
    required this.attemptId,
    required this.examTitle,
    required this.completedAt,
    required this.correct,
    required this.wrong,
    required this.skipped,
    required this.total,
  });

  final int attemptId;
  final String examTitle;
  final DateTime completedAt;
  final int correct;
  final int wrong;
  final int skipped;
  final int total;

  double get accuracy => total == 0 ? 0 : correct / total;

  JsonMap toJson() => {
    'attempt_id': attemptId,
    'exam_title': examTitle,
    'completed_at': completedAt.toIso8601String(),
    'correct': correct,
    'wrong': wrong,
    'skipped': skipped,
    'total': total,
  };

  factory HistoryEntry.fromJson(JsonMap json) => HistoryEntry(
    attemptId: jsonInt(json, 'attempt_id'),
    examTitle: jsonString(json, 'exam_title'),
    completedAt: DateTime.parse(jsonString(json, 'completed_at')),
    correct: jsonInt(json, 'correct'),
    wrong: jsonInt(json, 'wrong'),
    skipped: jsonInt(json, 'skipped'),
    total: jsonInt(json, 'total'),
  );
}
