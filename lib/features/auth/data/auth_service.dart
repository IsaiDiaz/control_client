import 'package:pocketbase/pocketbase.dart';

enum AuthFailure { credentials, network, other }

class AuthService {
  AuthService(this.client);

  final PocketBase client;

  Future<void> login(String identity, String password) async {
    try {
      await client.collection('usuario').authWithPassword(identity, password);
    } on ClientException catch (error) {
      if (error.statusCode == 0) throw AuthFailure.network;
      if (error.statusCode == 400) throw AuthFailure.credentials;
      throw AuthFailure.other;
    }
  }

  void logout() => client.authStore.clear();
}
