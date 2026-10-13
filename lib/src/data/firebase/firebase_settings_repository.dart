import '../../models/business_settings.dart';
import '../../repositories/repositories.dart';
import 'firestore_codec.dart';
import 'firestore_refs.dart';
import 'resilient_snapshots.dart';

/// Firestore [SettingsRepository] over the single `settings/config` document.
///
/// A missing document resolves to `const BusinessSettings()` rather than an
/// error. Payroll policy must always have an answer - the cycle calculator
/// cannot sensibly run on "unknown divisor" - and the defaults are the ones
/// `SessionRepository.signIn` seeds anyway.
class FirebaseSettingsRepository implements SettingsRepository {
  FirebaseSettingsRepository(this._refs);

  final FirestoreRefs _refs;

  @override
  Stream<BusinessSettings> watchSettings() => _refs.settings.snapshotsResilient().map(
        (snap) => snap.exists
            ? BusinessSettings.fromMap(dataOf(snap))
            : const BusinessSettings(),
      );

  @override
  Future<BusinessSettings> getSettings() async {
    final snap = await getTolerant(_refs.settings);
    return snap.exists
        ? BusinessSettings.fromMap(dataOf(snap))
        : const BusinessSettings();
  }

  @override
  Future<void> saveSettings(BusinessSettings settings) => _refs.settings.set(
        toFirestore({...settings.toMap(), 'updatedAt': serverNow()}),
      );
}
