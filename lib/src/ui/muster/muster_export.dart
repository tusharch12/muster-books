import 'dart:io';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../core/attendance_cycle.dart';
import '../../core/enums.dart';
import '../../providers/payroll_providers.dart';

/// Builds the register in the two formats owners actually send: a PDF to print
/// or forward on WhatsApp, and a CSV their accountant can open.
abstract final class MusterExport {
  static final DateFormat _dayNum = DateFormat('d');

  static String fileStem(MusterData data, String businessName) =>
      '${businessName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')}'
      '-muster-${data.cycle.key}';

  /// Rows: a header of day numbers, one line per worker, then a legend.
  static String buildCsv(MusterData data, {String businessName = 'Muster'}) {
    final days = data.days;
    final rows = <List<Object?>>[
      ['$businessName - attendance register'],
      ['Cycle', data.cycle.key, ExportFmt.range(data.cycle)],
      const [],
      [
        'Worker',
        'Code',
        'Wage type',
        for (final d in days) _dayNum.format(d),
        'Days worked',
        'OT hours',
        'Not marked',
      ],
      for (final row in data.rows)
        [
          row.worker.name,
          row.worker.code ?? '',
          row.worker.wageType.label,
          for (final d in days) _cellCode(data, row, d),
          _num(row.workedDays),
          _num(row.otHours),
          row.notMarkedDays,
        ],
      const [],
      ['Legend'],
      for (final s in AttendanceStatus.values) [s.code, s.label],
      ['--', 'Not marked (no record - never treated as absent)'],
      ['', 'Blank cell = not employed on that date'],
    ];
    return const ListToCsvConverter().convert(rows);
  }

  static Future<Uint8List> buildPdf(
    MusterData data, {
    String businessName = 'Attendance register',
  }) async {
    final doc = pw.Document(title: 'Muster roll ${data.cycle.key}');
    final days = data.days;

    pw.Widget cell(
      String text, {
      PdfColor? fill,
      bool bold = false,
      double size = 6.2,
      pw.Alignment align = pw.Alignment.center,
    }) =>
        pw.Container(
          height: 14,
          alignment: align,
          padding: const pw.EdgeInsets.symmetric(horizontal: 1.5),
          color: fill,
          child: pw.Text(
            text,
            maxLines: 1,
            style: pw.TextStyle(
              fontSize: size,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        );

    final headerFill = PdfColors.grey300;
    final offFill = PdfColors.grey200;

    final table = pw.Table(
      border: pw.TableBorder.all(width: 0.25, color: PdfColors.grey600),
      columnWidths: {
        0: const pw.FixedColumnWidth(78),
        1: const pw.FixedColumnWidth(26),
        for (var i = 0; i < days.length; i++)
          i + 2: const pw.FixedColumnWidth(15.5),
        days.length + 2: const pw.FixedColumnWidth(26),
        days.length + 3: const pw.FixedColumnWidth(22),
      },
      children: [
        pw.TableRow(
          children: [
            cell('Worker', fill: headerFill, bold: true, size: 6.6,
                align: pw.Alignment.centerLeft),
            cell('Code', fill: headerFill, bold: true),
            for (final d in days)
              cell(
                _dayNum.format(d),
                fill: data.weeklyOffKeys.contains(dateKeyOf(d)) ||
                        data.holidayKeys.contains(dateKeyOf(d))
                    ? offFill
                    : headerFill,
                bold: true,
              ),
            cell('Work', fill: headerFill, bold: true),
            cell('OT', fill: headerFill, bold: true),
          ],
        ),
        for (final row in data.rows)
          pw.TableRow(
            children: [
              cell(row.worker.name, size: 6.4, align: pw.Alignment.centerLeft),
              cell(row.worker.code ?? '-'),
              for (final d in days)
                cell(
                  _cellCode(data, row, d),
                  fill: data.weeklyOffKeys.contains(dateKeyOf(d)) ||
                          data.holidayKeys.contains(dateKeyOf(d))
                      ? offFill
                      : null,
                  bold: true,
                ),
              cell(_num(row.workedDays), bold: true),
              cell(_num(row.otHours)),
            ],
          ),
      ],
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4.landscape.copyWith(
          marginLeft: 18,
          marginRight: 18,
          marginTop: 18,
          marginBottom: 18,
        ),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              businessName,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              'Attendance register  -  ${ExportFmt.range(data.cycle)}',
              style: const pw.TextStyle(fontSize: 8.5),
            ),
            pw.SizedBox(height: 8),
            table,
            pw.SizedBox(height: 8),
            pw.Text(
              'Codes: ${AttendanceStatus.values.map((s) => '${s.code} = ${s.label}').join('   ')}',
              style: const pw.TextStyle(fontSize: 6.5),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              '-- = not marked (no record was made; this is not an absence).  '
              'Blank = not employed on that date.',
              style: const pw.TextStyle(fontSize: 6.5),
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }

  /// Writes bytes to a temporary file and hands it to the OS share sheet,
  /// which is how these end up on WhatsApp.
  static Future<void> share({
    required Uint8List bytes,
    required String filename,
    required String text,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path)],
      text: text,
      subject: text,
    );
  }

  static String _cellCode(MusterData data, MusterRow row, DateTime day) {
    if (!row.worker.isEmployedOn(day)) return '';
    return row.markOn(day)?.status.code ?? '--';
  }

  static String _num(num value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}

/// Local date formatting for exports, kept separate from the on-screen
/// formatter so changing the UI cannot silently change a document.
abstract final class ExportFmt {
  static final DateFormat _d = DateFormat('d MMM yyyy');

  static String range(AttendanceCycle cycle) =>
      '${_d.format(cycle.start)} to ${_d.format(cycle.end)}';
}
