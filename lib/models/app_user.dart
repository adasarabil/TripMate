import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

@immutable
class AppUser {
  const AppUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.email,
    this.defaultCurrencyCode = 'EUR',
    this.createdAt,
    this._usernameLower,
  });

  final String id;
  final String username;
  final String displayName;
  final String email;
  final String defaultCurrencyCode;
  final DateTime? createdAt;
  final String? _usernameLower;

  String get usernameLower => _usernameLower ?? username.toLowerCase();

  String get firstName {
    final trimmedName = displayName.trim();
    if (trimmedName.isNotEmpty) {
      return trimmedName.split(RegExp(r'\s+')).first;
    }
    final trimmedUsername = username.trim();
    if (trimmedUsername.isNotEmpty) {
      return trimmedUsername;
    }
    return 'TripMate';
  }

  String get initial {
    final name = firstName;
    if (name.isEmpty) return '?';
    return String.fromCharCode(name.runes.first).toUpperCase();
  }

  factory AppUser.fromMap(Map<String, dynamic> map, {String? id}) {
    final resolvedId = parseOptionalString(id) ?? parseString(map['id']);
    final username = parseString(map['username']);
    final usernameLower = parseOptionalString(map['usernameLower'])
        ?.toLowerCase();
    final displayName = parseString(
      map['displayName'],
      fallback: username.isNotEmpty ? username : 'TripMate User',
    );
    final email = parseString(map['email']);
    final defaultCurrencyCode = parseString(
      map['defaultCurrencyCode'],
      fallback: 'EUR',
    ).toUpperCase();
    final createdAt = parseOptionalDateTime(map['createdAt']);

    return AppUser(
      id: resolvedId,
      username: username,
      displayName: displayName,
      email: email,
      defaultCurrencyCode: defaultCurrencyCode,
      createdAt: createdAt,
      usernameLower: usernameLower,
    );
  }

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser.fromMap(json);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'username': username,
      'usernameLower': usernameLower,
      'displayName': displayName,
      'email': email,
      'defaultCurrencyCode': defaultCurrencyCode,
      'createdAt': createdAt != null ? formatDateTimeUtc(createdAt!) : null,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  AppUser copyWith({
    String? id,
    String? username,
    String? displayName,
    String? email,
    String? defaultCurrencyCode,
    DateTime? createdAt,
    bool clearCreatedAt = false,
    String? usernameLower,
  }) {
    final nextUsername = username ?? this.username;
    final nextUsernameLower =
        usernameLower ??
        (username != null ? username.toLowerCase() : _usernameLower);
    return AppUser(
      id: id ?? this.id,
      username: nextUsername,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      defaultCurrencyCode: defaultCurrencyCode ?? this.defaultCurrencyCode,
      createdAt: clearCreatedAt ? null : (createdAt ?? this.createdAt),
      usernameLower: nextUsernameLower,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AppUser &&
            id == other.id &&
            username == other.username &&
            usernameLower == other.usernameLower &&
            displayName == other.displayName &&
            email == other.email &&
            defaultCurrencyCode == other.defaultCurrencyCode &&
            createdAt == other.createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    username,
    usernameLower,
    displayName,
    email,
    defaultCurrencyCode,
    createdAt,
  );
}
