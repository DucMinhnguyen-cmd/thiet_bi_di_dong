import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'models/exam_models.dart';
import 'screens/auth_screen.dart';
import 'screens/student_home_screen.dart';
import 'services/api_client.dart';

class ToeicStudentApp extends StatefulWidget {
  const ToeicStudentApp({super.key});

  @override
  State<ToeicStudentApp> createState() => _ToeicStudentAppState();
}

class _ToeicStudentAppState extends State<ToeicStudentApp> {
  final ApiClient _api = ApiClient();
  StudentProfile? _profile;
  Object? _startupError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    setState(() {
      _loading = true;
      _startupError = null;
    });
    try {
      await _api.restoreToken();
      if (_api.token != null) {
        _profile = await _api.getCurrentUser();
      }
    } on ApiException catch (error) {
      // 400: tài khoản bị khóa, 404: tài khoản không còn. Token không dùng được
      // nữa nên phải về màn đăng nhập thay vì kẹt ở "Thử lại".
      if (const {400, 401, 403, 404}.contains(error.statusCode)) {
        await _api.logout();
        _profile = null;
      } else {
        _startupError = error;
      }
    } catch (error) {
      _startupError = error;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _authenticated(StudentProfile profile) {
    setState(() {
      _profile = profile;
      _startupError = null;
    });
  }

  Future<void> _logout() async {
    await _api.logout();
    if (mounted) setState(() => _profile = null);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TOEIC Reading',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    home: _loading
        ? const _LoadingScreen()
        : _startupError != null
        ? _StartupErrorScreen(error: _startupError!, onRetry: _restoreSession)
        : _profile == null
        ? AuthScreen(api: _api, onAuthenticated: _authenticated)
        : StudentHomeScreen(api: _api, profile: _profile!, onLogout: _logout),
  );
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 48, color: muted),
              const SizedBox(height: 16),
              const Text(
                'Chưa thể kết nối máy chủ',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text('$error', textAlign: TextAlign.center),
              const SizedBox(height: 20),
              ElevatedButton(onPressed: onRetry, child: const Text('Thử lại')),
            ],
          ),
        ),
      ),
    ),
  );
}
