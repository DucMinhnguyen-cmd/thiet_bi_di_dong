import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../models/exam_models.dart';
import '../services/answer_store.dart';
import '../services/api_client.dart';
import '../utils/time_utils.dart';
import '../widgets/reading_html.dart';
import 'result_screen.dart';

class ExamScreen extends StatefulWidget {
  const ExamScreen({super.key, required this.api, required this.attempt});

  final ApiClient api;
  final AttemptSession attempt;

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> with WidgetsBindingObserver {
  final Map<int, String> _answers = {};
  final Set<int> _unsentIds = {};
  final ValueNotifier<Duration> _remainingNotifier = ValueNotifier(
    Duration.zero,
  );
  final ValueNotifier<String?> _timeUpError = ValueNotifier(null);
  Timer? _ticker;
  Timer? _saveDebounce;
  Timer? _retryTimer;
  Future<void> _saveTail = Future<void>.value();
  int _currentIndex = 0;
  int _retryCount = 0;
  bool _isSubmitting = false;
  bool _isSaving = false;
  bool _hasSaved = false;
  bool _timeUp = false;
  String? _saveError;

  late final List<AttemptQuestionEntry> _questions = widget.attempt.questions;

  Duration get _remaining => _remainingNotifier.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _remainingNotifier.value = remainingUntil(
      widget.attempt.deadlineAt,
      DateTime.now(),
    );
    _answers.addAll(widget.attempt.savedAnswers);
    _hasSaved = _answers.isNotEmpty;
    _restoreLocalAnswers();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    if (_remaining == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _expire());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _saveDebounce?.cancel();
    _retryTimer?.cancel();
    _remainingNotifier.dispose();
    _timeUpError.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  Future<void> _restoreLocalAnswers() async {
    try {
      if (!await AnswerStore.exists(widget.attempt.id)) return;
      final questionIds = _questions.map((entry) => entry.question.id).toSet();
      final local = await AnswerStore.read(
        widget.attempt.id,
        questionIds: questionIds,
      );
      if (!mounted || _isSubmitting) return;
      // Bản lưu trên máy mới hơn server (có thể còn thay đổi chưa gửi).
      setState(() {
        _answers
          ..clear()
          ..addAll(local);
      });
      _unsentIds.addAll(questionIds);
      _flushPendingAnswers();
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _saveError = 'Không đọc được lựa chọn lưu tạm: $error');
      }
    }
  }

  Future<void> _persistAnswersLocally() async {
    try {
      await AnswerStore.write(widget.attempt.id, _answers);
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => _saveError = 'Không lưu được lựa chọn trên thiết bị: $error',
        );
      }
    }
  }

  void _tick() {
    if (!mounted || _timeUp) return;
    final next = remainingUntil(widget.attempt.deadlineAt, DateTime.now());
    setState(() => _remainingNotifier.value = next);
    if (next == Duration.zero) _expire();
  }

  /// Hết giờ: khóa đáp án, đóng mọi hộp thoại rồi tự nộp.
  void _expire() {
    if (!mounted || _timeUp) return;
    _ticker?.cancel();
    setState(() {
      _timeUp = true;
      _remainingNotifier.value = Duration.zero;
    });
    _closeOverlays();
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _TimeUpDialog(
        error: _timeUpError,
        onRetry: () {
          _retryTimer?.cancel();
          _submit();
        },
      ),
    );
    _submit();
  }

  void _closeOverlays() {
    final route = ModalRoute.of(context);
    if (route == null) return;
    Navigator.of(context).popUntil((other) => other == route);
  }

  void _selectAnswer(int questionId, String label) {
    if (_isSubmitting || _timeUp) return;
    if (remainingUntil(widget.attempt.deadlineAt, DateTime.now()) ==
        Duration.zero) {
      _expire();
      return;
    }
    setState(() {
      if (_answers[questionId] == label) {
        _answers.remove(questionId);
      } else {
        _answers[questionId] = label;
      }
      _saveError = null;
      _hasSaved = false;
    });
    _persistAnswersLocally();
    _unsentIds.add(questionId);
    _saveDebounce?.cancel();
    _saveDebounce = Timer(
      const Duration(milliseconds: 650),
      _flushPendingAnswers,
    );
  }

  Map<int, String?> get _allAnswers => {
    for (final entry in _questions)
      entry.question.id: _answers[entry.question.id],
  };

  void _flushPendingAnswers() {
    if (_isSubmitting || _timeUp || _unsentIds.isEmpty || !mounted) return;
    final ids = Set<int>.of(_unsentIds);
    _unsentIds.clear();
    final snapshot = {for (final id in ids) id: _answers[id]};
    setState(() {
      _isSaving = true;
      _saveError = null;
    });
    _saveTail = _saveTail.then((_) async {
      try {
        await widget.api.saveAnswers(widget.attempt.id, snapshot);
        if (mounted) {
          setState(() {
            _isSaving = false;
            _saveError = null;
            _hasSaved = _unsentIds.isEmpty;
          });
        }
      } on Exception catch (error) {
        // Giữ lại để gửi cùng lần lưu sau.
        _unsentIds.addAll(ids);
        if (mounted) {
          setState(() {
            _isSaving = false;
            _saveError = 'Chưa đồng bộ được câu trả lời: $error';
          });
        }
      }
    });
  }

  Future<void> _openQuestionNavigator() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _QuestionNavigator(
        questions: _questions,
        answeredIds: _answers.keys.toSet(),
        remaining: _remainingNotifier,
      ),
    );
    if (selected == null || !mounted || _timeUp) return;
    if (selected < 0) {
      await _confirmSubmit();
    } else {
      setState(() => _currentIndex = selected);
    }
  }

  Future<void> _confirmSubmit() async {
    if (_isSubmitting || _timeUp) return;
    final unanswered = _questions.length - _answers.length;
    final shouldSubmit = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Nộp bài?'),
        content: Text(
          unanswered == 0
              ? 'Bạn đã trả lời tất cả ${_questions.length} câu. '
                    'Sau khi nộp không thể sửa đáp án.'
              : 'Bạn còn $unanswered câu chưa làm trên tổng '
                    '${_questions.length} câu. Sau khi nộp không thể sửa đáp án.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Làm tiếp'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Nộp bài'),
          ),
        ],
      ),
    );
    if (shouldSubmit == true && !_timeUp) await _submit();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !mounted) return;
    _saveDebounce?.cancel();
    setState(() => _isSubmitting = true);
    _timeUpError.value = null;
    try {
      await _saveTail;
      AttemptResult result;
      try {
        result = await widget.api.submitAttempt(widget.attempt.id, _allAnswers);
      } on ApiException catch (error) {
        if (error.statusCode != 409) rethrow;
        result = await widget.api.getAttemptResult(widget.attempt.id);
      }
      final historyEntry = HistoryEntry(
        attemptId: result.attemptId,
        examTitle: widget.attempt.title,
        completedAt: DateTime.now(),
        correct: result.correct,
        wrong: result.wrong,
        skipped: result.skipped,
        total: result.total,
      );
      await AnswerStore.clear(widget.attempt.id);
      if (!mounted) return;
      // Phải đóng hộp thoại trước, nếu không sẽ thay nhầm route của hộp thoại.
      _ticker?.cancel();
      _closeOverlays();
      Navigator.of(context).pushReplacement<void, HistoryEntry>(
        MaterialPageRoute<void>(
          builder: (_) => ResultScreen(attempt: widget.attempt, result: result),
        ),
        result: historyEntry,
      );
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _saveError = 'Không thể nộp bài: $error';
      });
      if (_timeUp) {
        _timeUpError.value = error is ApiException && error.statusCode != null
            ? 'Không thể nộp bài: $error'
            : 'Chưa nộp được bài vì không kết nối được máy chủ.';
        final seconds = (3 << _retryCount).clamp(3, 30);
        if (_retryCount < 4) _retryCount++;
        _retryTimer?.cancel();
        _retryTimer = Timer(Duration(seconds: seconds), _submit);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_saveError!),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  void _showExitDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Đang làm bài thi'),
        content: const Text(
          'Đồng hồ vẫn tiếp tục chạy trong lúc làm bài. Bạn có thể ở lại '
          'hoặc nộp bài sớm.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _confirmSubmit();
            },
            child: const Text('Nộp bài sớm'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_questions.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Lỗi đề thi')),
        body: const Center(child: Text('Đề thi không có câu hỏi để làm.')),
      );
    }
    final entry = _questions[_currentIndex];
    final currentQuestion = entry.question;
    return PopScope<void>(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _ExamHeader(
                title: widget.attempt.title,
                partNumber: entry.partNumber,
                remaining: _remaining,
                position: _currentIndex + 1,
                total: _questions.length,
                answered: _answers.length,
                isSaving: _isSaving,
                hasSaved: _hasSaved,
                saveError: _saveError,
                onExit: _showExitDialog,
                onOpenList: _openQuestionNavigator,
              ),
              if (_remaining <= warningThreshold && _remaining > Duration.zero)
                const _TimeWarning(),
              Expanded(
                child: Column(
                  children: [
                    if (entry.group != null)
                      Expanded(
                        flex: 5,
                        child: _PassagePanel(group: entry.group!),
                      ),
                    Expanded(
                      flex: entry.group == null ? 1 : 5,
                      child: _QuestionPanel(
                        key: ValueKey(currentQuestion.id),
                        entry: entry,
                        // Hướng dẫn chỉ hiện ở câu đầu mỗi Part cho đỡ chiếm chỗ.
                        direction:
                            _currentIndex == 0 ||
                                _questions[_currentIndex - 1].partNumber !=
                                    entry.partNumber
                            ? entry.direction
                            : '',
                        selectedLabel: _answers[currentQuestion.id],
                        onSelect: (label) =>
                            _selectAnswer(currentQuestion.id, label),
                      ),
                    ),
                  ],
                ),
              ),
              _ExamFooter(
                isFirst: _currentIndex == 0,
                isLast: _currentIndex == _questions.length - 1,
                isSubmitting: _isSubmitting || _timeUp,
                onPrevious: () => setState(() => _currentIndex--),
                onNext: () => setState(() => _currentIndex++),
                onSubmit: _confirmSubmit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const warningThreshold = Duration(minutes: 5);

class _ExamHeader extends StatelessWidget {
  const _ExamHeader({
    required this.title,
    required this.partNumber,
    required this.remaining,
    required this.position,
    required this.total,
    required this.answered,
    required this.isSaving,
    required this.hasSaved,
    required this.saveError,
    required this.onExit,
    required this.onOpenList,
  });

  final String title;
  final int partNumber;
  final Duration remaining;
  final int position;
  final int total;
  final int answered;
  final bool isSaving;
  final bool hasSaved;
  final String? saveError;
  final VoidCallback onExit;
  final VoidCallback onOpenList;

  @override
  Widget build(BuildContext context) {
    final status = isSaving
        ? 'Đang lưu…'
        : saveError != null
        ? 'Lỗi lưu'
        : hasSaved
        ? 'Đã tự động lưu'
        : 'Chưa lưu';
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(8, 4, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Thoát bài thi',
                onPressed: onExit,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _Pill(
                text: 'Part $partNumber',
                color: ink,
                background: const Color(0xFFE8EEFF),
              ),
              const SizedBox(width: 8),
              _TimerPill(remaining: remaining),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Câu $position/$total',
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '$status · $answered đã làm',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: saveError != null
                              ? const Color(0xFFB91C1C)
                              : hasSaved
                              ? teal
                              : muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      LinearProgressIndicator(
                        value: total == 0 ? 0 : answered / total,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(10),
                        backgroundColor: const Color(0xFFE2E8F0),
                        color: teal,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: onOpenList,
                  icon: const Icon(Icons.grid_view_rounded, size: 18),
                  label: const Text('Danh sách câu'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _TimerPill extends StatelessWidget {
  const _TimerPill({required this.remaining});

  final Duration remaining;

  @override
  Widget build(BuildContext context) {
    final urgent = remaining <= warningThreshold;
    return _Pill(
      text: formatRemainingTime(remaining),
      color: urgent ? const Color(0xFFB91C1C) : ink,
      background: urgent ? const Color(0xFFFEE2E2) : const Color(0xFFE8EEFF),
    );
  }
}

class _TimeWarning extends StatelessWidget {
  const _TimeWarning();

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFEE2E2),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Row(
      children: [
        Icon(Icons.warning_amber_rounded, color: Color(0xFF991B1B)),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Còn dưới 5 phút. Hãy kiểm tra lại các câu chưa làm.',
            style: TextStyle(color: Color(0xFF991B1B), fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

class _TimeUpDialog extends StatelessWidget {
  const _TimeUpDialog({required this.error, required this.onRetry});

  final ValueNotifier<String?> error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: false,
    child: ValueListenableBuilder<String?>(
      valueListenable: error,
      builder: (context, message, _) => AlertDialog(
        icon: message == null
            ? const Center(child: CircularProgressIndicator())
            : const Icon(Icons.cloud_off, color: Color(0xFFB91C1C), size: 36),
        title: const Text('Đã hết giờ làm bài', textAlign: TextAlign.center),
        content: Text(
          message == null
              ? 'Bài làm đang được tự động nộp. Bạn không thể thay đổi đáp án.'
              : '$message\n\nỨng dụng sẽ tự thử lại. Bạn không thể thay đổi '
                    'đáp án.',
          textAlign: TextAlign.center,
        ),
        actions: [
          if (message != null)
            FilledButton(onPressed: onRetry, child: const Text('Thử lại ngay')),
        ],
      ),
    ),
  );
}

class _QuestionNavigator extends StatelessWidget {
  const _QuestionNavigator({
    required this.questions,
    required this.answeredIds,
    required this.remaining,
  });

  final List<AttemptQuestionEntry> questions;
  final Set<int> answeredIds;
  final ValueNotifier<Duration> remaining;

  @override
  Widget build(BuildContext context) {
    final parts = <int, List<int>>{};
    for (var index = 0; index < questions.length; index++) {
      parts.putIfAbsent(questions[index].partNumber, () => []).add(index);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Danh sách câu',
                      style: TextStyle(
                        color: ink,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ValueListenableBuilder<Duration>(
                    valueListenable: remaining,
                    builder: (context, value, _) =>
                        _TimerPill(remaining: value),
                  ),
                ],
              ),
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Đã làm ${answeredIds.length}/${questions.length}',
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Icon(Icons.square_rounded, size: 16, color: ink),
                  const Text(' Đã làm   '),
                  const Icon(Icons.crop_square, size: 18, color: muted),
                  const Text(' Chưa làm'),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final part in parts.entries) _partCard(context, part),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Đóng'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, -1),
                  child: const Text('Nộp bài'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _partCard(BuildContext context, MapEntry<int, List<int>> part) {
    final indexes = part.value;
    final first = questions[indexes.first].question.displayNo;
    final last = questions[indexes.last].question.displayNo;
    final done = indexes
        .where((i) => answeredIds.contains(questions[i].question.id))
        .length;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Part ${part.key} ($first-$last)',
                    style: const TextStyle(
                      color: ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '$done/${indexes.length} câu',
                  style: const TextStyle(color: muted),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 5,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.25,
              children: [for (final index in indexes) _cell(context, index)],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cell(BuildContext context, int index) {
    final question = questions[index].question;
    final answered = answeredIds.contains(question.id);
    return OutlinedButton(
      onPressed: () => Navigator.pop(context, index),
      style: OutlinedButton.styleFrom(
        foregroundColor: answered ? Colors.white : ink,
        backgroundColor: answered ? ink : Colors.white,
        side: BorderSide(color: answered ? ink : line),
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
      ),
      child: Text('${question.displayNo}'),
    );
  }
}

class _PassagePanel extends StatelessWidget {
  const _PassagePanel({required this.group});

  final AttemptQuestionGroup group;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 8),
          child: Row(
            children: [
              const Icon(Icons.article_outlined, size: 17, color: teal),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  group.title.isEmpty ? 'Bài đọc' : group.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              for (final passage in group.passages) ...[
                if (passage.title.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Text(
                      passage.title,
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ReadingHtml(html: passage.contentHtml),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _QuestionPanel extends StatelessWidget {
  const _QuestionPanel({
    super.key,
    required this.entry,
    required this.direction,
    required this.selectedLabel,
    required this.onSelect,
  });

  final AttemptQuestionEntry entry;
  final String direction;
  final String? selectedLabel;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final question = entry.question;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (direction.trim().isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                direction,
                style: const TextStyle(
                  color: ink,
                  fontSize: 12,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8EEFF),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  'Câu ${question.displayNo}',
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Part ${entry.partNumber}',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            question.content,
            style: const TextStyle(
              color: Color(0xFF1E293B),
              fontSize: 16,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          for (final option in question.options)
            _AnswerOption(
              option: option,
              selected: selectedLabel == option.displayLabel,
              onTap: () => onSelect(option.displayLabel),
            ),
          if (selectedLabel != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => onSelect(selectedLabel!),
                icon: const Icon(Icons.backspace_outlined, size: 16),
                label: const Text('Bỏ chọn'),
              ),
            ),
        ],
      ),
    );
  }
}

class _AnswerOption extends StatelessWidget {
  const _AnswerOption({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AttemptOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: selected ? const Color(0xFFE9F7F5) : Colors.white,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? teal : line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? teal : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  option.displayLabel,
                  style: TextStyle(
                    color: selected ? Colors.white : ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  option.content,
                  style: const TextStyle(color: Color(0xFF334155), height: 1.4),
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle, color: teal, size: 19),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ExamFooter extends StatelessWidget {
  const _ExamFooter({
    required this.isFirst,
    required this.isLast,
    required this.isSubmitting,
    required this.onPrevious,
    required this.onNext,
    required this.onSubmit,
  });

  final bool isFirst;
  final bool isLast;
  final bool isSubmitting;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: isFirst || isSubmitting ? null : onPrevious,
            child: const Text('Câu trước', maxLines: 1),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            onPressed: isLast || isSubmitting ? null : onNext,
            child: const Text('Câu tiếp', maxLines: 1),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            onPressed: isSubmitting ? null : onSubmit,
            style: FilledButton.styleFrom(backgroundColor: teal),
            child: const Text('Nộp bài', maxLines: 1),
          ),
        ),
      ],
    ),
  );
}
