import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:local_auth/local_auth.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/api_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/error_parser.dart';
import '../../../core/utils/validators.dart';
import '../data/auth_repository.dart';
import '../providers/auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;
  bool _isUnverified = false;
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _canUseBiometrics = false;

  @override
  void initState() {
    super.initState();
    _checkBiometrics();
  }

  Future<bool> _deviceSupportsBiometrics() async {
    if (kIsWeb) return false;
    try {
      return await _localAuth.canCheckBiometrics &&
          await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<void> _checkBiometrics() async {
    if (!await _deviceSupportsBiometrics()) return;
    try {
      final creds = await DioClient.getBiometricCreds();
      if (creds != null && mounted) setState(() => _canUseBiometrics = true);
    } catch (_) {}
  }

  String _homeForRole(String? role) {
    switch ((role ?? '').toLowerCase()) {
      case 'admin':
        return '/admin';
      case 'ta':
        return '/ta-dashboard';
      case 'student':
        return '/dashboard';
      default:
        return '/courses';
    }
  }

  Future<void> _authenticateBiometrics() async {
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Scan your fingerprint or face to sign in securely',
        options: const AuthenticationOptions(stickyAuth: true),
      );
      if (authenticated) {
        final creds = await DioClient.getBiometricCreds();
        if (creds != null && mounted) {
          setState(() {
            _loading = true;
            _error = null;
          });
          final newAccess =
              await DioClient.refreshWithToken(creds['refresh_token']!);
          if (newAccess != null) {
            await ref.read(authProvider.notifier).refreshUser();
            final authState = ref.read(authProvider);
            if (mounted && authState.valueOrNull != null) {
              final role = authState.valueOrNull?['role'] as String?;
              context.go(_homeForRole(role));
              return;
            }
          }
          if (mounted) {
            setState(() => _loading = false);
            _emailCtrl.text = creds['email'] ?? '';
            _showSnack(
                'Biometric session expired. Please enter your password to sign in.');
          }
        }
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Biometric authentication failed or canceled.');
      }
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
      _isUnverified = false;
    });

    await ref
        .read(authProvider.notifier)
        .login(_emailCtrl.text.trim(), _passCtrl.text);
    if (!mounted) return;

    final authState = ref.read(authProvider);
    if (authState.hasError) {
      final cause = authState.error!;
      final loginEndpointMissing = cause is DioException &&
          cause.requestOptions.path.endsWith(ApiConstants.login) &&
          cause.response?.statusCode == 404;
      final msg = loginEndpointMissing
          ? 'The login endpoint was not found. Check that the backend is running and API_BASE_URL points to it.'
          : ErrorParser.parse(cause);
      setState(() {
        _error = msg;
        _isUnverified = msg.toLowerCase().contains('verify');
        _loading = false;
      });
    } else {
      setState(() => _loading = false);
      final refresh = await DioClient.getRefreshToken();
      TextInput.finishAutofillContext();
      // Only keep a sign-in token after logout where a fingerprint guards it;
      // on web or shared devices logout must revoke it instead.
      if (refresh != null && await _deviceSupportsBiometrics()) {
        await DioClient.saveBiometricRefreshToken(
            _emailCtrl.text.trim(), refresh);
      } else {
        await DioClient.clearBiometricCreds();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Signed in successfully!'),
            backgroundColor: AppColors.verified,
            duration: Duration(seconds: 2),
          ),
        );
        final role = authState.valueOrNull?['role'] as String?;
        context.go(_homeForRole(role));
      }
    }
  }

  Future<void> _resendVerification() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      _showSnack('Please enter your email address first.');
      return;
    }
    try {
      await AuthRepository().resendVerification(email);
      if (mounted) _showSnack('Verification email sent!', success: true);
    } catch (e) {
      if (mounted) _showSnack(ErrorParser.parse(e));
    }
  }

  void _showSnack(String msg, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: success ? AppColors.verified : AppColors.feedbackRed,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.t;
    final isDark = tokens.isDark;
    final bgPage = tokens.canvas;
    final surfaceColor = tokens.surface;
    final ruleColor = tokens.border;
    final inkPrimary = tokens.ink;
    final inkSecondary = tokens.ink2;

    return Scaffold(
      backgroundColor: bgPage,
      body: ScrollConfiguration(
        // Flutter's desktop scrollbar was being painted independently for
        // the hero and form scrollers. Keep wheel/trackpad/touch scrolling,
        // but let the login composition stay visually quiet.
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 920;
            final compactHeight = constraints.maxHeight < 700;

            if (isWide) {
              return Row(
                children: [
                  // Left Showcase Panel (Hero & Institutional Identity)
                  Expanded(
                    flex: 5,
                    child: _buildShowcasePanel(isDark),
                  ),
                  // Right Authentication Form
                  Expanded(
                    flex: 6,
                    child: Container(
                      color: surfaceColor,
                      height: double.infinity,
                      child: Stack(
                        children: [
                          // Scrollable form container
                          Center(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.symmetric(
                                  horizontal: compactHeight ? 28 : 48,
                                  vertical: compactHeight ? 6 : 32),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 440),
                                child: _buildForm(isDark, inkPrimary,
                                    inkSecondary, ruleColor),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            // Mobile / Narrow layout
            return Stack(
              children: [
                Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                        horizontal: 20, vertical: compactHeight ? 10 : 36),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Container(
                        decoration: BoxDecoration(
                          color: surfaceColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: ruleColor),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  Colors.black.withOpacity(isDark ? 0.3 : 0.05),
                              blurRadius: 20,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 28, vertical: 32),
                        child: _buildForm(
                            isDark, inkPrimary, inkSecondary, ruleColor),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildShowcasePanel(bool isDark) {
    Widget step(String index, String title, String detail, bool isLast) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 36,
              child: Column(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      border: Border.all(color: AppColors.ruleStrong),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      index,
                      style: GoogleFonts.ibmPlexMono(
                        fontSize: 11,
                        color: AppColors.inkAccent,
                      ),
                    ),
                  ),
                  if (!isLast)
                    Container(
                        width: 1, height: 28, color: AppColors.ruleStrong),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      detail,
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      color: AppColors.canvas,
      child: Stack(
        children: [
          Positioned(
            top: 28,
            left: 32,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.cta,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.school_rounded,
                      size: 19, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Text(
                  'ProfessorOS',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                  ),
                ),
              ],
            ),
          ),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(44, 88, 44, 36),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WORKFLOW PREVIEW',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'The record\nis the product.',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 42,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.5,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'See what is due, what the system has received, and what still needs a decision.',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 15,
                        height: 1.55,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 34),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 22, 18, 2),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        border: Border.all(color: AppColors.rule),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          step(
                              '01',
                              'Due date',
                              'People with course access see the same deadline and timezone.',
                              false),
                          step(
                              '02',
                              'Submission',
                              'A receipt appears after the system confirms the work was saved.',
                              false),
                          step(
                              '03',
                              'Review',
                              'Feedback becomes visible when the grader publishes it.',
                              true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Status comes from the course workflow, not a demo counter.',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 12,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(
    bool isDark,
    Color inkPrimary,
    Color inkSecondary,
    Color ruleColor,
  ) {
    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Text(
              'Sign In',
              style: GoogleFonts.ibmPlexSans(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: inkPrimary,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Know what’s due. Know what’s submitted. Know what needs your decision.',
              style: GoogleFonts.ibmPlexSans(
                fontSize: 13.5,
                color: inkSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),

            // Error banner
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.feedbackRed.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.feedbackRed.withOpacity(0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 16,
                          color: AppColors.feedbackRed,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.feedbackRed,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_isUnverified) ...[
                      const SizedBox(height: 8),
                      GestureDetector(
                        onTap: _resendVerification,
                        child: Text(
                          'Resend verification email →',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 12.5,
                            color: AppColors.cta,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],

            // Email Field
            Text(
              'Email Address',
              style: GoogleFonts.ibmPlexSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _emailCtrl,
              validator: Validators.email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [
                AutofillHints.email,
                AutofillHints.username
              ],
              style: GoogleFonts.ibmPlexSans(fontSize: 14, color: inkPrimary),
              decoration: InputDecoration(
                hintText: 'name@university.edu.pk',
                hintStyle: GoogleFonts.ibmPlexSans(
                    fontSize: 13, color: inkSecondary.withOpacity(0.5)),
                prefixIcon: Icon(Icons.alternate_email_rounded,
                    size: 18, color: inkSecondary),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF0B0E14) : const Color(0xFFF7F8FB),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: ruleColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide:
                      const BorderSide(color: Color(0xFF2648C8), width: 1.5),
                ),
                errorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.feedbackRed),
                ),
                focusedErrorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(
                      color: AppColors.feedbackRed, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Password Field
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Password',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: inkPrimary,
                  ),
                ),
                GestureDetector(
                  onTap: () => context.go('/auth/forgot-password'),
                  child: Text(
                    'Forgot password?',
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.cta,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _passCtrl,
              validator: Validators.password,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) {
                if (!_loading) _submit();
              },
              style: GoogleFonts.ibmPlexSans(fontSize: 14, color: inkPrimary),
              decoration: InputDecoration(
                hintText: '••••••••',
                hintStyle: GoogleFonts.ibmPlexSans(
                    fontSize: 13, color: inkSecondary.withOpacity(0.5)),
                prefixIcon: Icon(Icons.lock_outline_rounded,
                    size: 18, color: inkSecondary),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                    color: inkSecondary,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF0B0E14) : const Color(0xFFF7F8FB),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: ruleColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide:
                      const BorderSide(color: Color(0xFF2648C8), width: 1.5),
                ),
                errorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: AppColors.feedbackRed),
                ),
                focusedErrorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(
                      color: AppColors.feedbackRed, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Keep this route compatible with both MaterialApp tests and the
            // shadcn Material bridge used by the production router.
            SizedBox(
              height: 48,
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _loading ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.cta,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.cta.withValues(alpha: 0.55),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Sign In',
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_forward_rounded, size: 16),
                        ],
                      ),
              ),
            ),

            if (_canUseBiometrics) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loading ? null : _authenticateBiometrics,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  side: BorderSide(color: ruleColor),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.fingerprint_rounded, size: 20),
                label: Text(
                  'Sign in with Biometrics',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: inkPrimary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 28),

            // Sign up link
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    "Don't have an account? ",
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 13.5,
                      color: inkSecondary,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => context.go('/auth/register'),
                    child: Text(
                      'Register',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.cta,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
