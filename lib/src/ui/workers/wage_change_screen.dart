import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/wage.dart';
import '../../models/worker.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';

/// Records a new pay rate from a chosen date.
///
/// The screen is built around one idea: the old rate is kept. It is shown
/// side by side with the new one, with the exact date it stops applying, so
/// nobody believes they have overwritten last cycle's payroll.
class WageChangeScreen extends ConsumerStatefulWidget {
  const WageChangeScreen({
    required this.worker,
    required this.currentWage,
    super.key,
  });

  final Worker worker;
  final Wage? currentWage;

  @override
  ConsumerState<WageChangeScreen> createState() => _WageChangeScreenState();
}

class _WageChangeScreenState extends ConsumerState<WageChangeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _otRate = TextEditingController();
  late DateTime _from;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _from = dateOnly(DateTime.now());
    _otRate.text = widget.currentWage?.otHourlyRate?.toStringAsFixed(0) ?? '';
  }

  @override
  void dispose() {
    _amount.dispose();
    _otRate.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _from,
      firstDate: dateOnly(widget.worker.joiningDate),
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: 'New rate applies from',
    );
    if (picked != null) setState(() => _from = dateOnly(picked));
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(workerControllerProvider).addWage(
            workerId: widget.worker.id,
            wageType: widget.worker.wageType,
            amount: double.parse(_amount.text.trim()),
            effectiveFrom: _from,
            otHourlyRate: widget.worker.wageType == WageType.daily
                ? double.tryParse(_otRate.text.trim())
                : null,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'New rate saved from ${Fmt.dayMedium.format(_from)}. The old rate '
            'is still on record.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final symbol = ref.watch(currencySymbolProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final current = widget.currentWage;
    final isMonthly = widget.worker.wageType == WageType.monthly;
    final per = isMonthly ? 'a month' : 'a day';
    final closesOn = _from.subtract(const Duration(days: 1));

    return Scaffold(
      appBar: AppBar(title: const Text('Change wage')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            Text(
              widget.worker.name,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            SectionCard(
              title: 'Rate on record now',
              subtitle: current == null
                  ? 'No rate has been set yet'
                  : 'In force since ${Fmt.dayMedium.format(current.effectiveFrom)}',
              child: Column(
                children: [
                  SummaryRow(
                    label: isMonthly ? 'Monthly salary' : 'Wage per day',
                    value: current == null
                        ? '-'
                        : Fmt.money(current.amount, symbol),
                    emphasis: true,
                  ),
                  if (current?.otHourlyRate case final double ot)
                    SummaryRow(
                      label: 'Overtime per hour',
                      value: Fmt.money(ot, symbol),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amount,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: isMonthly ? 'New monthly salary' : 'New wage per day',
                prefixText: '$symbol ',
              ),
              validator: (v) {
                final value = double.tryParse((v ?? '').trim());
                if (value == null) return 'Enter an amount in numbers';
                if (value <= 0) return 'The amount must be more than zero';
                return null;
              },
            ),
            if (!isMonthly) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _otRate,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Overtime rate per hour (optional)',
                  prefixText: '$symbol ',
                ),
              ),
            ],
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: _pickDate,
              leading: const Icon(Icons.event_outlined),
              title: const Text('Applies from'),
              subtitle: Text(Fmt.dayFull.format(_from)),
              trailing: const Icon(Icons.edit_calendar_outlined),
            ),
            const SizedBox(height: 10),
            NoticeBanner(
              tone: NoticeTone.info,
              icon: Icons.history,
              message: current == null
                  ? 'This becomes the first rate on record for '
                      '${widget.worker.name}.'
                  : 'The old rate of ${Fmt.money(current.amount, symbol)} $per '
                      'is kept and stops applying on '
                      '${Fmt.dayMedium.format(closesOn)}. Cycles already paid '
                      'are not recalculated.',
            ),
            const SizedBox(height: 10),
            Text(
              'Wages are append-only. Every past day is always paid at the '
              'rate that applied on that day.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save new rate'),
          ),
        ),
      ),
    );
  }
}
