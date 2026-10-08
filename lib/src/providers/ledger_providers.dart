import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/attendance_cycle.dart';
import '../core/enums.dart';
import '../models/ledger.dart';
import 'repository_providers.dart';

final ledgerPartiesProvider =
    StreamProvider.family<List<LedgerParty>, LedgerPartyType>(
  (ref, type) => ref.watch(ledgerRepositoryProvider).watchParties(type),
);

/// A party by id, whichever type it is. Lets the ledger screen be opened from
/// a deep link with nothing but an id.
final ledgerPartyProvider = Provider.family<LedgerParty?, String>((ref, id) {
  for (final type in LedgerPartyType.values) {
    final list = ref.watch(ledgerPartiesProvider(type)).valueOrNull;
    final hit = list?.firstWhereOrNull((p) => p.id == id);
    if (hit != null) return hit;
  }
  return null;
});

final ledgerEntriesProvider =
    StreamProvider.family<List<LedgerEntry>, String>(
  (ref, partyId) => ref.watch(ledgerRepositoryProvider).watchEntries(partyId),
);

/// One line of the running statement.
@immutable
class StatementLine {
  const StatementLine({required this.entry, required this.balanceAfter});

  final LedgerEntry entry;
  final double balanceAfter;
}

@immutable
class Statement {
  const Statement({
    required this.lines,
    required this.closingBalance,
    required this.totalDebits,
    required this.totalCredits,
  });

  final List<StatementLine> lines;
  final double closingBalance;
  final double totalDebits;
  final double totalCredits;

  bool get isEmpty => lines.isEmpty;
}

/// Entries oldest-first with a running balance down the side - the shape of a
/// paper ledger, which is what the owner is used to checking against.
final statementProvider = Provider.family<Statement, String>((ref, partyId) {
  final entries = ref.watch(ledgerEntriesProvider(partyId)).valueOrNull ??
      const <LedgerEntry>[];
  final sorted = [...entries]..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });

  var running = 0.0;
  var debits = 0.0;
  var credits = 0.0;
  final lines = <StatementLine>[];
  for (final e in sorted) {
    running += e.signedAmount;
    if (e.direction == LedgerDirection.debit) {
      debits += e.amount;
    } else {
      credits += e.amount;
    }
    lines.add(StatementLine(entry: e, balanceAfter: running));
  }

  return Statement(
    lines: lines,
    closingBalance: running,
    totalDebits: debits,
    totalCredits: credits,
  );
});

final ledgerControllerProvider = Provider<LedgerController>(
  (ref) => LedgerController(ref),
);

class LedgerController {
  const LedgerController(this._ref);

  final Ref _ref;

  /// [partyType] is required because direction is not a property of the
  /// entry type alone - paying a worker and paying a supplier move the
  /// balance opposite ways. See [LedgerEntryType.directionFor].
  Future<void> addEntry({
    required String partyId,
    required LedgerPartyType partyType,
    required LedgerEntryType type,
    required double amount,
    required DateTime date,
    LedgerDirection? direction,
    String? note,
  }) =>
      _ref.read(ledgerRepositoryProvider).addEntry(
            LedgerEntry(
              id: '',
              partyId: partyId,
              type: type,
              amount: amount,
              direction: direction ?? type.directionFor(partyType),
              date: dateOnly(date),
              note: note?.trim().isEmpty == true ? null : note?.trim(),
            ),
          );

  Future<void> deleteEntry(String partyId, String entryId) =>
      _ref.read(ledgerRepositoryProvider).deleteEntry(partyId, entryId);

  Future<String> addSupplier(String name) =>
      _ref.read(ledgerRepositoryProvider).addParty(
            LedgerParty(
              id: '',
              partyType: LedgerPartyType.supplier,
              name: name.trim(),
              updatedAt: DateTime.now(),
            ),
          );
}

/// Every piece of party-type-specific wording in one place.
///
/// The ledger screen reads only from here, so turning it into the supplier
/// accounts screen is a change of [LedgerPartyType] and nothing else.
@immutable
class LedgerVocabulary {
  const LedgerVocabulary(this.partyType);

  final LedgerPartyType partyType;

  bool get isWorker => partyType == LedgerPartyType.worker;

  String get partyNoun => isWorker ? 'worker' : 'supplier';

  String get partyNounCapital => isWorker ? 'Worker' : 'Supplier';

  String get listTitle => isWorker ? 'Worker ledger' : 'Supplier accounts';

  String get accountsTitle => isWorker ? 'Worker accounts' : 'Supplier accounts';

  String get emptyTitle =>
      isWorker ? 'No worker accounts yet' : 'No suppliers yet';

  String get emptyMessage => isWorker
      ? 'Add a worker and their advance account appears here automatically.'
      : 'Add a supplier to start recording bills and payments.';

  String get entriesEmptyTitle => 'Nothing recorded yet';

  String get entriesEmptyMessage => isWorker
      ? 'Advances, fines and payments you record will show here with a running balance.'
      : 'Bills and payments you record will show here with a running balance.';

  /// The sign convention is the same for both; only the sentence changes.
  String balanceLabel(double balance) {
    if (balance.abs() < 0.5) return 'Account settled';
    if (isWorker) {
      return balance > 0 ? 'Taken from you' : 'You owe this worker';
    }
    return balance > 0 ? 'Paid in advance' : 'You owe this supplier';
  }

  String get addEntryTitle => isWorker ? 'Add entry' : 'Add bill or payment';

  String get debitLabel => isWorker ? 'Increases what they owe' : 'Reduces what you owe';

  String get creditLabel => isWorker ? 'Reduces what they owe' : 'Increases what you owe';

  List<LedgerEntryType> get entryTypes => LedgerEntryType.forParty(partyType);
}

final ledgerVocabularyProvider =
    Provider.family<LedgerVocabulary, LedgerPartyType>(
  (ref, type) => LedgerVocabulary(type),
);
