import 'package:flutter/material.dart';

import '../../../core/app.dart';
import '../../../core/app_platform.dart';
import '../application/login_controller.dart';
import '../data/auth_service.dart';
import 'session_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.service});

  final AuthService service;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _identity = TextEditingController();
  final _password = TextEditingController();
  late LoginController _controller;
  bool _usernameEdited = false;
  bool? _isAndroid;

  @override
  void initState() {
    super.initState();
    _controller = LoginController(widget.service, AppPlatform.unsupported);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final platform = AppPlatformScope.of(context);
    final isAndroid = platform == AppPlatform.androidMobile;
    if (_isAndroid != isAndroid) {
      _isAndroid = isAndroid;
      _controller.removeListener(_refresh);
      _controller.dispose();
      _controller = LoginController(widget.service, platform);
      _controller.addListener(_refresh);
      if (isAndroid) {
        _controller.restoreUsername(
          (value) => _identity.text = value,
          () => _usernameEdited,
        );
      }
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _identity.dispose();
    _password.dispose();
    _controller.removeListener(_refresh);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_controller.loading ||
        AppPlatformScope.of(context) == AppPlatform.unsupported) {
      return;
    }
    if (!_form.currentState!.validate()) return;
    await _controller.login(_identity.text, _password.text);
    if (mounted && _controller.signedIn) _password.clear();
    if (!mounted && _controller.signedIn) _controller.abandonLogin();
  }

  @override
  Widget build(BuildContext context) {
    final unsupported = AppPlatformScope.of(context) == AppPlatform.unsupported;
    if (_controller.signedIn) {
      return SessionPage(
        onLogout: _controller.logout,
        projectName: _controller.activeProjectName,
        role: _controller.activeRole,
      );
    }
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 700;
          final identity = _IdentityPanel();
          final form = Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 40,
                              height: 4,
                              color: Theme.of(context).colorScheme.secondary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Iniciar sesión',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 24),
                          if (unsupported) ...[
                            const Text(
                              'Inicio de sesión no disponible en esta plataforma.',
                              key: Key('unsupported-platform-message'),
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextFormField(
                            controller: _identity,
                            onChanged: (_) => _usernameEdited = true,
                            enabled: !_controller.loading && !unsupported,
                            autofillHints: const [AutofillHints.username],
                            decoration: const InputDecoration(
                              labelText: 'Usuario',
                            ),
                            validator: (value) =>
                                value == null || value.trim().isEmpty
                                ? 'Introduce tu usuario.'
                                : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _password,
                            enabled: !_controller.loading && !unsupported,
                            obscureText: true,
                            autofillHints: const [AutofillHints.password],
                            decoration: const InputDecoration(
                              labelText: 'Contraseña',
                            ),
                            validator: (value) => value == null || value.isEmpty
                                ? 'Introduce tu contraseña.'
                                : null,
                            onFieldSubmitted: (_) => _login(),
                          ),
                          if (_controller.error != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              _controller.error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                              semanticsLabel: _controller.error,
                            ),
                          ],
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: _controller.loading || unsupported
                                ? null
                                : _login,
                            child: Text(
                              _controller.loading
                                  ? 'Iniciando sesión…'
                                  : 'Entrar',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: wide
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: identity),
                          Expanded(child: form),
                        ],
                      ),
                    )
                  : Column(children: [identity, form]),
            ),
          );
        },
      ),
    );
  }
}

class _IdentityPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: colors.primary,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Control',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Cada detalle en su lugar. Accede para continuar.',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 24),
              ExcludeSemantics(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(
                    18,
                    (index) => Container(
                      width: 20,
                      height: 16,
                      decoration: BoxDecoration(
                        color: index == 4 || index == 13
                            ? colors.secondary
                            : Colors.white,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
