import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app.dart';
import '../../../core/app_platform.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../access/presentation/access_page.dart';
import '../application/login_controller.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, required this.adminPageBuilder});
  final AdminPageBuilder adminPageBuilder;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _identity = TextEditingController();
  final _password = TextEditingController();
  LoginController get _controller => ref.read(loginProvider.notifier);
  bool _usernameEdited = false;
  bool? _isAndroid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final platform = AppPlatformScope.of(context);
    final isAndroid = platform == AppPlatform.androidMobile;
    if (_isAndroid != isAndroid) {
      _isAndroid = isAndroid;
      if (isAndroid) {
        _controller.restoreUsername(
          (value) => _identity.text = value,
          () => _usernameEdited,
        );
      }
    }
  }

  @override
  void dispose() {
    _identity.dispose();
    _password.dispose();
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
  }

  @override
  Widget build(BuildContext context) {
    final login = ref.watch(loginProvider);
    final unsupported = AppPlatformScope.of(context) == AppPlatform.unsupported;
    if (_controller.signedIn) {
      return Stack(
        children: [
          AbsorbPointer(
            absorbing: login.loggingOut,
            child: AccessPage(
              key: ValueKey(login.session),
              session: login.session!,
              onLogout: _controller.logout,
              adminPageBuilder: widget.adminPageBuilder,
              rememberUsername: LoginController.rememberUsername,
            ),
          ),
          if (login.loggingOut)
            Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(
                  child: Semantics(
                    liveRegion: true,
                    label: 'Cerrando sesión',
                    child: MosaicLoader(),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 700;
          final margin = math.min(24.0, constraints.maxWidth / 16);
          final width = math.min(1080.0, constraints.maxWidth - 2 * margin);
          final panelWidth = wide ? width / 2 : width;
          final contentWidth = math.max(0.0, panelWidth - 64);
          final mosaicColumns = ((contentWidth + 8) / 44).floor().clamp(1, 10);
          final identity = _IdentityPanel(mosaicColumns: mosaicColumns);
          final form = Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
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
                          enabled:
                              !_controller.loading &&
                              !login.loggingOut &&
                              !unsupported,
                          autofillHints: const [AutofillHints.username],
                          decoration: const InputDecoration(
                            labelText: 'Usuario',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Introduce tu usuario.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          enabled:
                              !_controller.loading &&
                              !login.loggingOut &&
                              !unsupported,
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          decoration: const InputDecoration(
                            labelText: 'Contraseña',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Introduce tu contraseña.'
                              : null,
                          onFieldSubmitted: (_) => _login(),
                        ),
                        FeedbackBand(
                          login.error == null
                              ? null
                              : AppFeedback.error(login.error!),
                          padding: 8,
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed:
                              _controller.loading ||
                                  login.loggingOut ||
                                  unsupported
                              ? null
                              : _login,
                          style: login.loading
                              ? FilledButton.styleFrom(
                                  disabledForegroundColor: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                )
                              : null,
                          child: login.loading
                              ? const Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  children: [
                                    MosaicLoader(),
                                    Text(
                                      'Iniciando sesión…',
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                )
                              : Text(
                                  login.loggingOut
                                      ? 'Cerrando sesión…'
                                      : 'Entrar',
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(margin),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      // Measure the wrapped error before stretching the identity panel.
                      child: wide
                          ? Table(
                              defaultVerticalAlignment:
                                  TableCellVerticalAlignment.middle,
                              children: [
                                TableRow(
                                  children: [
                                    TableCell(
                                      verticalAlignment:
                                          TableCellVerticalAlignment
                                              .intrinsicHeight,
                                      child: identity,
                                    ),
                                    form,
                                  ],
                                ),
                              ],
                            )
                          : Column(children: [identity, form]),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _IdentityPanel extends StatelessWidget {
  const _IdentityPanel({required this.mosaicColumns});

  final int mosaicColumns;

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
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Control',
                style: Theme.of(context).textTheme.headlineLarge
                    ?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 12),
              Text(
                'Cada detalle en su lugar. Accede para continuar.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 24),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: _BlockMosaic(columns: mosaicColumns),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockMosaic extends StatefulWidget {
  const _BlockMosaic({required this.columns});

  final int columns;

  @override
  State<_BlockMosaic> createState() => _BlockMosaicState();
}

class _BlockMosaicState extends State<_BlockMosaic> {
  static const _colors = mosaicColors;
  final _random = math.Random();
  late List<Color> _blockColors = _newColors(widget.columns * 3);
  Timer? _timer;
  bool? _reduceMotion;

  List<Color> _newColors(int count) {
    final whiteCount = (count * 3 / 5).round();
    return [
      ...List.filled(whiteCount, _colors[0]),
      ...List.generate(
        count - whiteCount,
        (_) => _colors[1 + _random.nextInt(_colors.length - 1)],
      ),
    ]..shuffle(_random);
  }

  @override
  void didUpdateWidget(covariant _BlockMosaic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.columns != widget.columns) {
      _blockColors = _newColors(widget.columns * 3);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (_reduceMotion != reduceMotion) {
      _reduceMotion = reduceMotion;
      if (reduceMotion) {
        _timer?.cancel();
      } else {
        _scheduleColorChange();
      }
    }
  }

  void _scheduleColorChange() {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: 2000 + _random.nextInt(1001)), () {
      if (!mounted || _reduceMotion == true) return;
      setState(() {
        final indices = List.generate(_blockColors.length, (index) => index)
          ..shuffle(_random);
        final count = 2 + _random.nextInt(3);
        for (final index in indices.take(count)) {
          _blockColors[index] = _colors[_random.nextInt(_colors.length)];
        }
      });
      _scheduleColorChange();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.columns * 36.0 + (widget.columns - 1) * 8,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (row) {
            return Padding(
              padding: EdgeInsets.only(bottom: row == 2 ? 0 : 8),
              child: Row(
                children: List.generate(widget.columns, (column) {
                  final index = row * widget.columns + column;
                  return Padding(
                    padding: EdgeInsets.only(
                      right: column == widget.columns - 1 ? 0 : 8,
                    ),
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 600),
                        decoration: BoxDecoration(
                          color: _blockColors[index],
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            );
          }),
        ),
      ),
    );
  }
}
