import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../models/worker.dart';
import '../../providers/settings_providers.dart';
import '../../providers/worker_providers.dart';
import '../common/formatters.dart';
import '../common/state_views.dart';

/// Add or edit a worker.
///
/// In edit mode the pay rate is read-only: rates are append-only history, so
/// they are changed through "Change wage", never by typing over the old one.
class WorkerFormScreen extends ConsumerStatefulWidget {
  const WorkerFormScreen({this.worker, super.key});

  final Worker? worker;

  bool get isEdit => worker != null;

  @override
  ConsumerState<WorkerFormScreen> createState() => _WorkerFormScreenState();
}

class _WorkerFormScreenState extends ConsumerState<WorkerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _code;
  final _amount = TextEditingController();
  final _otRate = TextEditingController();

  late WageType _wageType;
  late DateTime _joining;
  List<Worker> _phoneDuplicates = const [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final w = widget.worker;
    _name = TextEditingController(text: w?.name ?? '');
    _phone = TextEditingController(text: w?.phone ?? '');
    _code = TextEditingController(text: w?.code ?? '');
    _wageType = w?.wageType ?? WageType.monthly;
    _joining = dateOnly(w?.joiningDate ?? DateTime.now());
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _code.dispose();
    _amount.dispose();
    _otRate.dispose();
    super.dispose();
  }

  Future<void> _checkPhone(String value) async {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      if (_phoneDuplicates.isNotEmpty) {
        setState(() => _phoneDuplicates = const []);
      }
      return;
    }
    final hits = await ref
        .read(workerControllerProvider)
        .duplicatesByPhone(digits);
    final others =
        hits.where((w) => w.id != widget.worker?.id).toList(growable: false);
    if (mounted) setState(() => _phoneDuplicates = others);
  }

  Future<void> _pickJoining() async {
    final today = dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _joining,
      firstDate: DateTime(today.year - 10),
      lastDate: today,
      helpText: 'Joining date',
    );
    if (picked != null) setState(() => _joining = dateOnly(picked));
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_phoneDuplicates.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('That phone number is already used'),
          content: Text(
            '${_phoneDuplicates.map((w) => w.name).join(', ')} already has '
            'this number. Two people sharing one phone is normal, but adding '
            'the same person twice will split their attendance.\n\n'
            'Save anyway?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Go back'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save anyway'),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }

    setState(() => _saving = true);
    final controller = ref.read(workerControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (widget.worker case final Worker existing) {
        await controller.update(
          existing.copyWith(
            name: _name.text.trim(),
            phone: _phone.text.trim(),
            code: _code.text.trim(),
            joiningDate: _joining,
            updatedAt: DateTime.now(),
          ),
        );
      } else {
        await controller.add(
          name: _name.text.trim(),
          wageType: _wageType,
          joiningDate: _joining,
          openingAmount: double.parse(_amount.text.trim()),
          phone: _phone.text,
          code: _code.text,
          otHourlyRate: double.tryParse(_otRate.text.trim()),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            widget.isEdit
                ? 'Saved ${_name.text.trim()}'
                : '${_name.text.trim()} added',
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
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEdit ? 'Edit worker' : 'Add worker'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              autofocus: !widget.isEdit,
              decoration: const InputDecoration(
                labelText: 'Full name',
                hintText: 'Ramesh Kumar',
              ),
              validator: (v) {
                final value = (v ?? '').trim();
                if (value.isEmpty) return 'Enter the worker name';
                if (value.length < 2) return 'That name looks too short';
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              onChanged: _checkPhone,
              decoration: const InputDecoration(
                labelText: 'Phone (optional)',
                prefixText: '+91 ',
                hintText: '9811012345',
              ),
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                if (digits.isEmpty) return null;
                if (digits.length != 10) {
                  return 'An Indian mobile number has 10 digits';
                }
                return null;
              },
            ),
            if (_phoneDuplicates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: NoticeBanner(
                  tone: NoticeTone.warning,
                  icon: Icons.warning_amber_rounded,
                  message:
                      '${_phoneDuplicates.map((w) => w.name).join(', ')} already '
                      'has this number.',
                ),
              ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Short code (optional)',
                hintText: 'RK-01',
                helperText: 'Shown next to the name. Useful when two workers '
                    'share a first name.',
                helperMaxLines: 3,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'How are they paid?',
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (widget.isEdit)
              NoticeBanner(
                tone: NoticeTone.info,
                icon: Icons.lock_outline,
                message:
                    '${_wageType.label} - the wage type is fixed once a worker '
                    'has pay history.',
              )
            else
              SegmentedButton<WageType>(
                segments: const [
                  ButtonSegment(
                    value: WageType.monthly,
                    icon: Icon(Icons.calendar_month_outlined),
                    label: Text('Monthly'),
                  ),
                  ButtonSegment(
                    value: WageType.daily,
                    icon: Icon(Icons.today_outlined),
                    label: Text('Daily'),
                  ),
                ],
                selected: {_wageType},
                onSelectionChanged: (s) =>
                    setState(() => _wageType = s.first),
              ),
            const SizedBox(height: 8),
            Text(
              _wageType == WageType.monthly
                  ? 'Monthly workers are paid a fixed salary, less any loss of pay.'
                  : 'Daily workers are paid for the days they actually work, '
                      'and can be marked for a double shift.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: _pickJoining,
              leading: const Icon(Icons.event_outlined),
              title: const Text('Joining date'),
              subtitle: Text(Fmt.dayFull.format(_joining)),
              trailing: const Icon(Icons.edit_calendar_outlined),
            ),
            Text(
              'Attendance cannot be marked before this date, and a mid-cycle '
              'joiner is paid pro-rata automatically.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            if (widget.isEdit)
              NoticeBanner(
                tone: NoticeTone.info,
                icon: Icons.history,
                message: 'Pay rates are history, not a setting. Use "Change '
                    'wage" on the worker page so the old rate stays on record.',
              )
            else ...[
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _wageType == WageType.monthly
                      ? 'Monthly salary'
                      : 'Wage per day',
                  prefixText: '$symbol ',
                ),
                validator: (v) {
                  final value = double.tryParse((v ?? '').trim());
                  if (value == null) return 'Enter an amount in numbers';
                  if (value <= 0) return 'The amount must be more than zero';
                  if (value > 10000000) return 'That amount looks wrong';
                  return null;
                },
              ),
              if (_wageType == WageType.daily) ...[
                const SizedBox(height: 14),
                TextFormField(
                  controller: _otRate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Overtime rate per hour (optional)',
                    prefixText: '$symbol ',
                    helperText: 'Leave blank and it is worked out from the '
                        'day wage.',
                    helperMaxLines: 2,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: Text(widget.isEdit ? 'Save changes' : 'Add worker'),
          ),
        ),
      ),
    );
  }
}
