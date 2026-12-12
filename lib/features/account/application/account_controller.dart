import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../core/app_providers.dart';
import '../../access/application/access_controller.dart';
import '../data/account_service.dart';

final accountServiceProvider = Provider.autoDispose.family(
  (ref, SessionKey session) {
    var alive = true;
    ref.onDispose(() => alive = false);
    return AccountService(
      ref.watch(authServiceProvider).client,
      canWrite: () {
        if (!alive || ref.read(currentSessionProvider) != session) {
          return false;
        }
        final access = ref.read(accessProvider(session));
        return access.canNavigate(
          ref.read(platformProvider),
          session.admittedAdmin,
        );
      },
    );
  },
);

final accountProvider = Provider.autoDispose
    .family<AccountController, SessionKey>((ref, session) {
      return AccountController(ref.watch(accountServiceProvider(session)));
    });

class AccountController {
  AccountController(this.service);

  final AccountService service;

  Future<RecordModel> saveIdentity(
    RecordModel original,
    Map<String, String> draft,
  ) => service.saveIdentity(original, draft);

  Future<void> changeOwnPassword({
    required String current,
    required String password,
    required String confirm,
  }) => service.changeOwnPassword(
    current: current,
    password: password,
    confirm: confirm,
  );
}
