import '../../models/models.dart';
import 'expenses_common.dart';

/// Plain-text summary of a trip's transfers, ready to paste into a group
/// chat:
///
/// ```text
/// Interrail Summer: settle up
/// Total spent: €595.00
///
/// Who pays whom:
/// • Arda → Ata: €83.00
/// • Emre → Ata: €43.00 (paid)
///
/// Shared from TripMate
/// ```
String buildSettlementSummary({
  required String tripTitle,
  required String currencyCode,
  required int totalSpentMinor,
  required List<Settlement> transfers,
  required bool Function(Settlement transfer) isPaid,
  required String Function(String userId) nameOf,
}) {
  final lines = <String>[
    '$tripTitle: settle up',
    'Total spent: ${ExpenseFormat.money(totalSpentMinor, currencyCode)}',
    '',
  ];
  if (transfers.isEmpty) {
    lines.add('Everyone is settled up.');
  } else {
    lines.add('Who pays whom:');
    for (final transfer in transfers) {
      final amount = ExpenseFormat.money(transfer.amountMinor, currencyCode);
      final paid = isPaid(transfer) ? ' (paid)' : '';
      lines.add(
        '• ${nameOf(transfer.fromUserId)} → ${nameOf(transfer.toUserId)}: '
        '$amount$paid',
      );
    }
    if (transfers.every(isPaid)) {
      lines
        ..add('')
        ..add('All transfers are paid.');
    }
  }
  lines
    ..add('')
    ..add('Shared from TripMate');
  return lines.join('\n');
}
