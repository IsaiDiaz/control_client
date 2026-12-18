import 'package:control_client/features/account/application/account_controller.dart';
import 'package:control_client/features/account/data/account_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

class _FakeAccountService extends AccountService {
  _FakeAccountService() : super(PocketBase('http://example.test'));

  User? savedUser;
  Map<String, String>? identityDraft;
  String? currentPassword;
  String? newPassword;
  String? confirmation;

  @override
  Future<User> saveIdentity(
    User original,
    Map<String, String> draft,
  ) async {
    identityDraft = Map.of(draft);
    return savedUser = User.fromRecord(RecordModel({'id': original.id, ...draft}));
  }

  @override
  Future<void> changeOwnPassword({
    required String current,
    required String password,
    required String confirm,
  }) async {
    currentPassword = current;
    newPassword = password;
    confirmation = confirm;
  }
}

void main() {
  test('account controller delegates own identity and password operations', () async {
    final service = _FakeAccountService();
    final controller = AccountController(service);
    final original = User.fromRecord(RecordModel({
      'id': 'self',
      'nombre_usuario': 'OLD',
    }));
    final draft = {'nombre_usuario': 'NEW'};

    final saved = await controller.saveIdentity(original, draft);
    await controller.changeOwnPassword(
      current: 'old-secret',
      password: 'new-secret',
      confirm: 'new-secret',
    );

    expect(service.identityDraft, draft);
    expect(saved.id, 'self');
    expect(service.currentPassword, 'old-secret');
    expect(service.newPassword, 'new-secret');
    expect(service.confirmation, 'new-secret');
  });
}
