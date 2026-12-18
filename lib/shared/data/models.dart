import 'package:pocketbase/pocketbase.dart';

/// Typed views of the PocketBase collections the client reads. Each
/// `fromRecord` is the only place that reads its collection's raw fields.

/// `usuario`.
class User {
  const User({
    required this.id,
    required this.username,
    required this.firstName,
    required this.middleName,
    required this.firstSurname,
    required this.secondSurname,
    required this.document,
    required this.roleId,
  });

  factory User.fromRecord(RecordModel r) => User(
    id: r.id,
    username: r.getStringValue('nombre_usuario'),
    firstName: r.getStringValue('primer_nombre'),
    middleName: r.getStringValue('segundo_nombre'),
    firstSurname: r.getStringValue('primer_apellido'),
    secondSurname: r.getStringValue('segundo_apellido'),
    document: r.getStringValue('carnet_identidad'),
    roleId: r.getStringValue('rol'),
  );

  final String id, username, firstName, middleName, firstSurname;
  final String secondSurname, document, roleId;

  /// Names first, as the person reads it (the directory sorts by surnames).
  String get displayName => [
    firstName,
    middleName,
    firstSurname,
    secondSurname,
  ].where((s) => s.isNotEmpty).join(' ');

  /// Value of an editable account field, keyed by its server field name (the
  /// key used by account forms, drafts and update bodies).
  String accountValue(String field) => switch (field) {
    'primer_nombre' => firstName,
    'segundo_nombre' => middleName,
    'primer_apellido' => firstSurname,
    'segundo_apellido' => secondSurname,
    'carnet_identidad' => document,
    'nombre_usuario' => username,
    _ => throw ArgumentError.value(field, 'field', 'Not an account field'),
  };
}

/// `rol`.
class Role {
  const Role({
    required this.id,
    required this.name,
    this.permissionIds = const {},
  });

  /// Placeholder for an account without a principal role.
  static const none = Role(id: '', name: '');

  factory Role.fromRecord(RecordModel r) => Role(
    id: r.id,
    name: r.getStringValue('nombre_rol'),
    permissionIds: Set.unmodifiable(r.getListValue<String>('permisos')),
  );

  final String id, name;
  final Set<String> permissionIds;
}

/// `permiso`.
class Permission {
  const Permission({required this.id, required this.name, required this.code});

  factory Permission.fromRecord(RecordModel r) => Permission(
    id: r.id,
    name: r.getStringValue('nombre_permiso'),
    code: r.getStringValue('codigo_permiso'),
  );

  final String id, name, code;
}

/// `proyecto`.
class Project {
  const Project({
    required this.id,
    required this.name,
    this.color = '',
    this.printers = 0,
    this.laptops = 0,
  });

  factory Project.fromRecord(RecordModel r) => Project(
    id: r.id,
    name: r.getStringValue('nombre_proyecto'),
    color: r.getStringValue('color_pagina_preguntas'),
    printers: r.getIntValue('cantidad_impresora'),
    laptops: r.getIntValue('cantidad_laptops'),
  );

  final String id, name, color;
  final int printers, laptops;
}

/// `proyecto_usuario`: a user's membership in one project.
class Membership {
  const Membership({
    required this.id,
    required this.userId,
    required this.projectId,
    required this.roleId,
    this.grants = const {},
    this.denials = const {},
    this.available,
  });

  factory Membership.fromRecord(RecordModel r) {
    final available = r.data['disponible'];
    return Membership(
      id: r.id,
      userId: r.getStringValue('usuario'),
      projectId: r.getStringValue('proyecto'),
      roleId: r.getStringValue('rol'),
      grants: Set.unmodifiable(r.getListValue<String>('permisos_adicionales')),
      denials: Set.unmodifiable(r.getListValue<String>('permisos_revocados')),
      // Only a received bool defines the state; the SDK getter would coerce
      // a missing value to false, and the client never writes inferred states.
      available: available is bool ? available : null,
    );
  }

  final String id, userId, projectId;

  /// Project role override; empty inherits the user's principal role.
  final String roleId;
  final Set<String> grants, denials;

  /// `disponible`; null when the server did not send a bool.
  final bool? available;
}
