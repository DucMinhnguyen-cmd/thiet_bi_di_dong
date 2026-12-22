import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../models/exam_models.dart';
import 'review_screen.dart';

class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.attempt, required this.result});

  final AttemptSession attempt;
  final AttemptResult result;

  @override
  Widget build(BuildContext context) {
    final double percentage = result.total == 0
        ? 0
        : result.correct / result.total;
    final partByDisplayNo = {
      for (final entry in attempt.questions)
        entry.question.displayNo: entry.partNumber,
    };
    final partResults = <int, List<QuestionResult>>{};
    for (final item in result.results) {
      final partNumber = partByDisplayNo[item.displayNo];
      if (partNumber != null) {
        partResults.putIfAbsent(partNumber, () => []).add(item);
      }
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
          children: [
            const Text(
              'Kết quả bài thi',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ink,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              attempt.title,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 24,
                  horizontal: 18,
                ),
                child: Column(
                  children: [
                    SizedBox(
                      width: 140,
                      height: 140,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 140,
                            height: 140,
                            child: CircularProgressIndicator(
                              value: percentage,
                              strokeWidth: 12,
                              strokeCap: StrokeCap.round,
                              backgroundColor: const Color(0xFFE2E8F0),
                              color: teal,
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${(percentage * 100).round()}%',
                                style: const TextStyle(
                                  color: ink,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const Text(
                                'độ chính xác',
                                style: TextStyle(color: muted),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${result.correct} / ${result.total} câu đúng',
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _ResultMetric(
                          label: 'Đúng',
                          value: result.correct,
                          color: teal,
                          icon: Icons.check_circle_outline,
                        ),
                        _ResultMetric(
                          label: 'Sai',
                          value: result.wrong,
                          color: const Color(0xFFDC2626),
                          icon: Icons.cancel_outlined,
                        ),
                        _ResultMetric(
                          label: 'Bỏ qua',
                          value: result.skipped,
                          color: muted,
                          icon: Icons.remove_circle_outline,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'Phân tích theo phần',
              style: TextStyle(
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            for (final partNumber in [5, 6, 7])
              _PartResultCard(
                partNumber: partNumber,
                results: partResults[partNumber] ?? const [],
              ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      ReviewScreen(attempt: attempt, result: result),
                ),
              ),
              icon: const Icon(Icons.visibility_outlined),
              label: const Text('Xem lại đáp án'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.home_outlined),
              label: const Text('Về danh sách đề'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultMetric extends StatelessWidget {
  const _ResultMetric({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(height: 5),
        Text(
          '$value',
          style: TextStyle(
            color: color,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(label, style: const TextStyle(color: muted, fontSize: 12)),
      ],
    ),
  );
}

class _PartResultCard extends StatelessWidget {
  const _PartResultCard({required this.partNumber, required this.results});

  final int partNumber;
  final List<QuestionResult> results;

  static const _names = {
    5: 'Hoàn thành câu',
    6: 'Hoàn thành đoạn văn',
    7: 'Đọc hiểu',
  };

  @override
  Widget build(BuildContext context) {
    final correct = results.where((item) => item.isCorrect == true).length;
    final skipped = results.where((item) => item.selectedLabel == null).length;
    final wrong = results.length - correct - skipped;
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Part $partNumber',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        _names[partNumber] ?? '',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  results.isEmpty
                      ? 'Đề không có câu'
                      : '$correct/${results.length} câu đúng',
                  style: const TextStyle(
                    color: teal,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (results.isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  height: 9,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (count, color) in [
                        (correct, teal),
                        (wrong, const Color(0xFFCB5A63)),
                        (skipped, const Color(0xFFC7C7D1)),
                      ])
                        if (count > 0)
                          Expanded(
                            flex: count,
                            child: ColoredBox(color: color),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
