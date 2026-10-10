import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums.dart';
import '../../models/worker.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';
import '../common/worker_avatar.dart';
import 'worker_detail_screen.dart';
import 'worker_form_screen.dart';

class WorkersScreen extends ConsumerStatefulWidget {
  const WorkersScreen({super.key});

  @override
  ConsumerState<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends ConsumerState<WorkersScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(workerFilterProvider);
    final notifier = ref.read(workerFilterProvider.notifier);
    final workersAsync = ref.watch(allWorkersProvider);
    final workers = ref.watch(filteredWorkersProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Workers')),
      floatingActionButton: FloatingActionButton.extended(
        // Unique tag: several tabs stay alive inside the shell's IndexedStack,
        // so the default shared hero tag would collide on every transition.
        heroTag: 'fab-add-worker',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const WorkerFormScreen()),
        ),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add worker'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: notifier.setQuery,
              decoration: InputDecoration(
                hintText: 'Search name, code or phone',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: filter.query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          notifier.setQuery('');
                        },
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Active')),
                    ButtonSegment(value: true, label: Text('Archived')),
                  ],
                  selected: {filter.showArchived},
                  onSelectionChanged: (s) =>
                      notifier.setShowArchived(s.first),
                  showSelectedIcon: false,
                ),
                const SizedBox(width: 10),
                for (final type in WageType.values) ...[
                  FilterChip(
                    label: Text(type == WageType.monthly ? 'Monthly' : 'Daily'),
                    selected: filter.wageType == type,
                    onSelected: (on) =>
                        notifier.setWageType(on ? type : null),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: switch (workersAsync) {
              AsyncError(:final error) => ErrorState(
                  message: 'Could not load your workers.\n$error',
                  onRetry: () => ref.invalidate(allWorkersProvider),
                ),
              AsyncLoading() when !workersAsync.hasValue =>
                const LoadingState(),
              _ when workers.isEmpty => EmptyState(
                  icon: filter.query.isEmpty
                      ? Icons.groups_outlined
                      : Icons.search_off,
                  title: _emptyTitle(filter),
                  message: _emptyMessage(filter),
                ),
              _ => ListView.builder(
                  itemCount: workers.length,
                  padding: const EdgeInsets.only(bottom: 96),
                  itemBuilder: (context, i) => _WorkerListTile(
                    key: ValueKey(workers[i].id),
                    worker: workers[i],
                  ),
                ),
            },
          ),
        ],
      ),
    );
  }

  String _emptyTitle(WorkerFilter filter) {
    if (filter.query.isNotEmpty) return 'No match for "${filter.query}"';
    if (filter.showArchived) return 'No archived workers';
    return 'No workers yet';
  }

  String _emptyMessage(WorkerFilter filter) {
    if (filter.query.isNotEmpty) {
      return 'Try part of the name, the short code, or the phone number.';
    }
    if (filter.showArchived) {
      return 'Workers you exit are kept here with all their past attendance '
          'and payroll. Nothing is ever deleted.';
    }
    return 'Add your first worker and you can start marking attendance today.';
  }
}

class _WorkerListTile extends ConsumerWidget {
  const _WorkerListTile({required this.worker, super.key});

  final Worker worker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wage = ref.watch(currentWageProvider(worker.id));
    final symbol = ref.watch(currencySymbolProvider);
    final scheme = Theme.of(context).colorScheme;

    return ListTile(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WorkerDetailScreen(workerId: worker.id),
        ),
      ),
      leading: WorkerAvatar(worker: worker),
      title: Row(
        children: [
          Flexible(
            child: Text(
              worker.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (worker.code case final String code) ...[
            const SizedBox(width: 6),
            Text(
              code,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            MetaChip(
              label: worker.wageType == WageType.monthly ? 'Monthly' : 'Daily',
              icon: worker.wageType == WageType.monthly
                  ? Icons.calendar_month_outlined
                  : Icons.today_outlined,
              color: scheme.primary,
            ),
            Text(
              wage == null
                  ? 'Rate not set'
                  : Fmt.money(wage.amount, symbol) +
                      (worker.wageType == WageType.daily ? ' / day' : ' / month'),
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontFamily: 'IBM Plex Mono',
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (worker.exitDate case final DateTime exit)
              MetaChip(
                label: 'Left ${Fmt.dayShort.format(exit)}',
                icon: Icons.logout,
                color: scheme.error,
              ),
          ],
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}
