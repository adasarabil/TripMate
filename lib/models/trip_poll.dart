import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// A group vote inside a trip, such as "Which hotel in Florence?", stored
/// in `trips/{tripId}/polls/{pollId}`.
///
/// Every member has at most one vote. [votes] maps a member's ID to the
/// index of the option they chose in [options], so a member changes their
/// vote by writing only their own entry.
@immutable
class TripPoll {
  const TripPoll({
    required this.id,
    required this.tripId,
    required this.question,
    required this.options,
    required this.createdBy,
    this.votes = const {},
    this.closed = false,
    this.createdAt,
  });

  /// Fewest and most options a poll can have.
  static const minOptions = 2;
  static const maxOptions = 6;

  final String id;
  final String tripId;
  final String question;
  final List<String> options;

  /// Member ID to the index of the chosen option.
  final Map<String, int> votes;

  /// ID of the member who asked; only they can close or remove the poll.
  final String createdBy;

  /// A closed poll keeps its votes but takes no new ones.
  final bool closed;
  final DateTime? createdAt;

  int get totalVotes => votes.length;

  /// How many members chose the option at [index].
  int votesFor(int index) =>
      votes.values.where((choice) => choice == index).length;

  /// The option index [userId] voted for, or null if they have not voted.
  int? voteOf(String userId) => votes[userId];

  /// Indexes of the options with the most votes. Empty while nobody has
  /// voted; more than one when there is a tie.
  List<int> get leadingOptions {
    if (votes.isEmpty) return const [];
    final counts = [for (var i = 0; i < options.length; i++) votesFor(i)];
    final most = counts.reduce((a, b) => a > b ? a : b);
    return [
      for (var i = 0; i < counts.length; i++)
        if (counts[i] == most) i,
    ];
  }

  /// Builds a poll from a Firestore document or JSON map. Missing or
  /// wrong-typed fields fall back to safe values, and votes for options
  /// that do not exist are dropped.
  factory TripPoll.fromMap(Map<String, dynamic> map, {String? id}) {
    final options = parseStringList(map['options']);
    final votes = <String, int>{
      for (final entry in parseStringIntMap(map['votes']).entries)
        if (entry.value >= 0 && entry.value < options.length)
          entry.key: entry.value,
    };
    return TripPoll(
      id: parseOptionalString(id) ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      question: parseString(map['question']),
      options: options,
      votes: Map.unmodifiable(votes),
      createdBy: parseString(map['createdBy']),
      closed: parseBool(map['closed']),
      createdAt: parseOptionalDateTime(map['createdAt']),
    );
  }

  factory TripPoll.fromJson(Map<String, dynamic> json) =>
      TripPoll.fromMap(json);

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripId': tripId,
    'question': question,
    'options': options,
    'votes': votes,
    'createdBy': createdBy,
    'closed': closed,
    'createdAt': createdAt == null ? null : formatDateTimeUtc(createdAt!),
  };

  Map<String, dynamic> toJson() => toMap();

  TripPoll copyWith({
    String? id,
    String? tripId,
    String? question,
    List<String>? options,
    Map<String, int>? votes,
    String? createdBy,
    bool? closed,
    DateTime? createdAt,
  }) {
    return TripPoll(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      question: question ?? this.question,
      options: options ?? this.options,
      votes: votes ?? this.votes,
      createdBy: createdBy ?? this.createdBy,
      closed: closed ?? this.closed,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// A copy with [userId]'s vote set to [option], or removed when [option]
  /// is null.
  TripPoll withVote(String userId, int? option) {
    final next = Map.of(votes);
    if (option == null) {
      next.remove(userId);
    } else {
      next[userId] = option;
    }
    return copyWith(votes: Map.unmodifiable(next));
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is TripPoll &&
            id == other.id &&
            tripId == other.tripId &&
            question == other.question &&
            listEquals(options, other.options) &&
            mapEquals(votes, other.votes) &&
            createdBy == other.createdBy &&
            closed == other.closed &&
            createdAt == other.createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    question,
    Object.hashAll(options),
    Object.hashAllUnordered(
      votes.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    createdBy,
    closed,
    createdAt,
  );
}
