import 'package:flutter/foundation.dart';

/// The signed-in user (API `UserResponse`).
@immutable
class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.createdAt,
  });

  final int id;
  final String email;
  final String displayName;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.id == id &&
      other.email == email &&
      other.displayName == displayName &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, email, displayName, createdAt);

  @override
  String toString() => 'AppUser($id)';
}
