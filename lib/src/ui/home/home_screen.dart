import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/bill.dart';
import '../../providers/attendance_providers.dart';
import '../../providers/bill_providers.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/repository_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../ledger/bill_detail_screen.dart';
import '../ledger/create_bill_screen.dart';
import '../today/today_screen.dart';
import 'activity_screen.dart';

/// The screen the app now opens on.
///
/// Today's screen answered one question only - "is everyone marked" - and
/// made the owner dig into three other tabs for money. This one is the
/// one-glance version of all of it: attendance progress, what is owed in
/// both directions, and the last few bills, with the heavy jobs (marking
/// everyone, raising a bill, reviewing the full roster) one tap away rather
/// than built in here twice.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = dateOnly(DateTime.now());
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Home', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            // "Tuesday, 13 Oct" - full weekday, no year, so the owner can tell
            // at a glance this is today and not a stale screenshot.
            Text(
              '${Fmt.weekdayName(today.weekday)}, ${Fmt.dayShort.format(today)}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(sessionRepositoryProvider).signOut(),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          // Extra bottom room (vs. the 24 every other edge gets) so the
          // stacked FAB never sits on top of the last recent-activity row.
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AttendanceCard(date: today),
              const _LedgerSummarySection(),
              const _RecentActivitySection(),
            ],
          ),
        ),
      ),
      floatingActionButton: const _HomeFab(),
    );
  }
}

/// A small-caps-feeling label above a value or a section - the same visual
/// job `_TotalBanner`'s `vocab.totalLabel` does in `ledger_accounts_screen.dart`,
/// reused here as its own widget since this screen needs it three times.
class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
      ),
    );
  }
}

/// The biggest thing on the screen, by design - today's mark progress, the
/// one bulk action that clears nearly all of it in a tap, and the door into
/// the full roster for the exceptions. Always today's date; unlike
/// [TodayScreen] this card never follows [selectedDateProvider] because a
/// dashboard that can drift to showing yesterday's count with no indication
/// would be worse than not showing a count at all.
class _AttendanceCard extends ConsumerWidget {
  const _AttendanceCard({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final progress = ref.watch(markProgressProvider(date));
    final dayStatus = ref.watch(dayStatusProvider(date));
    final role = ref.watch(roleProvider);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "Today's attendance",
                    style: text.labelLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                Text(
                  Fmt.dayShort.format(date),
                  style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${progress.marked}',
                    style: text.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFamily: 'IBM Plex Mono',
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  TextSpan(
                    text: '  / ${progress.total} marked',
                    style: text.titleMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress.fraction,
                minHeight: 6,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 12),
            switch (progress.isComplete) {
              true => Text(
                  '✓ Everyone marked',
                  style: text.titleMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              false when role.canMarkAttendance =>
                _MarkAllCta(date: date, progress: progress, dayStatus: dayStatus),
              false => const NoticeBanner(
                  tone: NoticeTone.info,
                  icon: Icons.visibility_outlined,
                  message: 'You can view attendance but cannot mark it. Ask '
                      'an admin to make changes.',
                ),
            },
            const SizedBox(height: 4),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const TodayScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'View roster ›',
                  style: text.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one-tap bulk fill, fired from the dashboard instead of the full
/// roster. Same controller call, same undo, same wording as
/// `_MarkAllPanel` in `today_screen.dart` - this is the identical action
/// seen from a different screen, not a second implementation of it.
class _MarkAllCta extends ConsumerWidget {
  const _MarkAllCta({
    required this.date,
    required this.progress,
    required this.dayStatus,
  });

  final DateTime date;
  final MarkProgress progress;
  final DayStatus dayStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final bulk = ref.watch(bulkStatusProvider(date));
    final controller = ref.read(attendanceControllerProvider);
    final messenger = ScaffoldMessenger.of(context);

    Future<void> fill() async {
      try {
        final outcome = await controller.fillUnmarked(date);
        messenger
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                outcome.didNothing
                    ? 'Everyone was already marked.'
                    : 'Marked ${outcome.filled.length} as '
                        '${bulk.label.toLowerCase()}'
                        '${outcome.skipped == 0 ? '.' : '. ${outcome.skipped} already marked were left as they were.'}',
              ),
              action: outcome.didNothing
                  ? null
                  : SnackBarAction(
                      label: 'Undo',
                      onPressed: () => controller.undoFill(outcome),
                    ),
            ),
          );
      } on StateError catch (e) {
        messenger
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${progress.pending} still blank',
          style: text.labelLarge?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: dayStatus.canEdit ? fill : null,
          child: const Text('✓ Mark all present'),
        ),
      ],
    );
  }
}

/// "Ledger" eyebrow, the receivable/payable two-up grid, and the wages
/// caveat caption underneath both cards.
class _LedgerSummarySection extends ConsumerWidget {
  const _LedgerSummarySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final symbol = ref.watch(currencySymbolProvider);
    final role = ref.watch(roleProvider);
    final customers =
        ref.watch(ledgerPartiesProvider(LedgerPartyType.customer)).valueOrNull ??
            const [];
    final suppliers =
        ref.watch(ledgerPartiesProvider(LedgerPartyType.supplier)).valueOrNull ??
            const [];

    double totalOf(List<dynamic> parties) =>
        parties.fold(0.0, (sum, p) => sum + (p.balance as double).abs());
    // Only the accounts that genuinely still owe or are owed count toward
    // "N customers owe" / "N suppliers" - a settled account is not part of
    // the story this subtitle is telling, exactly like `_PartyTile`'s own
    // `settled` check one screen over.
    int outstandingCountOf(List<dynamic> parties) =>
        parties.where((p) => (p.balance as double).abs() >= 0.5).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Eyebrow('Ledger'),
        // `IntrinsicHeight` first, because this whole screen is one
        // `SingleChildScrollView` - the vertical axis is unbounded there, and
        // `Row`'s `CrossAxisAlignment.stretch` needs a bounded cross axis
        // (height, for a Row) to stretch both cards to the taller one's
        // height. Without it this throws "BoxConstraints forces an infinite
        // height" the instant this section mounts.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _LedgerTotalCard(
                  label: 'Receivable',
                  amount: totalOf(customers),
                  subtitle: '${outstandingCountOf(customers)} customers owe',
                  symbol: symbol,
                  containerColor: scheme.primaryContainer,
                  onContainerColor: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _LedgerTotalCard(
                  label: 'Payable',
                  amount: totalOf(suppliers),
                  subtitle: '${outstandingCountOf(suppliers)} suppliers',
                  symbol: symbol,
                  containerColor: scheme.tertiaryContainer,
                  onContainerColor: scheme.onTertiaryContainer,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              role.canViewPayroll
                  ? "Wages owed to workers aren't counted in either figure - "
                      'see Register for payroll.'
                  : "Wages owed to workers aren't shown here - ask an admin "
                      'for payroll.',
              textAlign: TextAlign.right,
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      ],
    );
  }
}

/// One half of the receivable/payable grid. Colour comes from the caller so
/// the same widget serves both the green/primary-tinted receivable card and
/// the brown/tertiary-tinted payable one, with no `if` on [LedgerPartyType]
/// inside this widget itself.
class _LedgerTotalCard extends StatelessWidget {
  const _LedgerTotalCard({
    required this.label,
    required this.amount,
    required this.subtitle,
    required this.symbol,
    required this.containerColor,
    required this.onContainerColor,
  });

  final String label;
  final double amount;
  final String subtitle;
  final String symbol;
  final Color containerColor;
  final Color onContainerColor;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelLarge?.copyWith(color: onContainerColor)),
          const SizedBox(height: 2),
          Text(
            Fmt.money(amount, symbol),
            style: text.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: onContainerColor,
              fontFamily: 'IBM Plex Mono',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(subtitle, style: text.bodySmall?.copyWith(color: onContainerColor)),
        ],
      ),
    );
  }
}

/// Up to 5 newest bills, across every party, plus a "View all" link into
/// [ActivityScreen] for the rest. Omitted entirely for a brand new business
/// with nothing posted yet - this is a glance list riding along the
/// dashboard, not a primary screen that owes anyone an empty state of its
/// own. Deliberately capped at 5 rather than growing inline - a dashboard
/// strip that can scroll to arbitrary length is not a glance anymore; the
/// full, groupable history belongs on its own screen instead.
class _RecentActivitySection extends ConsumerWidget {
  const _RecentActivitySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bills = ref.watch(recentBillsProvider(5)).valueOrNull ?? const [];
    if (bills.isEmpty) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [ const _Eyebrow('Recent activity'),
          InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ActivityScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'View all ›',
              style: text.labelLarge?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),],
        ),
       

        for (var i = 0; i < bills.length; i++) ...[
          _RecentBillRow(bill: bills[i]),
          if (i != bills.length - 1)
            Divider(height: 1, color: scheme.outlineVariant),
        ],
        
      ],
    );
  }
}

class _RecentBillRow extends ConsumerWidget {
  const _RecentBillRow({required this.bill});

  final Bill bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A walk-in bill ([Bill.isWalkIn]) has no [LedgerParty] behind it at all
    // - that is the point of one, not a data problem - so it is displayed
    // from [Bill.customerName] instead of skipping the row. Any other bill
    // still should always have a party; if one is ever missing (deleted
    // mid-stream, or the parties stream has not loaded yet), skip the row
    // rather than guess a direction and colour that could be wrong.
    final party =
        bill.partyId == null ? null : ref.watch(ledgerPartyProvider(bill.partyId!));
    if (!bill.isWalkIn && party == null) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final symbol = ref.watch(currencySymbolProvider);
    final days = DateTime.now().difference(bill.date).inDays;
    // A walk-in is always a sale - see `CreateBillScreen._showWalkInToggle`'s
    // doc comment: the toggle only ever exists on the customer direction.
    final isCustomer = bill.isWalkIn || party!.partyType == LedgerPartyType.customer;
    final name = bill.isWalkIn ? (bill.customerName ?? 'Walk-in') : party!.name;
    final tagColor = isCustomer ? scheme.primary : scheme.tertiary;
    final tag = isCustomer ? 'Billed · ${days}d' : 'Purchased · ${days}d';

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BillDetailScreen(billId: bill.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tag,
                    style: text.labelSmall?.copyWith(
                      color: tagColor,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'IBM Plex Mono',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // The bill's own gross total - not the party's net balance. The two
            // are different numbers by design (a balance nets every bill and
            // payment together; this is one bill), so they will not foot to
            // each other and that is expected, not a bug.
            Text(
              Fmt.money(bill.total, symbol),
              style: text.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The two quick actions every owner wants repeatable from the landing
/// screen, as a FAB stack rather than the inline button row this replaced -
/// straight into [CreateBillScreen] with no intermediate party-list screen.
/// `partyId` left null on both: that is exactly the "pick or add a party on
/// the next screen" path, same as `QuickBillScreen` itself used.
///
/// Purchase bills get the priority slot: the bigger, labelled, bottom-most
/// `FloatingActionButton.extended` - the one a thumb lands on first and the
/// one that reads by default, since recording what a supplier billed *you*
/// had no quick path anywhere in the app before this. "Create bill" (the
/// sales direction) sits above it as a small satellite FAB - still one tap
/// away, just not the default one.
///
/// Hidden entirely rather than merely disabled when the role cannot create
/// bills - the old button had no gate at all, which let a role without
/// [Role.canCreateBills] open the create form only to find it could not be
/// submitted. Matching the gate every other create entry point in the app
/// already has (see `BillsTab`'s FAB) closes that gap.
class _HomeFab extends ConsumerWidget {
  const _HomeFab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(roleProvider).canCreateBills) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.small(
          heroTag: 'fab-create-bill',
          tooltip: 'Create bill',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const CreateBillScreen(partyType: LedgerPartyType.customer),
            ),
          ),
          child: const Icon(Icons.post_add_outlined),
        ),
        const SizedBox(height: 12),
        FloatingActionButton.extended(
          heroTag: 'fab-purchase-bill',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const CreateBillScreen(partyType: LedgerPartyType.supplier),
            ),
          ),
          icon: const Icon(Icons.receipt_long_outlined),
          label: const Text('Add purchase bill'),
        ),
      ],
    );
  }
}
