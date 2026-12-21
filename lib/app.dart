import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:toastification/toastification.dart';

import 'core/admission_policy.dart';
import 'core/app.dart';
import 'core/app_platform.dart';
import 'core/app_providers.dart';
import 'core/notices.dart';
import 'core/theme/app_theme.dart';
import 'features/access/presentation/access_page.dart';
import 'features/access/application/navigation_catalog.dart';
import 'features/admin/presentation/admin_page.dart';
import 'features/auth/data/auth_service.dart';
import 'features/auth/presentation/login_page.dart';

Widget buildAdminPage({
  required SessionKey session,
  required VoidCallback onLogout,
  required List<NavigationRoute> operationRoutes,
  required Set<String> adminPermissions,
  required String activePermission,
  required ValueChanged<NavigationRoute> onNavigate,
  required Future<void> Function(String username) rememberUsername,
}) => AdminPage(
  session: session,
  onLogout: onLogout,
  operationRoutes: operationRoutes,
  adminPermissions: adminPermissions,
  activePermission: activePermission,
  onNavigate: onNavigate,
  rememberUsername: rememberUsername,
);

Future<void> runControlApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load();
  final baseUrl = dotenv.env['API_BASE_URL'];
  if (baseUrl == null || baseUrl.isEmpty) {
    throw StateError('API_BASE_URL is required');
  }
  runApp(
    ControlApp(
      service: AuthService(PocketBase(baseUrl)),
      platform: detectAppPlatform(),
      adminPageBuilder: buildAdminPage,
    ),
  );
}

class ControlApp extends StatelessWidget {
  const ControlApp({
    super.key,
    required this.service,
    required this.platform,
    required this.adminPageBuilder,
  });

  final AuthService service;
  final AppPlatform platform;
  final AdminPageBuilder adminPageBuilder;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(service),
      platformProvider.overrideWithValue(platform),
    ],
    child: AppPlatformScope(
      platform: platform,
      child: ToastificationWrapper(
        child: MaterialApp(
          theme: appTheme,
          home: LoginPage(adminPageBuilder: adminPageBuilder),
          builder: (context, child) {
            final content = NoticeHost(child: child!);
            if (!AdmissionPolicy.forApi(service.client.baseURL).testing) {
              return content;
            }
            return Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: ColoredBox(
                    color: FeedbackColors.uncertainContainer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'PRUEBAS',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: FeedbackColors.onContainer,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(child: content),
              ],
            );
          },
        ),
      ),
    ),
  );
}
