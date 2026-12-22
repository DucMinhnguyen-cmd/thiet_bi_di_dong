import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../models/exam_models.dart';

enum _Filter {
  all('Tất cả'),
  correct('Đúng'),
  wrong('Sai'),
  skipped('Bỏ qua');

  const _Filter(this.label);

  final String label;
}

_Filter _statusOf(QuestionResult result) => result.selectedLabel == null
    ? _Filter.skipped
    : result.isCorrect == true
    ? _Filter.correct
    : _Filter.wrong;

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.attempt, required this.result});

  final AttemptSession attempt;
  final AttemptResult result;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  _Filter _filter = _Filter.all;

  late final Map<int, AttemptQuestion> _questions = {
    for (final entry in widget.attempt.questions)
      entry.question.id: entry.question,
  };

  @override
  Widget build(BuildContext context) {
    final items = widget.result.results
        .where((item) => _filter == _Filter.all || _statusOf(item) == _filter)
        .toList(growable: false);
    return Scaffold(
      appBar: AppBar(title: const Text('Xem lại đáp án')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  for (final filter in _Filter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(filter.label),
                        selected: _filter == filter,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _filter = filter),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Center(child: Text('Không có câu nào trong mục này.'))
                  : ListView.builder(
                      key: ValueKey(_filter),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: items.length,
                      itemBuilder: (context, index) => _ReviewCard(
                        item: items[index],
                        question: _questions[items[index].questionId],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.item, required this.question});

  final QuestionResult item;
  final AttemptQuestion? question;

  String _answerText(String label) {
    for (final option in question?.options ?? const <AttemptOption>[]) {
      if (option.displayLabel == label) return '$label. ${option.content}';
    }
    return label;
  }

  @override
  Widget build(BuildContext context) {
    final status = _statusOf(item);
    final color = switch (status) {
      _Filter.correct => teal,
      _Filter.wrong => const Color(0xFFB91C1C),
      _ => muted,
    };
    final selected = item.selectedLabel;
    final content = question?.content.trim() ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Câu ${item.displayNo}',
                    style: const TextStyle(
                      color: ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  status.label,
                  style: TextStyle(color: color, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              content.isEmpty
                  ? 'Chỗ trống [${item.displayNo}] trong đoạn văn.'
                  : content,
              style: const TextStyle(height: 1.45),
            ),
            const Divider(height: 22),
            Text(
              'Bạn chọn: '
              '${selected == null ? 'Chưa chọn' : _answerText(selected)}',
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Đáp án đúng: ${_answerText(item.correctLabel)}',
              style: const TextStyle(color: teal, fontWeight: FontWeight.w700),
            ),
            if (item.hint.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F3FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('Gợi ý: ${item.hint}'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
