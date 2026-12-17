import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../models/expense.dart';
import 'expenses_common.dart';

/// A display hint inferred from the description. No category is persisted.
enum ExpenseCategory {
  food('Food', Icons.restaurant_rounded),
  stay('Stay', Icons.bed_rounded),
  transport('Transport', Icons.train_rounded),
  other('Other', Icons.receipt_long_rounded);

  const ExpenseCategory(this.label, this.icon);
  final String label;
  final IconData icon;

  static final _food = RegExp(
    r'\b(dinner|lunch|breakfast|food|restaurant|cafe|coffee|pizza|gelato|drinks?|bar|market|groceries|grocer|meal|yemek|kahve)\b',
  );
  static final _stay = RegExp(
    r'\b(hostel|hotel|airbnb|apartment|room|otel|lodging)\b',
  );
  static final _travel = RegExp(
    r'\b(train|bus|flight|plane|taxi|uber|metro|ferry|gondola|tickets?|fuel|car|tram|taksi|tren|otobüs)\b',
  );

  static ExpenseCategory infer(String description) {
    final text = description.toLowerCase();
    if (_food.hasMatch(text)) return food;
    if (_stay.hasMatch(text)) return stay;
    if (_travel.hasMatch(text)) return transport;
    return other;
  }

  Color color(ColorScheme colors) => switch (this) {
    food => colors.tertiary,
    stay => colors.primary,
    transport =>
      colors.brightness == Brightness.dark
          ? const Color(0xFF61D5C5)
          : const Color(0xFF087F79),
    other => colors.onSurfaceVariant,
  };
}

class ExpenseIcon extends StatelessWidget {
  const ExpenseIcon({super.key, required this.description});
  final String description;

  @override
  Widget build(BuildContext context) {
    final category = ExpenseCategory.infer(description);
    final color = category.color(Theme.of(context).colorScheme);
    return CircleAvatar(
      radius: 19,
      backgroundColor: color.withValues(alpha: .12),
      child: Icon(
        category.icon,
        size: 20,
        color: color,
        semanticLabel: category.label,
      ),
    );
  }
}

class SpendingBreakdown extends StatelessWidget {
  const SpendingBreakdown({
    super.key,
    required this.expenses,
    required this.currency,
  });
  final List<Expense> expenses;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amounts = <ExpenseCategory, int>{};
    var total = 0;
    for (final expense in expenses) {
      if (expense.amountMinor <= 0) continue;
      final category = ExpenseCategory.infer(expense.description);
      amounts[category] = (amounts[category] ?? 0) + expense.amountMinor;
      total += expense.amountMinor;
    }
    if (total == 0) return const SizedBox.shrink();
    final categories = amounts.keys.toList()
      ..sort((a, b) => amounts[b]!.compareTo(amounts[a]!));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text('Spending by category', style: theme.textTheme.titleSmall),
            Row(
              spacing: 16,
              children: [
                SizedBox.square(
                  dimension: MediaQuery.sizeOf(context).width < 360 ? 68 : 88,
                  child: CustomPaint(
                    key: const Key('spending-ring'),
                    painter: _Ring([
                      for (final category in categories)
                        (
                          category.color(theme.colorScheme),
                          amounts[category]! / total,
                        ),
                    ]),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${expenses.length}',
                              style: theme.textTheme.titleLarge,
                            ),
                            Text(
                              expenses.length == 1 ? 'item' : 'items',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    spacing: 7,
                    children: [
                      for (final category in categories)
                        Row(
                          spacing: 6,
                          children: [
                            Icon(
                              category.icon,
                              size: 16,
                              color: category.color(theme.colorScheme),
                            ),
                            Expanded(
                              child: Text(
                                category.label,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            Flexible(
                              fit: FlexFit.tight,
                              child: FittedBox(
                                alignment: Alignment.centerRight,
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  ExpenseFormat.money(
                                    amounts[category]!,
                                    currency,
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.slices);
  final List<(Color, double)> slices;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.shortestSide * .145;
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    var start = -math.pi / 2;
    for (final (color, share) in slices) {
      final sweep = share * math.pi * 2;
      final gap = slices.length == 1 ? 0.0 : math.min(.06, sweep * .2);
      canvas.drawArc(
        rect,
        start + gap / 2,
        sweep - gap,
        false,
        paint..color = color,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_Ring oldDelegate) =>
      !listEquals(slices, oldDelegate.slices);
}
