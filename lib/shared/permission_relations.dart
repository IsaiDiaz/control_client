import 'package:pocketbase/pocketbase.dart';

Set<String> relationIds(RecordModel? record, String field) =>
    record == null ? {} : record.getListValue<String>(field).toSet();

Set<String> effectivePermissions(
  Set<String> inherited,
  Set<String> grants,
  Set<String> denials,
) => {...inherited, ...grants}.difference(denials);
