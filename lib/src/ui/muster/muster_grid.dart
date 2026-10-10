import 'package:flutter/material.dart';

import '../../core/attendance_cycle.dart';
import '../../models/worker.dart';
import '../../providers/payroll_providers.dart';
import '../common/formatters.dart';
import '../theme/status_style.dart';

/// Fixed geometry. Every column of the grid uses the same constants, which is
/// what guarantees the three vertical panes stay aligned to the pixel.
const double _rowHeight = 48;
const double _headerHeight = 52;
const double _nameWidth = 132;
const double _cellWidth = 42;
const double _totalsWidth = 76;

/// The classic muster register: workers down, days across.
///
/// Scrolls in both directions with the name column and the day header frozen,
/// and a frozen totals column on the right.
///
/// How it works: there is exactly one scrollable the finger can touch - the
/// body. The header strip, the name column and the totals column are
/// `NeverScrollableScrollPhysics` views that the body's controller mirrors on
/// every offset change. Driving the sync one way only means there is no
/// feedback loop to guard against, and because all three panes are built from
/// the same fixed row height their scroll extents are identical, so nothing
/// can drift.
class MusterGrid extends StatefulWidget {
  const MusterGrid({
    required this.data,
    required this.onCellTap,
    required this.onWorkerTap,
    super.key,
  });

  final MusterData data;
  final void Function(MusterRow row, DateTime day) onCellTap;
  final void Function(Worker worker) onWorkerTap;

  @override
  State<MusterGrid> createState() => _MusterGridState();
}

class _MusterGridState extends State<MusterGrid> {
  final _bodyH = ScrollController();
  final _headerH = ScrollController();
  final _bodyV = ScrollController();
  final _namesV = ScrollController();
  final _totalsV = ScrollController();

  @override
  void initState() {
    super.initState();
    _bodyH.addListener(() => _mirror(_bodyH, [_headerH]));
    _bodyV.addListener(() => _mirror(_bodyV, [_namesV, _totalsV]));
  }

  void _mirror(ScrollController source, List<ScrollController> followers) {
    if (!source.hasClients) return;
    final offset = source.offset;
    for (final follower in followers) {
      if (!follower.hasClients) continue;
      final position = follower.position;
      final target = offset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((position.pixels - target).abs() > 0.5) {
        follower.jumpTo(target);
      }
    }
  }

  @override
  void dispose() {
    _bodyH.dispose();
    _headerH.dispose();
    _bodyV.dispose();
    _namesV.dispose();
    _totalsV.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final days = widget.data.days;
    final rows = widget.data.rows;

    return Column(
      children: [
        // ---- frozen header row -------------------------------------------
        SizedBox(
          height: _headerHeight,
          child: Row(
            children: [
              _Frame(
                width: _nameWidth,
                height: _headerHeight,
                color: scheme.surfaceContainerHigh,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(
                      'Worker',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _headerH,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Row(
                    children: [
                      for (final day in days)
                        _DayHeaderCell(
                          key: ValueKey('h${dateKeyOf(day)}'),
                          day: day,
                          isOff: widget.data.weeklyOffKeys
                              .contains(dateKeyOf(day)),
                          isHoliday: widget.data.holidayKeys
                              .contains(dateKeyOf(day)),
                        ),
                    ],
                  ),
                ),
              ),
              _Frame(
                width: _totalsWidth,
                height: _headerHeight,
                color: scheme.surfaceContainerHigh,
                child: Text(
                  'Worked',
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
        // ---- body ---------------------------------------------------------
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: _nameWidth,
                child: SingleChildScrollView(
                  controller: _namesV,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      for (final row in rows)
                        _NameCell(
                          key: ValueKey('n${row.worker.id}'),
                          row: row,
                          onTap: () => widget.onWorkerTap(row.worker),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Scrollbar(
                  controller: _bodyV,
                  child: SingleChildScrollView(
                    controller: _bodyV,
                    child: SingleChildScrollView(
                      controller: _bodyH,
                      scrollDirection: Axis.horizontal,
                      child: Column(
                        children: [
                          for (final row in rows)
                            Row(
                              key: ValueKey('r${row.worker.id}'),
                              children: [
                                for (final day in days)
                                  _MarkCell(
                                    key: ValueKey(
                                      '${row.worker.id}@${dateKeyOf(day)}',
                                    ),
                                    row: row,
                                    day: day,
                                    isOff: widget.data.weeklyOffKeys
                                        .contains(dateKeyOf(day)),
                                    isHoliday: widget.data.holidayKeys
                                        .contains(dateKeyOf(day)),
                                    onTap: () => widget.onCellTap(row, day),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: _totalsWidth,
                child: SingleChildScrollView(
                  controller: _totalsV,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      for (final row in rows)
                        _TotalsCell(
                          key: ValueKey('t${row.worker.id}'),
                          row: row,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A grid cell with the standard hairline borders, so every pane lines up.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.width,
    required this.height,
    required this.child,
    this.color,
    this.onTap,
    this.alignment = Alignment.center,
  });

  final double width;
  final double height;
  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cell = Container(
      width: width,
      height: height,
      alignment: alignment,
      decoration: BoxDecoration(
        color: color,
        border: Border(
          right: BorderSide(color: scheme.outlineVariant),
          bottom: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: child,
    );
    if (onTap == null) return cell;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: cell,
    );
  }
}

class _DayHeaderCell extends StatelessWidget {
  const _DayHeaderCell({
    required this.day,
    required this.isOff,
    required this.isHoliday,
    super.key,
  });

  final DateTime day;
  final bool isOff;
  final bool isHoliday;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isToday = dateOnly(DateTime.now()) == day;
    return _Frame(
      width: _cellWidth,
      height: _headerHeight,
      color: isToday
          ? scheme.primaryContainer
          : (isOff || isHoliday
              ? scheme.surfaceContainerHighest
              : scheme.surfaceContainerHigh),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${day.day}',
            style: TextStyle(
              fontSize: 15,
              height: 1.1,
              fontWeight: FontWeight.w600,
              color: isToday ? scheme.onPrimaryContainer : null,
              fontFamily: 'IBM Plex Mono',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            Fmt.weekdayLetter.format(day).substring(0, 1),
            style: TextStyle(
              fontSize: 10,
              height: 1.1,
              fontWeight: FontWeight.w600,
              color: isHoliday
                  ? scheme.primary
                  : (isOff ? scheme.error : scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _NameCell extends StatelessWidget {
  const _NameCell({required this.row, required this.onTap, super.key});

  final MusterRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Frame(
      width: _nameWidth,
      height: _rowHeight,
      onTap: onTap,
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.worker.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.15,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              [
                row.worker.code,
                row.worker.wageType.code == 'monthly' ? 'M' : 'D',
              ].whereType<String>().join(' - '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.15,
                fontFamily: 'IBM Plex Mono',
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MarkCell extends StatelessWidget {
  const _MarkCell({
    required this.row,
    required this.day,
    required this.isOff,
    required this.isHoliday,
    required this.onTap,
    super.key,
  });

  final MusterRow row;
  final DateTime day;
  final bool isOff;
  final bool isHoliday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final employed = row.worker.isEmployedOn(day);
    final entry = row.markOn(day);

    if (!employed) {
      // Not on the books that day. Visibly different from both a mark and a
      // blank mark: there was nothing to record.
      return _Frame(
        width: _cellWidth,
        height: _rowHeight,
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
        child: Text(
          '/',
          style: TextStyle(
            fontSize: 13,
            color: scheme.outline,
          ),
        ),
      );
    }

    final style = StatusPalette.of(context, entry?.status);
    return _Frame(
      width: _cellWidth,
      height: _rowHeight,
      onTap: onTap,
      color: entry == null
          ? (isOff || isHoliday
              ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
              : null)
          : style.background,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            style.code,
            style: TextStyle(
              fontFamily: 'IBM Plex Mono',
              fontSize: style.code.length > 2 ? 11 : 13.5,
              height: 1.1,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: style.foreground,
            ),
          ),
          if ((entry?.otHours ?? 0) > 0)
            Text(
              '+${Fmt.days(entry!.otHours)}',
              style: TextStyle(
                fontFamily: 'IBM Plex Mono',
                fontSize: 9,
                height: 1.1,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalsCell extends StatelessWidget {
  const _TotalsCell({required this.row, super.key});

  final MusterRow row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Frame(
      width: _totalsWidth,
      height: _rowHeight,
      color: scheme.surfaceContainerLow,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            Fmt.days(row.workedDays),
            style: const TextStyle(
              fontSize: 15,
              height: 1.1,
              fontWeight: FontWeight.w600,
              fontFamily: 'IBM Plex Mono',
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            row.otHours > 0
                ? 'OT ${Fmt.days(row.otHours)}h'
                : (row.notMarkedDays > 0 ? '${row.notMarkedDays} blank' : '-'),
            style: TextStyle(
              fontSize: 9.5,
              height: 1.1,
              fontWeight: FontWeight.w600,
              color: row.notMarkedDays > 0 && row.otHours == 0
                  ? scheme.error
                  : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
