import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_error.dart';
import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/account_fields.dart';
import '../../../shared/widgets/account_field_grid.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../access/application/access_controller.dart';
import '../../access/application/active_project.dart';
import '../../access/data/access_service.dart';
import '../application/account_controller.dart';
import 'own_password_dialog.dart';
import 'username_change_dialog.dart';

/// Cuenta propia: de solo lectura hasta "Editar datos". Edita solo el registro
/// autenticado; la regla de actualización del servidor es la que manda.
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({
    super.key,
    required this.session,
    required this.onLogout,
    required this.rememberUsername,
  });
  final SessionKey session;
  final VoidCallback onLogout;
  final Future<void> Function(String username) rememberUsername;

  static Future<void> open(
    BuildContext context, {
    required SessionKey session,
    required VoidCallback onLogout,
    required Future<void> Function(String username) rememberUsername,
  }) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => UncontrolledProviderScope(
        container: ProviderScope.containerOf(context),
        child: ProfilePage(
          session: session,
          onLogout: onLogout,
          rememberUsername: rememberUsername,
        ),
      ),
    ),
  );

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  final draft = <String, String>{};
  bool editing = false, saving = false;
  AppFeedback? feedback;

  String _roleLabel(AccessSnapshot snapshot) =>
      switch (snapshot.membership?.roleId) {
        null => '${snapshot.principalRole.name} (principal)',
        '' => '${snapshot.principalRole.name} (heredado)',
        _ => '${snapshot.role.name} (del proyecto)',
      };

  /// False mientras se cierra: un pop quitaría entonces la página de abajo.
  bool get _isCurrent =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  bool _edited(User? user) =>
      user != null &&
      draft.entries.any((e) {
        final saved = user.accountValue(e.key);
        // Los espacios alrededor de un valor nunca se guardan.
        return e.value != saved && e.value.trim() != saved;
      });

  Future<bool> _confirmDiscard() async =>
      await showConfirmationDialog(
            context: context,
            title: 'Salir sin guardar',
            content: 'Hay cambios sin guardar. Si sales, se perderán.',
            cancelLabel: 'Seguir editando',
            confirmLabel: 'Salir sin guardar',
            destructive: true,
          ) ==
          true &&
      _isCurrent;

  Future<void> _confirmLeave() async {
    if (await _confirmDiscard()) _close();
  }

  Future<void> _cancel(User user) async {
    if (_edited(user) && !await _confirmDiscard()) return;
    setState(() {
      draft.clear();
      feedback = null;
      editing = false;
    });
  }

  void _close() => Navigator.pop(context);

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(
      accessProvider(widget.session).select((state) => state.snapshot),
    );
    return PopScope(
      canPop: !_edited(snapshot?.user),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: const Text('Mi perfil'),
        ),
        // Sin una cuenta verificada, AccessPage ya está cerrando esta página.
        body: snapshot == null
            ? const SizedBox.shrink()
            : SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: AccountFieldGrid.dialogConstraints(context),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 16,
                            children: [
                              if (!editing) ...[
                                _value('Nombre', snapshot.user.displayName),
                                _value('CI', snapshot.user.document),
                                _value(
                                  'Nombre de usuario',
                                  snapshot.user.username,
                                ),
                              ],
                              _value('Rol', _roleLabel(snapshot)),
                              _value(
                                'Proyecto actual',
                                ref
                                        .watch(
                                          activeProjectProvider(widget.session),
                                        )
                                        ?.name ??
                                    'Sin proyecto seleccionado',
                              ),
                              if (editing)
                                ..._form(snapshot.user)
                              else
                                _actions(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _value(String label, String value) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value.isEmpty ? 'No disponible' : value),
  );

  Widget _actions() => Wrap(
    spacing: 16,
    runSpacing: 16,
    children: [
      FilledButton.icon(
        onPressed: () => OwnPasswordDialog.open(
          context,
          session: widget.session,
          onLogout: widget.onLogout,
        ),
        icon: const Icon(Icons.key_outlined),
        label: const Text('Cambiar mi contraseña'),
      ),
      OutlinedButton.icon(
        onPressed: () => setState(() => editing = true),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Editar datos'),
      ),
    ],
  );

  List<Widget> _form(User user) => [
    AccountFieldGrid(
      children: [
        for (final (field, label) in [
          ('primer_nombre', 'Primer nombre'),
          ('segundo_nombre', 'Segundo nombre'),
          ('primer_apellido', 'Primer apellido'),
          ('segundo_apellido', 'Segundo apellido'),
          ('carnet_identidad', 'CI'),
          ('nombre_usuario', 'Nombre de usuario'),
        ])
          TextFormField(
            initialValue: user.accountValue(field),
            enabled: !saving,
            maxLength: 100,
            decoration: InputDecoration(labelText: label),
            onChanged: (value) => setState(() => draft[field] = value),
          ),
      ],
    ),
    const Text('Cambiar el CI no cambia la contraseña.'),
    FeedbackBand(
      feedback,
      onDismiss: () => setState(() => feedback = null),
      padding: 8,
    ),
    Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: [
        TextButton(
          style: ActionStyles.cancel,
          onPressed: saving
              ? null
              : () => _cancel(user),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: saving ? null : () => _save(user),
          child: const Text('Guardar'),
        ),
      ],
    ),
  ];

  Future<void> _save(User user) async {
    final username = draft['nombre_usuario']?.trim() ?? user.username;
    if (username.isNotEmpty && username != user.username) {
      final confirmed = await confirmUsernameChange(context, username);
      if (!confirmed || !mounted) return;
    }
    // El propio guardado puede cerrar esta página: AccessPage vuelve a
    // verificar el acceso cuando cambia el registro propio. Nada posterior a la
    // petición puede necesitar la página.
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final account = ref.read(accountProvider(widget.session));
    setState(() {
      saving = true;
      feedback = null;
    });
    try {
      final saved = await account.saveIdentity(user, {
        for (final field in [
          ...identityFields,
          'carnet_identidad',
          'nombre_usuario',
        ])
          field: draft[field] ?? user.accountValue(field),
      });
      if (container.read(currentSessionProvider) != widget.session) return;
      if (saved.username != user.username) {
        await widget.rememberUsername(saved.username);
        // El login es la primera ruta: cualquier página encima lo taparía.
        navigator.popUntil((route) => route.isFirst);
        widget.onLogout();
        return;
      }
      if (_isCurrent) _close();
      container.read(noticeProvider.notifier).success('Cambios guardados.');
      container.read(accessProvider(widget.session).notifier).invalidate();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => feedback =
            e is ValidationError && e.fields.containsKey('nombre_usuario')
            ? const AppFeedback.error(
                'Nombre de usuario rechazado o ya utilizado.',
              )
            : AppFeedback.failure(
                e,
                notApplied: 'No se guardó tu perfil.',
                uncertain: 'No se pudo confirmar el cambio. Comprueba los datos de tu perfil.',
              ),
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
