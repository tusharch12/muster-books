import 'package:flutter/material.dart';

import '../../core/attendance_cycle.dart';
import 'formatters.dart';

/// One named section of a date-grouped list - see [groupByDate].
class DateGroup<T> {
  const DateGroup({required this.label, required this.items});

  final String label;
  final List<T> items;
}

/// Buckets [items] into date sections the way a bank statement or chat app
/// does once history gets long, rather than one header per exact calendar
/// day: **Today**, **Yesterday**, **This week** (the rest of the last 7
/// days), **This month** (the rest of the current calendar month), then one
/// bucket per older month ("September 2026"). See
/// `docs/ledger-ui-improvements.md` #3.
///
/// Shared by the Bills and Payments/Deposits tabs rather than reimplemented
/// per screen, so a third date-ordered list (a future muster roll view, say)
/// gets the same treatment for free.
///
/// [items] must already be sorted newest-first - this only buckets, it never
/// reorders, and each group keeps that same relative order.
List<DateGroup<T>> groupByDate<T>(
  List<T> items,
  DateTime Function(T item) dateOf, {
  DateTime? now,
}) {
  final today = dateOnly(now ?? DateTime.now());
  final yesterday = today.subtract(const Duration(days: 1));
  final weekStart = today.subtract(const Duration(days: 6));
  final monthStart = DateTime(today.year, today.month, 1);

  final order = <String>[];
  final buckets = <String, List<T>>{};

  for (final item in items) {
    final d = dateOnly(dateOf(item));
    final label = switch (d) {
      _ when d == today => 'Today',
      _ when d == yesterday => 'Yesterday',
      _ when !d.isBefore(weekStart) => 'This week',
      _ when !d.isBefore(monthStart) => 'This month',
      _ => Fmt.monthYear.format(d),
    };
    buckets.putIfAbsent(label, () {
      order.add(label);
      return [];
    }).add(item);
  }

  return [
    for (final label in order) DateGroup(label: label, items: buckets[label]!),
  ];
}

/// The small section header above each [DateGroup] - shared so the Bills and
/// Payments/Deposits tabs read as one consistent list style rather than two
/// separate ones.
class DateGroupHeader extends StatelessWidget {
  const DateGroupHeader({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Text(
        label,
        style: text.labelLarge?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
