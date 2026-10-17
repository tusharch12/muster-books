import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/discount.dart';
import '../../core/enums.dart';
import '../../models/bill.dart';

/// Builds a printable PDF of one [Bill] - a read-only export of exactly what
/// `BillDetailScreen` already shows on screen: who it is, what was billed,
/// and the full subtotal -> discount -> GST -> total breakdown behind the
/// total, not just the bare figure.
///
/// Unlike the WhatsApp send button on that same screen, printing carries no
/// ledger-changing semantics and is never blocked for a voided bill - a
/// printed voided bill just says so plainly, the same way the screen's own
/// void banner does, rather than refusing to print at all.
///
/// Its own money/percent formatting, deliberately not `Fmt` from
/// `ui/common/formatters.dart` - the same reasoning `MusterExport`/`ExportFmt`
/// already follow in `ui/muster/muster_export.dart`: a printed document
/// should not silently change shape just because the on-screen formatter
/// changes shape for some unrelated UI reason.
abstract final class BillExport {
  static final DateFormat _day = DateFormat('d MMM yyyy');

  /// The same IBM Plex Sans already bundled as a Flutter asset for the
  /// app's own UI (see pubspec.yaml's `fonts:` section) - reused here rather
  /// than the `pdf` package's built-in Helvetica, which has no glyph for
  /// `₹` and silently drops it. Loaded once and cached: every bill printed
  /// in a session reuses the same two `pw.Font`s rather than re-reading the
  /// asset bundle per bill.
  static pw.Font? _regular;
  static pw.Font? _bold;

  static Future<void> _ensureFonts() async {
    if (_regular != null && _bold != null) return;
    final regularData = await rootBundle.load(
      'assets/fonts/IBMPlexSans-Regular.ttf',
    );
    final boldData = await rootBundle.load('assets/fonts/IBMPlexSans-Bold.ttf');
    _regular = pw.Font.ttf(regularData);
    _bold = pw.Font.ttf(boldData);
  }

  static Future<Uint8List> buildPdf(
    Bill bill, {
    required String businessName,
    String symbol = '₹',
    String? billedToName,
  }) async {
    await _ensureFonts();
    final doc = pw.Document(
      title: 'Bill #${bill.billNumber}',
      theme: pw.ThemeData.withFont(base: _regular!, bold: _bold!),
    );

    pw.Widget sectionGap() => pw.SizedBox(height: 10);

    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey300),
        children: [
          _cell('Description', bold: true, align: pw.Alignment.centerLeft),
          _cell('Qty x rate', bold: true),
          _cell('Discount', bold: true),
          _cell('Amount', bold: true),
        ],
      ),
      for (final line in bill.lineItems)
        pw.TableRow(
          children: [
            _cell(line.description, align: pw.Alignment.centerLeft),
            _cell('${_num(line.quantity)} x ${_money(line.rate, symbol)}'),
            _cell(
              line.discount == null
                  ? '-'
                  : '${_discountLabel(line.discount!, symbol)} '
                        '(-${_money(line.grossAmount - line.netAmount, symbol)})',
            ),
            _cell(_money(line.netAmount, symbol)),
          ],
        ),
    ];

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              businessName,
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Bill #${bill.billNumber}  -  ${_day.format(bill.date)}',
              style: const pw.TextStyle(fontSize: 11),
            ),
            if (billedToName != null && billedToName.isNotEmpty)
              pw.Text(
                'Billed to: $billedToName',
                style: const pw.TextStyle(fontSize: 11),
              ),
            if (bill.externalReference != null &&
                bill.externalReference!.isNotEmpty)
              pw.Text(
                "Supplier's bill number: ${bill.externalReference}",
                style: const pw.TextStyle(fontSize: 10),
              ),
            if (bill.gstin != null)
              pw.Text(
                'GSTIN: ${bill.gstin}',
                style: const pw.TextStyle(fontSize: 10),
              ),
            if (bill.isVoided) ...[
              sectionGap(),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: PdfColors.red100,
                  border: pw.Border.all(color: PdfColors.red300),
                ),
                child: pw.Text(
                  'VOIDED by ${bill.voidedBy ?? 'an admin'}'
                  '${bill.voidedAt == null ? '' : ' on ${_day.format(bill.voidedAt!)}'}'
                  ' - ${bill.voidReason ?? 'no reason recorded'}',
                  style: pw.TextStyle(fontSize: 10, color: PdfColors.red900),
                ),
              ),
            ],
            sectionGap(),
            pw.Table(
              border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey600),
              columnWidths: const {
                0: pw.FlexColumnWidth(2.4),
                1: pw.FlexColumnWidth(1.6),
                2: pw.FlexColumnWidth(1.6),
                3: pw.FlexColumnWidth(1.2),
              },
              children: rows,
            ),
            sectionGap(),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.SizedBox(
                width: 220,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    _totalRow(
                      'Item subtotal',
                      _money(bill.itemSubtotal, symbol),
                    ),
                    if (bill.discount != null)
                      _totalRow(
                        'Bill discount (${_discountLabel(bill.discount!, symbol)})',
                        '- ${_money(bill.discount!.amountOff(bill.itemSubtotal), symbol)}',
                      ),
                    if (bill.gstPercent != null)
                      _totalRow(
                        'GST (${_num(bill.gstPercent!)}%)',
                        '+ ${_money(bill.taxAmount, symbol)}',
                      ),
                    pw.Divider(),
                    _totalRow('Total', _money(bill.total, symbol), bold: true),
                  ],
                ),
              ),
            ),
            if (bill.note != null && bill.note!.isNotEmpty) ...[
              sectionGap(),
              pw.Text(
                'Note: ${bill.note}',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ],
          ],
        ),
      ),
    );

    return doc.save();
  }

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    pw.Alignment align = pw.Alignment.center,
  }) => pw.Container(
    padding: const pw.EdgeInsets.all(5),
    alignment: align,
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 9,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      ),
    ),
  );

  static pw.Widget _totalRow(String label, String value, {bool bold = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                label,
                style: pw.TextStyle(
                  fontSize: bold ? 12 : 10,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            ),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: bold ? 12 : 10,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ],
        ),
      );

  /// `-500` for a flat discount, `-5%` for a percentage one - mirrors
  /// `bill_detail_screen.dart`'s own `_discountLabel` so the printed figure
  /// reads the same short-form way the screen does.
  static String _discountLabel(Discount discount, String symbol) =>
      switch (discount.type) {
        DiscountType.flat => _money(discount.value, symbol),
        DiscountType.percent => '${_num(discount.value)}%',
      };

  /// Indian grouping, no paise - same convention as `Fmt.money`, kept as a
  /// separate literal copy rather than a shared import; see the class doc
  /// comment.
  static String _money(num value, String symbol) => NumberFormat.currency(
    locale: 'en_IN',
    symbol: symbol,
    decimalDigits: 0,
  ).format(value);

  /// `18` for a whole number, `18.5` for a fractional one - no trailing zero.
  static String _num(num value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}
