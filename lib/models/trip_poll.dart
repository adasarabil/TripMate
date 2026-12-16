import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// A question the group votes on, such as "Which hostel in Florence?".
///
/// Each member has at most one vote, stored as the index of the chosen
/// option. The member who asked can close the poll; closed polls keep their
/// votes but take no new ones.
@immutable
class TripPoll {
  TripPoll({
    required this.id,
    required this.tripId,
    required this.question,
    required List<String> options,
    required this.createdBy,
    Map<String, int> votesByUserId = const {},
    this.closed = false,
    this.createdAt,
  }) : options = List.unmodifiable(options),
       votesByUserId = Map.unmodifiable(votesByUserId);

  factory TripPoll.fromMap(Map<String, dynamic> map, {String? id}) {
    final options = [
      for (final option in parseStringList(map['options']))
        if (option.trim().isNotEmpty) option.trim(),
    ];
    return TripPoll(
      id: id ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      question: parseString(map['question']),
      options: options,
      createdBy: parseString(map['createdBy']),
      votesByUserId: {
        for (final entry in parseStringIntMap(map['votesByUserId']).entries)
          if (entry.value >= 0 && entry.value < options.length)
            entry.key: entry.value,
      },
      closed: parseBool(map['closed']),
      createdAt: parseOptionalDateTime(map['createdAt']),
    );
  }

  factory TripPoll.fromJson(Map<String, dynamic> json) =>
      TripPoll.fromMap(json);

  final String id;
  final String tripId;
  final String question;
  final List<String> options;

  /// User who asked the question; only they can close or delete the poll.
  final String createdBy;

  /// User ID → index of the chosen option.
  final Map<String, int> votesByUserId;
  final bool closed;
  final DateTime? createdAt;

  int get totalVotes => votesByUserId.length;

  /// Number of votes for each option, in the order of [options].
  List<int> get voteCounts {
    final counts = List<int>.filled(options.length, 0);
    for (final index in votesByUserId.values) {
      counts[index]++;
    }
    return counts;
  }

  /// Members who voted for the option at [index], sorted by ID.
  List<String> votersFor(int index) => [
    for (final entry in votesByUserId.entries)
      if (entry.value == index) entry.key,
  ]..sort();

  /// Option [userId] voted for, or null.
  int? voteOf(String userId) => votesByUserId[userId];

  /// Indexes of the options with the most votes; empty before the first
  /// vote. More than one means a tie.
  List<int> get leadingOptions {
    final counts = voteCounts;
    var best = 0;
    for (final count in counts) {
      if (count > best) best = count;
    }
    if (best == 0) return const [];
    return [
      for (var i = 0; i < counts.length; i++)
        if (counts[i] == best) i,
    ];
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripId': tripId,
    'question': question,
    'options': List<String>.of(options),
    'createdBy': createdBy,
    'votesByUserId': Map<String, int>.of(votesByUserId),
    'closed': closed,
    'createdAt': createdAt == null ? null : formatDateTimeUtc(createdAt!),
  };

  Map<String, dynamic> toJson() => toMap();

  TripPoll copyWith({
    String? id,
    String? tripId,
    String? question,
    List<String>? options,
    String? createdBy,
    Map<String, int>? votesByUserId,
    bool? closed,
    DateTime? createdAt,
  }) {
    return TripPoll(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      question: question ?? this.question,
      options: options ?? this.options,
      createdBy: createdBy ?? this.createdBy,
      votesByUserId: votesByUserId ?? this.votesByUserId,
      closed: closed ?? this.closed,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// A copy where [userId] voted for [index], or has no vote when [index]
  /// is null.
  TripPoll withVote(String userId, int? index) {
    final votes = Map<String, int>.of(votesByUserId);
    if (index == null) {
      votes.remove(userId);
    } else {
      votes[userId] = index;
    }
    return copyWith(votesByUserId: votes);
  }

  @override
  bool operator ==(Object other) =>
      other is TripPoll &&
      other.id == id &&
      other.tripId == tripId &&
      other.question == question &&
      listEquals(other.options, options) &&
      other.createdBy == createdBy &&
      mapEquals(other.votesByUserId, votesByUserId) &&
      other.closed == closed &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    question,
    Object.hashAll(options),
    createdBy,
    Object.hashAllUnordered(
      votesByUserId.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    closed,
    createdAt,
  );
}
