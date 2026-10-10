/// Which Firestore namespace this build writes to.
///
/// There is one Firestore database (the free-tier default); dev and prod
/// data are kept apart by nesting everything under `/env/{environmentId}/`
/// instead - see [FirestoreRefs]. Set at build/run time with
/// `--dart-define=ENV=prod`; a build that forgets the flag defaults to
/// `dev`, so an accidental debug run never writes into real business data.
const String environmentId = String.fromEnvironment('ENV', defaultValue: 'dev');
