import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../providers/ledger_providers.dart';
import '../../providers/settings_providers.dart';
import '../common/formatters.dart';

/// Add one dated transaction to any ledger account.
///
/// Every label comes from [LedgerVocabulary], so the same sheet serves worker
/// advances and supplier bills without a single `if (worker)` in the layout.
///
/// [allowedTypes] narrows the choice chips below [LedgerVocabulary.entryTypes]
/// - the customer/supplier "Payments" tab opens this with only `payment` and
/// `credit` offered, because raising a `bill` from here would mean typing one
/// flat amount with no line items, which is not how [CreateBillScreen] builds
/// one. Defaults to every type the party type allows, which is what the
/// worker ledger (advance/fine/deduction/payment) and a bare `Add entry`
/// affordance still want.
Future<void> showLedgerEntrySheet(
  BuildContext context, {
  required String partyId,
  required LedgerPartyType partyType,
  List<LedgerEntryType>? allowedTypes,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _LedgerEntrySheet(
      partyId: partyId,
      partyType: partyType,
      allowedTypes: allowedTypes,
    ),
  );
}

class _LedgerEntrySheet extends ConsumerStatefulWidget {
  const _LedgerEntrySheet({
    required this.partyId,
    required this.partyType,
    this.allowedTypes,
  });

  final String partyId;
  final LedgerPartyType partyType;
  final List<LedgerEntryType>? allowedTypes;

  @override
  ConsumerState<_LedgerEntrySheet> createState() => _LedgerEntrySheetState();
}

class _LedgerEntrySheetState extends ConsumerState<_LedgerEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late List<LedgerEntryType> _types;
  late LedgerEntryType _type;
  late LedgerDirection _direction;
  PaymentMode? _paymentMode;
  DateTime _date = dateOnly(DateTime.now());
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _types = widget.allowedTypes ?? LedgerEntryType.forParty(widget.partyType);
    _type = _types.first;
    _direction = _type.directionFor(widget.partyType);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  /// A payment mode is required exactly when [_type] is
  /// [LedgerEntryType.payment] - see [PaymentMode]'s class doc comment. An
  /// advance, fine or deduction never had one; a credit note is a paper
  /// adjustment, not cash moving, so it carries no mode either.
  bool get _needsPaymentMode => _type == LedgerEntryType.payment;

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_needsPaymentMode && _paymentMode == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(ledgerControllerProvider).addEntry(
            partyId: widget.partyId,
            partyType: widget.partyType,
            type: _type,
            amount: double.parse(_amount.text.trim()),
            date: _date,
            direction: _direction,
            note: _note.text,
            paymentMode: _needsPaymentMode ? _paymentMode : null,
          );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vocab = ref.watch(ledgerVocabularyProvider(widget.partyType));
    final symbol = ref.watch(currencySymbolProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                vocab.addEntryTitle,
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in _types)
                    ChoiceChip(
                      label: Text(
                        t == LedgerEntryType.bill ? vocab.billLabel : t.label,
                      ),
                      selected: _type == t,
                      onSelected: (_) => setState(() {
                        _type = t;
                        _direction = t.directionFor(widget.partyType);
                        if (!_needsPaymentMode) _paymentMode = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amount,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: '$symbol ',
                ),
                validator: (v) {
                  final value = double.tryParse((v ?? '').trim());
                  if (value == null) return 'Enter an amount in numbers';
                  if (value <= 0) return 'The amount must be more than zero';
                  return null;
                },
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Date'),
                subtitle: Text(Fmt.dayFull.format(_date)),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: () async {
                  final today = dateOnly(DateTime.now());
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(today.year - 3),
                    lastDate: today,
                  );
                  if (picked != null) {
                    setState(() => _date = dateOnly(picked));
                  }
                },
              ),
              const SizedBox(height: 6),
              Text(
                'Effect on the balance',
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              SegmentedButton<LedgerDirection>(
                segments: [
                  ButtonSegment(
                    value: LedgerDirection.debit,
                    label: Text(vocab.debitLabel, textAlign: TextAlign.center),
                  ),
                  ButtonSegment(
                    value: LedgerDirection.credit,
                    label: Text(vocab.creditLabel, textAlign: TextAlign.center),
                  ),
                ],
                selected: {_direction},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    setState(() => _direction = s.first),
              ),
              if (_needsPaymentMode) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<PaymentMode>(
                  initialValue: _paymentMode,
                  decoration: const InputDecoration(labelText: 'Payment mode'),
                  items: [
                    for (final mode in PaymentMode.values)
                      DropdownMenuItem(value: mode, child: Text(mode.label)),
                  ],
                  onChanged: (mode) => setState(() => _paymentMode = mode),
                  validator: (value) =>
                      value == null ? 'How did the money move?' : null,
                ),
              ],
              const SizedBox(height: 14),
              TextFormField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'What was it for?',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Entries are never edited in place. To correct a mistake, add '
                'the opposite entry so the history still adds up.',
                style:
                    text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: const Text('Save entry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
