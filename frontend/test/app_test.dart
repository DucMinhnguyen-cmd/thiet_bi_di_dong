import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toeic_student_app/models/exam_models.dart';
import 'package:toeic_student_app/screens/student_home_screen.dart';
import 'package:toeic_student_app/services/answer_store.dart';
import 'package:toeic_student_app/services/api_client.dart';
import 'package:toeic_student_app/services/history_store.dart';
import 'package:toeic_student_app/utils/time_utils.dart';
import 'package:toeic_student_app/widgets/reading_html.dart';

void main() {
  group('AttemptSession', () {
    test(
      'flattens questions in display order and preserves passage groups',
      () {
        final attempt = AttemptSession.fromJson({
          'attempt_id': 7,
          'exam': {'id': 12, 'title': 'TOEIC test', 'duration_minutes': 75},
          'deadline_at': '2026-03-15T10:00:00.000Z',
          'parts': [
            {
              'PartNumber': 6,
              'direction': 'Complete the text.',
              'questions': [],
              'groups': [
                {
                  'title': 'Questions 137-138',
                  'passages': [
                    {
                      'title': 'Notice',
                      'content_html': '<p>Office <span class="blank" data-q="137"></span></p>',
                    },
                  ],
                  'questions': [
                    {
                      'id': 22,
                      'display_no': 138,
                      'content': 'Choose an answer.',
                      'options': [
                        {'display_label': 'A', 'content': 'First'},
                      ],
                    },
                    {
                      'id': 21,
                      'display_no': 137,
                      'content': 'Choose an answer.',
                      'options': [
                        {'display_label': 'B', 'content': 'Second'},
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        });

        expect(attempt.id, 7);
        expect(attempt.questions.map((entry) => entry.question.displayNo), [
          137,
          138,
        ]);
        expect(attempt.questions.first.partNumber, 6);
        expect(attempt.questions.first.group?.passages.single.title, 'Notice');
        expect(
          attempt.questions.first.question.options.single.displayLabel,
          'B',
        );
      },
    );
  });

  group('timer formatting', () {
    test('formats minutes and hours and clamps expired time', () {
      expect(
        formatRemainingTime(const Duration(minutes: 4, seconds: 9)),
        '04:09',
      );
      expect(
        formatRemainingTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '01:02:03',
      );
      expect(formatRemainingTime(const Duration(seconds: -1)), '00:00');
    });

    test('calculates remaining time using absolute instants', () {
      final now = DateTime.utc(2026, 3, 15, 9);
      expect(
        remainingUntil(DateTime.utc(2026, 3, 15, 10), now),
        const Duration(hours: 1),
      );
      expect(remainingUntil(DateTime.utc(2026, 3, 15, 8), now), Duration.zero);
    });
  });

  test('API login stores token and authenticates profile requests', () async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/login/access-token')) {
        return http.Response('{"access_token":"test-token"}', 200);
      }
      return http.Response(
        '{"id":"student-id","email":"student@example.com","full_name":"Linh"}',
        200,
      );
    });
    final api = ApiClient(
      client: client,
      baseUrl: 'https://example.test/api/v1',
    );

    await api.login('student@example.com', 'password123');
    final profile = await api.getCurrentUser();

    expect(
      requests.first.headers['content-type'],
      contains('application/x-www-form-urlencoded'),
    );
    expect(requests.first.body, contains('username=student%40example.com'));
    expect(requests.last.headers['authorization'], 'Bearer test-token');
    expect(profile.fullName, 'Linh');
    expect(
      (await SharedPreferences.getInstance()).getString(
        'toeic_student_access_token',
      ),
      'test-token',
    );
    client.close();
  });

  test(
    'answer sync sends selected display label and explicit unanswered values',
    () async {
      SharedPreferences.setMockInitialValues({});
      late http.Request savedRequest;
      final client = MockClient((request) async {
        savedRequest = request;
        return http.Response('{"saved":2}', 200);
      });
      final api = ApiClient(
        client: client,
        baseUrl: 'https://example.test/api/v1',
      );

      await api.saveAnswers(99, {1: 'C', 2: null});

      final body = jsonDecode(savedRequest.body) as Map<String, dynamic>;
      expect(savedRequest.url.path, '/api/v1/exams/attempts/99/answers');
      expect(body['answers'], [
        {'question_id': 1, 'selected_label': 'C'},
        {'question_id': 2, 'selected_label': null},
      ]);
      client.close();
    },
  );

  test('local answer store serializes numeric question IDs safely', () async {
    SharedPreferences.setMockInitialValues({});
    await AnswerStore.write(33, {101: 'A', 102: 'D'});

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('toeic_attempt_33_answers'),
      '{"101":"A","102":"D"}',
    );
    expect(await AnswerStore.read(33, questionIds: {101, 102, 103}), {
      101: 'A',
      102: 'D',
    });

    await AnswerStore.clear(33);
    expect(await AnswerStore.read(33, questionIds: {101, 102}), isEmpty);
  });

  testWidgets(
    'reading renderer shows tables, data images, and numbered blanks',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReadingHtml(
                html:
                    '<table><tr><th>Title</th></tr><tr><td>Report</td></tr></table>'
                    '<p>Read <span class="blank" data-q="151"></span> now.</p>'
                    '<img src="data:image/png;base64,SGVsbG8="/>',
              ),
            ),
          ),
        ),
      );

      expect(find.byType(Table), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.textContaining('[ 151 ]'), findsOneWidget);
    },
  );

  test('history is kept separately for each signed-in student', () async {
    SharedPreferences.setMockInitialValues({});
    final firstStudent = HistoryStore(userId: 'student-a');
    final secondStudent = HistoryStore(userId: 'student-b');
    await firstStudent.add(
      HistoryEntry(
        attemptId: 5,
        examTitle: 'Practice',
        completedAt: DateTime.utc(2026, 3, 15),
        correct: 8,
        wrong: 2,
        skipped: 0,
        total: 10,
      ),
    );

    expect((await firstStudent.readAll()).single.attemptId, 5);
    expect(await secondStudent.readAll(), isEmpty);
  });

  testWidgets('student can start, answer, and submit an exam using the API', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((request) async {
      switch ('${request.method} ${request.url.path}') {
        case 'GET /api/v1/exams/published':
          return http.Response(
            '[{"Id":1,"Title":"TOEIC Practice","DurationMinutes":75,'
            '"QuestionCount":1}]',
            200,
          );
        case 'POST /api/v1/exams/1/start':
          return http.Response(
            jsonEncode({
              'attempt_id': 44,
              'exam': {
                'id': 1,
                'title': 'TOEIC Practice',
                'duration_minutes': 75,
              },
              'deadline_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 75))
                  .toIso8601String(),
              'parts': [
                {
                  'PartNumber': 6,
                  'Direction': 'Choose the best answer for the blank.',
                  'questions': [],
                  'groups': [
                    {
                      'Title': 'Questions 137-137',
                      'passages': [
                        {
                          'Title': 'Office notice',
                          'ContentHtml':
                              '<table><tr><th>Topic</th></tr>'
                              '<tr><td>Schedule</td></tr></table>'
                              '<p>Meeting <span class="blank" data-q="137"></span></p>'
                              '<img src="data:image/png;base64,SGVsbG8="/>',
                        },
                      ],
                      'questions': [
                        {
                          'id': 10,
                          'display_no': 137,
                          'content': 'The meeting will take place _____.',
                          'options': [
                            {'display_label': 'A', 'content': 'on Friday'},
                            {'display_label': 'B', 'content': 'at Friday'},
                          ],
                        },
                      ],
                    },
                  ],
                },
              ],
            }),
            200,
          );
        case 'POST /api/v1/exams/attempts/44/submit':
          return http.Response(
            jsonEncode({
              'attempt_id': 44,
              'correct': 1,
              'wrong': 0,
              'skipped': 0,
              'total': 1,
              'results': [
                {
                  'question_id': 10,
                  'display_no': 137,
                  'original_no': 137,
                  'selected_label': 'A',
                  'correct_label': 'A',
                  'is_correct': true,
                },
              ],
            }),
            200,
          );
        default:
          return http.Response('{"detail":"Unexpected API request"}', 404);
      }
    });
    final api = ApiClient(client: client, baseUrl: 'https://mock.test/api/v1');

    await tester.pumpWidget(
      MaterialApp(
        home: StudentHomeScreen(
          api: api,
          profile: const StudentProfile(
            id: 'student-a',
            email: 'student@example.com',
            fullName: 'Linh Nguyen',
          ),
          onLogout: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bắt đầu thi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bắt đầu').last);
    await tester.pumpAndSettle();

    expect(find.byType(Table), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('[ 137 ]'), findsOneWidget);
    expect(find.text('Choose the best answer for the blank.'), findsOneWidget);

    await tester.tap(find.text('on Friday'));
    await tester.pump();
    await tester.tap(find.text('Nộp bài'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nộp bài').last);
    await tester.pumpAndSettle();

    expect(find.text('Kết quả bài thi'), findsOneWidget);
    expect(find.text('1 / 1 câu đúng'), findsWidgets);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Về danh sách đề'));
    await tester.pumpAndSettle();
    expect(find.text('TOEIC Practice'), findsOneWidget);
    expect(find.textContaining('Không thể bắt đầu đề thi:'), findsNothing);
    client.close();
  });
}
