import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toeic_student_app/models/exam_models.dart';
import 'package:toeic_student_app/screens/exam_screen.dart';
import 'package:toeic_student_app/services/api_client.dart';

/// Đúng kiểu chữ backend trả về: part/group/passage là tên cột SQL.
Map<String, dynamic> attemptJson({
  Duration remaining = const Duration(minutes: 75),
  List<Map<String, Object>> saved = const [],
}) => {
  'attempt_id': 5,
  'exam': {'id': 1, 'title': 'Đề thử TOEIC Reading', 'duration_minutes': 75},
  'deadline_at': DateTime.now().toUtc().add(remaining).toIso8601String(),
  'saved_answers': saved,
  'parts': [
    {
      'Id': 1,
      'PartNumber': 5,
      'Direction': 'Choose the best answer.',
      'questions': [_question(1, 101), _question(2, 102)],
      'groups': [],
    },
    {
      'Id': 2,
      'PartNumber': 6,
      'Direction': 'Complete the text.',
      'questions': [],
      'groups': [
        {
          'Id': 9,
          'Title': 'Questions 103-103',
          'passages': [
            {'Title': 'Memo', 'ContentHtml': '<p>Passage body here.</p>'},
          ],
          'questions': [_question(3, 103)],
        },
      ],
    },
  ],
};

Map<String, dynamic> _question(int id, int number) => {
  'id': id,
  'display_no': number,
  'content': 'Question $number',
  'options': [
    for (final label in ['A', 'B', 'C', 'D'])
      {'display_label': label, 'content': 'choice $label$number'},
  ],
};

const resultJson = {
  'attempt_id': 5,
  'correct': 1,
  'wrong': 1,
  'skipped': 1,
  'results': [
    {
      'question_id': 1,
      'display_no': 101,
      'selected_label': 'A',
      'correct_label': 'A',
      'is_correct': true,
      'hint': 'Gợi ý câu một',
    },
    {
      'question_id': 2,
      'display_no': 102,
      'selected_label': 'B',
      'correct_label': 'C',
      'is_correct': false,
    },
    {
      'question_id': 3,
      'display_no': 103,
      'selected_label': null,
      'correct_label': 'D',
      'is_correct': false,
    },
  ],
};

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<List<http.Request>> openExam(
  WidgetTester tester, {
  required Map<String, dynamic> attempt,
  bool submitFails = false,
  void Function(HistoryEntry?)? onClosed,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  final requests = <http.Request>[];
  final api = ApiClient(
    baseUrl: 'https://mock.test/api/v1',
    client: MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/submit')) {
        if (submitFails) throw Exception('mất mạng');
        return _json(resultJson);
      }
      return _json({'saved': 1});
    }),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final entry = await Navigator.of(context).push<HistoryEntry>(
              MaterialPageRoute(
                builder: (_) => ExamScreen(
                  api: api,
                  attempt: AttemptSession.fromJson(attempt),
                ),
              ),
            );
            onClosed?.call(entry);
          },
          child: const Text('mở'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('mở'));
  await tester.pumpAndSettle();
  return requests;
}

/// Đồng hồ đề thi dùng giờ thật, nên phải chờ thật.
Future<void> waitForDeadline(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 2200)),
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('đọc được tên trường PascalCase, hiện đúng Part và bài đọc', (
    tester,
  ) async {
    final summary = ExamSummary.fromJson({
      'Id': 1,
      'DurationMinutes': 75,
      'QuestionCount': 100,
    });
    expect(summary.durationMinutes, 75);
    expect(summary.questionCount, 100);

    await openExam(tester, attempt: attemptJson());
    expect(find.text('Part 5'), findsWidgets);
    await tester.tap(find.text('Danh sách câu'));
    await tester.pumpAndSettle();
    expect(find.text('Part 5 (101-102)'), findsOneWidget);
    expect(find.text('Part 6 (103-103)'), findsOneWidget);
    await tester.tap(find.text('103'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Passage body here.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chọn hai câu liên tiếp đều được gửi', (tester) async {
    final requests = await openExam(tester, attempt: attemptJson());
    await tester.tap(find.text('choice A101'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Câu tiếp'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('choice B102'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    final sent = jsonDecode(requests.single.body)['answers'] as List<dynamic>;
    expect(sent, [
      {'question_id': 1, 'selected_label': 'A'},
      {'question_id': 2, 'selected_label': 'B'},
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('làm tiếp lượt cũ thì đáp án đã lưu được chọn sẵn', (
    tester,
  ) async {
    await openExam(
      tester,
      attempt: attemptJson(
        saved: [
          {'question_id': 1, 'selected_label': 'C'},
        ],
      ),
    );
    expect(find.text('Đã tự động lưu · 1 đã làm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sắp hết giờ có cảnh báo cố định', (tester) async {
    await openExam(
      tester,
      attempt: attemptJson(remaining: const Duration(minutes: 4)),
    );
    expect(find.textContaining('Còn dưới 5 phút'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hết giờ khi đang mở danh sách câu vẫn về được trang chính', (
    tester,
  ) async {
    HistoryEntry? history;
    await openExam(
      tester,
      attempt: attemptJson(remaining: const Duration(seconds: 2)),
      onClosed: (entry) => history = entry,
    );
    await tester.tap(find.text('Danh sách câu'));
    await tester.pump(const Duration(milliseconds: 500));
    await waitForDeadline(tester);
    await tester.pumpAndSettle();

    expect(find.text('Kết quả bài thi'), findsOneWidget);
    expect(history?.attemptId, 5);

    await tester.scrollUntilVisible(find.text('Xem lại đáp án'), 200);
    await tester.tap(find.text('Xem lại đáp án'));
    await tester.pumpAndSettle();
    expect(find.text('Gợi ý: Gợi ý câu một'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sai'));
    await tester.pumpAndSettle();
    expect(find.text('Câu 102'), findsOneWidget);
    expect(find.text('Câu 101'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Về danh sách đề'), 200);
    await tester.tap(find.text('Về danh sách đề'));
    await tester.pumpAndSettle();
    expect(find.text('mở'), findsOneWidget);
    expect(find.byType(ExamScreen), findsNothing);
  });

  testWidgets('hết giờ mà mất mạng thì khóa đáp án, không nộp dồn dập', (
    tester,
  ) async {
    final requests = await openExam(
      tester,
      attempt: attemptJson(remaining: const Duration(seconds: 2)),
      submitFails: true,
    );
    await waitForDeadline(tester);
    expect(find.text('Đã hết giờ làm bài'), findsOneWidget);

    await tester.tap(find.text('choice A101'), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('0 đã làm'), findsOneWidget);

    for (var second = 0; second < 10; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    final submits = requests.where((r) => r.url.path.endsWith('/submit'));
    expect(submits.length, lessThanOrEqualTo(3));
    await tester.pumpWidget(const SizedBox());
  });
}
