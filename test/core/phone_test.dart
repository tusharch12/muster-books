import 'package:flutter_app/src/core/phone.dart';
import 'package:flutter_test/flutter_test.dart';

/// `toWhatsAppNumber` is the one place "is this phone number usable" gets
/// decided for all three call sites (`Worker.phone`, `LedgerParty.phone`,
/// `Bill.customerPhone`) - see `docs/messaging-requirements.md` §4.
void main() {
  group('a clean 10-digit number', () {
    test('gets the country code prefixed, no plus, no spaces', () {
      expect(toWhatsAppNumber('9811012345'), '919811012345');
    });

    test('accepts punctuation around the digits', () {
      expect(toWhatsAppNumber('98110 12345'), '919811012345');
      expect(toWhatsAppNumber('98110-12345'), '919811012345');
      expect(toWhatsAppNumber('(98110) 12345'), '919811012345');
    });

    test('a different country code can be supplied', () {
      expect(
        toWhatsAppNumber('9811012345', countryCode: '1'),
        '19811012345',
      );
    });
  });

  group('malformed is treated identically to missing', () {
    test('null returns null', () {
      expect(toWhatsAppNumber(null), isNull);
    });

    test('empty string returns null', () {
      expect(toWhatsAppNumber(''), isNull);
    });

    test('too short returns null', () {
      expect(toWhatsAppNumber('98110123'), isNull);
    });

    test('too long returns null (e.g. already has a country code baked in)', () {
      expect(toWhatsAppNumber('919811012345'), isNull);
    });

    test('digits-only input that is not exactly 10 after stripping punctuation '
        'still returns null', () {
      expect(toWhatsAppNumber('+91-9811012345'), isNull);
    });

    test('non-numeric junk returns null', () {
      expect(toWhatsAppNumber('not a number'), isNull);
    });
  });
}
