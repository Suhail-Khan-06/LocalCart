import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/states.dart';
import '../data/auth_repository.dart';
import 'auth_widgets.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _googleBusy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {bool google = false}) async {
    setState(() {
      _error = null;
      google ? _googleBusy = true : _busy = true;
    });
    try {
      await action();
      // Navigation happens automatically: the router reacts to the new session.
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => google ? _googleBusy = false : _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await _run(() => ref.read(authRepositoryProvider).signInWithEmail(_email.text, _password.text));
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    if (validateEmail(email) != null) {
      setState(() => _error = 'Enter your email above, then tap "Forgot password?"');
      return;
    }
    try {
      await ref.read(authRepositoryProvider).sendPasswordReset(email);
      if (mounted) showAppSnack(context, 'Password reset email sent to $email');
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _fillDemo(String email) {
    _email.text = email;
    _password.text = 'Demo@1234';
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(alignment: Alignment.centerLeft, child: BrandMark()),
                      const SizedBox(height: Space.xxl),
                      const Text('Welcome back', style: AppText.display),
                      const SizedBox(height: Space.xxs),
                      const Text('Groceries and essentials from stores in your neighbourhood.', style: AppText.small),
                      const SizedBox(height: Space.xl),
                      TextFormField(
                        key: const Key('email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline_rounded)),
                        validator: validateEmail,
                      ),
                      const SizedBox(height: Space.sm),
                      TextFormField(
                        key: const Key('password'),
                        controller: _password,
                        obscureText: _obscure,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Show password' : 'Hide password',
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                        validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(onPressed: _forgotPassword, child: const Text('Forgot password?')),
                      ),
                      if (_error != null) ...[
                        _ErrorBanner(message: _error!),
                        const SizedBox(height: Space.sm),
                      ],
                      PrimaryButton(key: const Key('sign-in'), label: 'Sign in', loading: _busy, onPressed: _submit),
                      const SizedBox(height: Space.md),
                      const OrDivider(),
                      const SizedBox(height: Space.md),
                      SizedBox(
                        height: 50,
                        child: OutlinedButton(
                          onPressed: _googleBusy ? null : () => _run(ref.read(authRepositoryProvider).signInWithGoogle, google: true),
                          child: _googleBusy
                              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                              : const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [GoogleGlyph(), SizedBox(width: Space.sm), Text('Continue with Google')],
                                ),
                        ),
                      ),
                      const SizedBox(height: Space.lg),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('New to LocalCart?', style: AppText.small),
                          TextButton(onPressed: () => context.go('/register'), child: const Text('Create account')),
                        ],
                      ),
                      if (AppConfig.useAuthEmulator) _DemoAccounts(onPick: _fillDemo),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.sm),
      decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
          const SizedBox(width: Space.xs),
          Expanded(child: Text(message, style: AppText.small.copyWith(color: AppColors.danger))),
        ],
      ),
    );
  }
}

/// Shown only in local (emulator) builds so reviewers can try both roles quickly.
class _DemoAccounts extends StatelessWidget {
  const _DemoAccounts({required this.onPick});
  final void Function(String email) onPick;

  @override
  Widget build(BuildContext context) {
    const accounts = [
      ('Customer · Priya', 'priya@localcart.dev', Icons.person_outline_rounded),
      ('Customer · Arjun', 'arjun@localcart.dev', Icons.person_outline_rounded),
      ('Merchant · FreshMart', 'freshmart@localcart.dev', Icons.storefront_outlined),
      ('Merchant · Daily Bake', 'dailybake@localcart.dev', Icons.storefront_outlined),
    ];
    return Container(
      margin: const EdgeInsets.only(top: Space.md),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: Radii.card, border: Border.all(color: AppColors.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('DEMO ACCOUNTS · LOCAL EMULATOR', style: AppText.overline),
          const SizedBox(height: Space.xs),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              for (final (label, email, icon) in accounts)
                ActionChip(avatar: Icon(icon, size: 16), label: Text(label), onPressed: () => onPick(email)),
            ],
          ),
          const SizedBox(height: Space.xs),
          const Text('Password for all: Demo@1234', style: AppText.caption),
        ],
      ),
    );
  }
}
