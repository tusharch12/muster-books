import 'package:flutter_app/src/messaging/message_formatting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MsgFmt.dateRange', () {
    test('same month collapses to one month name', () {
      expect(
        MsgFmt.dateRange(DateTime(2026, 10, 1), DateTime(2026, 10, 17)),
        '1–17 Oct',
      );
    });

    test('crossing a month boundary names both months', () {
      expect(
        MsgFmt.dateRange(DateTime(2026, 9, 26), DateTime(2026, 10, 17)),
        '26 Sep – 17 Oct',
      );
    });

    test('crossing a year boundary names both years', () {
      expect(
        MsgFmt.dateRange(DateTime(2026, 12, 26), DateTime(2027, 1, 17)),
        '26 Dec 2026 – 17 Jan 2027',
      );
    });

    test('a single-day range (same start and end)', () {
      expect(
        MsgFmt.dateRange(DateTime(2026, 10, 17), DateTime(2026, 10, 17)),
        '17–17 Oct',
      );
    });
  });

  group('MsgFmt.money / moneyExact', () {
    test('money never shows paise, even if asked to format a fraction', () {
      expect(MsgFmt.money(8400), '₹8,400');
      expect(MsgFmt.money(323.08), '₹323');
    });

    test('moneyExact shows paise only when they are non-zero', () {
      expect(MsgFmt.moneyExact(300), '₹300');
      expect(MsgFmt.moneyExact(300.00), '₹300');
      expect(MsgFmt.moneyExact(323.08), '₹323.08');
    });
  });

  group('MsgFmt.percent', () {
    test('a whole rate has no decimal point', () {
      expect(MsgFmt.percent(18), '18');
      expect(MsgFmt.percent(5), '5');
    });

    test('a fractional rate keeps one decimal', () {
      expect(MsgFmt.percent(18.5), '18.5');
    });
  });
}
