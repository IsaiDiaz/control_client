import 'package:pocketbase/pocketbase.dart';

enum UsersColumn { name, document, username, role, scope }

typedef UsersOrder = ({UsersColumn column, bool ascending});

// Nivel alfabético español: n < ñ < o, incluso con marcas descompuestas.
String _spanish(String text) => text
    .toLowerCase()
    .replaceAll('n\u0303', 'ñ')
    .replaceAll('ñ', 'n\uffff')
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ü', 'u')
    .replaceAll(RegExp('[\u0301\u0308]'), '');

// Comparar longitud y dígitos sin convertir el CI a un número de precisión limitada.
String _natural(String text) => text.replaceAllMapped(RegExp(r'\d+'), (match) {
  final digits = match[0]!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return '${digits.length.toString().padLeft(10, '0')}$digits';
});

List<RecordModel> orderUsers(
  Iterable<RecordModel> users,
  UsersOrder order,
  String Function(RecordModel) label,
) {
  final keys = <String, String>{};
  final result = users.toList();
  for (final user in result) {
    final text = _spanish(label(user));
    keys[user.id] = order.column == UsersColumn.document
        ? _natural(text)
        : text;
  }
  return result..sort((a, b) {
    final comparison = keys[a.id]!.compareTo(keys[b.id]!);
    if (comparison == 0) return a.id.compareTo(b.id);
    return order.ascending ? comparison : -comparison;
  });
}
