import 'package:material_ui/material_ui.dart';

import '../app_theme.dart';
import '../models/exam_models.dart';
import '../services/api_client.dart';
import '../services/history_store.dart';
import 'exam_screen.dart';

class StudentHomeScreen extends StatefulWidget {
  const StudentHomeScreen({
    super.key,
    required this.api,
    required this.profile,
    required this.onLogout,
  });

  final ApiClient api;
  final StudentProfile profile;
  final Future<void> Function() onLogout;

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen> {
  late final HistoryStore _historyStore;
  final _examKey = GlobalKey<_ExamListScreenState>();
  final _historyKey = GlobalKey<_HistoryScreenState>();
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    _historyStore = HistoryStore(userId: widget.profile.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: IndexedStack(
        index: _selectedTab,
        children: [
          _ExamListScreen(
            key: _examKey,
            api: widget.api,
            profile: widget.profile,
            historyStore: _historyStore,
          ),
          _HistoryScreen(key: _historyKey, historyStore: _historyStore),
          _AccountScreen(profile: widget.profile, onLogout: widget.onLogout),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _selectedTab,
      onDestinationSelected: (index) {
        setState(() => _selectedTab = index);
        if (index == 0) _examKey.currentState?.reload();
        if (index == 1) _historyKey.currentState?.reload();
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.menu_book_outlined),
          selectedIcon: Icon(Icons.menu_book),
          label: 'Đề thi',
        ),
        NavigationDestination(
          icon: Icon(Icons.history_outlined),
          selectedIcon: Icon(Icons.history),
          label: 'Lịch sử',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Tài khoản',
        ),
      ],
    ),
  );
}

class _ExamListScreen extends StatefulWidget {
  const _ExamListScreen({
    super.key,
    required this.api,
    required this.profile,
    required this.historyStore,
  });

  final ApiClient api;
  final StudentProfile profile;
  final HistoryStore historyStore;

  @override
  State<_ExamListScreen> createState() => _ExamListScreenState();
}

class _ExamListScreenState extends State<_ExamListScreen> {
  late Future<List<ExamSummary>> _exams;

  @override
  void initState() {
    super.initState();
    _exams = widget.api.getPublishedExams();
  }

  void reload() {
    if (!mounted) return;
    final exams = widget.api.getPublishedExams();
    setState(() {
      _exams = exams;
    });
  }

  Future<void> _refresh() async {
    reload();
    try {
      await _exams;
    } catch (_) {
      // The error is rendered by the FutureBuilder below.
    }
  }

  Future<void> _startExam(ExamSummary exam) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bắt đầu làm bài?'),
        content: Text(
          '${exam.title}\n${exam.questionCount} câu · '
          '${exam.durationMinutes} phút.\n'
          'Thời gian bắt đầu tính ngay khi mở đề.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bắt đầu'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final attempt = await widget.api.startAttempt(exam.id);
      if (!mounted) return;
      final historyEntry = await Navigator.of(context).push<HistoryEntry>(
        MaterialPageRoute(
          builder: (_) => ExamScreen(api: widget.api, attempt: attempt),
        ),
      );
      if (historyEntry != null) {
        await widget.historyStore.add(historyEntry);
        reload();
      }
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (error) {
      if (mounted) _showMessage('Không thể bắt đầu đề thi: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<List<ExamSummary>>(
      future: _exams,
      builder: (context, snapshot) {
        final exams = snapshot.data ?? const <ExamSummary>[];
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            _HomeHeader(profile: widget.profile),
            const SizedBox(height: 22),
            _OverviewCard(historyStore: widget.historyStore),
            const SizedBox(height: 26),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Đề thi sẵn sàng',
                    style: TextStyle(
                      color: ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (snapshot.hasData)
                  Text(
                    '${exams.length} đề',
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (snapshot.hasError)
              _InlineError(message: '${snapshot.error}', onRetry: reload)
            else if (exams.isEmpty)
              const _EmptyExams()
            else
              ...exams.map(
                (exam) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ExamCard(exam: exam, onStart: () => _startExam(exam)),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.profile});

  final StudentProfile profile;

  @override
  Widget build(BuildContext context) {
    final name = profile.fullName?.trim();
    final firstName = name == null || name.isEmpty
        ? profile.email.split('@').first
        : name.split(RegExp(r'\s+')).last;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Xin chào,', style: TextStyle(color: muted)),
              const SizedBox(height: 3),
              Text(
                firstName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: const Color(0xFFE8EEFF),
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Text(
            firstName.characters.firstOrNull?.toUpperCase() ?? 'T',
            style: const TextStyle(
              color: ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.historyStore});

  final HistoryStore historyStore;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<HistoryEntry>>(
    future: historyStore.readAll(),
    builder: (context, snapshot) {
      final history = snapshot.data ?? const <HistoryEntry>[];
      final totalQuestions = history.fold<int>(
        0,
        (sum, entry) => sum + entry.total,
      );
      final correct = history.fold<int>(0, (sum, entry) => sum + entry.correct);
      final accuracy = totalQuestions == 0
          ? 0
          : (correct / totalQuestions * 100).round();
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF1E3A8A), Color(0xFF3658B5)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Hành trình TOEIC của bạn',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(Icons.auto_awesome, color: Color(0xFFFDE68A)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _OverviewMetric(label: 'Đề đã thi', value: '${history.length}'),
                const SizedBox(width: 28),
                _OverviewMetric(
                  label: 'Độ chính xác',
                  value: totalQuestions == 0 ? '—' : '$accuracy%',
                ),
              ],
            ),
            if (snapshot.hasError) ...[
              const SizedBox(height: 8),
              const Text(
                'Không tải được thống kê lưu trên thiết bị.',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.w800,
        ),
      ),
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
    ],
  );
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.exam, required this.onStart});

  final ExamSummary exam;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFE8EEFF),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.description_outlined, color: ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exam.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (exam.description?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 5),
                      Text(
                        exam.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 13),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.quiz_outlined, size: 17, color: muted),
              const SizedBox(width: 6),
              Text(
                '${exam.questionCount} câu',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(width: 18),
              const Icon(Icons.timer_outlined, size: 17, color: muted),
              const SizedBox(width: 6),
              Text(
                '${exam.durationMinutes} phút',
                style: const TextStyle(color: muted),
              ),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Bắt đầu thi'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _EmptyExams extends StatelessWidget {
  const _EmptyExams();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: line),
    ),
    child: const Column(
      children: [
        Icon(Icons.inbox_outlined, size: 38, color: muted),
        SizedBox(height: 10),
        Text(
          'Chưa có đề thi được xuất bản',
          style: TextStyle(color: ink, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 5),
        Text(
          'Kéo xuống để tải lại danh sách.',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
      ],
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF2F2),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFFECACA)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: const TextStyle(color: Color(0xFF991B1B))),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Thử lại'),
        ),
      ],
    ),
  );
}

class _HistoryScreen extends StatefulWidget {
  const _HistoryScreen({super.key, required this.historyStore});

  final HistoryStore historyStore;

  @override
  State<_HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<_HistoryScreen> {
  late Future<List<HistoryEntry>> _history;

  @override
  void initState() {
    super.initState();
    _history = widget.historyStore.readAll();
  }

  void reload() {
    if (mounted) setState(() => _history = widget.historyStore.readAll());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<HistoryEntry>>(
    future: _history,
    builder: (context, snapshot) {
      final entries = snapshot.data ?? const <HistoryEntry>[];
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          const Text(
            'Lịch sử thi',
            style: TextStyle(
              color: ink,
              fontSize: 23,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Lịch sử được lưu trên thiết bị này.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 18),
          if (snapshot.connectionState == ConnectionState.waiting)
            const Center(child: CircularProgressIndicator())
          else if (snapshot.hasError)
            _InlineError(message: '${snapshot.error}', onRetry: reload)
          else if (entries.isEmpty)
            const _EmptyHistory()
          else
            ...entries.map(
              (entry) => Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(14),
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFE8EEFF),
                    child: Text(
                      '${(entry.accuracy * 100).round()}%',
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  title: Text(
                    entry.examTitle,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${entry.completedAt.toLocal().toString().substring(0, 16)}\n'
                    '${entry.correct} đúng · ${entry.wrong} sai · '
                    '${entry.skipped} bỏ qua',
                  ),
                  isThreeLine: true,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 56),
    child: Column(
      children: [
        Icon(Icons.history, size: 42, color: muted),
        SizedBox(height: 12),
        Text(
          'Bạn chưa hoàn thành lượt thi nào.',
          style: TextStyle(color: muted),
        ),
      ],
    ),
  );
}

class _AccountScreen extends StatelessWidget {
  const _AccountScreen({required this.profile, required this.onLogout});

  final StudentProfile profile;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
    children: [
      const Text(
        'Tài khoản',
        style: TextStyle(color: ink, fontSize: 23, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 20),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 27,
                backgroundColor: Color(0xFFE8EEFF),
                child: Icon(Icons.person, color: ink, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.fullName?.trim().isNotEmpty == true
                          ? profile.fullName!
                          : 'Học viên',
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(profile.email, style: const TextStyle(color: muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Column(
          children: [
            const ListTile(
              leading: Icon(Icons.info_outline, color: teal),
              title: Text('TOEIC Reading'),
              subtitle: Text('Ứng dụng luyện thi dành cho học viên'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout, color: Color(0xFFB91C1C)),
              title: const Text('Đăng xuất'),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Đăng xuất tài khoản?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Hủy'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Đăng xuất'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) await onLogout();
              },
            ),
          ],
        ),
      ),
    ],
  );
}
