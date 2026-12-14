import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/period_helper.dart';
import 'monthly_report_calculator.dart';

abstract final class MonthlyReportExporter {
  static String buildWhatsAppSummary({
    required String householdName,
    required MonthlyReportData report,
  }) {
    final periodLabel = PeriodHelper.formatPeriodLabel(report.periodMonth);
    final wf = report.waterfall;
    final buf = StringBuffer()
      ..writeln('*Laporan Keuangan $householdName — $periodLabel*')
      ..writeln('')
      ..writeln('Pemasukan Pasti (Masuk): ${MoneyFormatter.formatIdr(wf.fixedReceived)}')
      ..writeln('Pemasukan Tambahan (Masuk): ${MoneyFormatter.formatIdr(wf.variableReceived)}')
      ..writeln('Total Pemasukan: ${MoneyFormatter.formatIdr(wf.totalReceivedIncome)}')
      ..writeln('Total Pengeluaran: ${MoneyFormatter.formatIdr(wf.totalSpent)}')
      ..writeln('Sisa Dana Bersih: ${MoneyFormatter.formatSignedIdr(report.netCashflow)}')
      ..writeln('');

    if (report.unpaidBills.isEmpty) {
      buf.writeln('Tagihan Belum Ditunaikan: Nihil (Semua beres!)');
    } else {
      buf.writeln(
        'Tagihan Belum Ditunaikan (${report.unpaidBills.length} item, Total ${MoneyFormatter.formatIdr(report.totalUnpaidBillsAmount)}):',
      );
      for (final bill in report.unpaidBills) {
        final dueStr = DateFormat('dd MMM', 'id_ID').format(bill.dueAt.toLocal());
        buf.writeln(
          '- ${bill.title} ($dueStr): ${MoneyFormatter.formatIdr(bill.estimatedAmount)}',
        );
      }
    }

    buf.writeln('');
    if (report.overBudgetItems.isEmpty) {
      buf.writeln('Pengeluaran Over-Budget: Tidak ada (Disiplin terjaga!)');
    } else {
      buf.writeln('Pengeluaran Over-Budget (${report.overBudgetItems.length} pos):');
      for (final over in report.overBudgetItems) {
        buf.writeln(
          '- P${over.priority} ${over.categoryName}: lebih ${MoneyFormatter.formatIdr(over.overAmount)} (+${over.overPercent.toStringAsFixed(0)}%)',
        );
      }
    }

    return buf.toString().trim();
  }

  static Future<Uint8List> buildPdfBytes({
    required String householdName,
    required MonthlyReportData report,
  }) async {
    final doc = pw.Document();
    final periodLabel = PeriodHelper.formatPeriodLabel(report.periodMonth);
    final wf = report.waterfall;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Text(
            'Laporan Keuangan Keluarga - $householdName',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text('Periode: $periodLabel'),
          pw.Divider(height: 20),
          pw.Text(
            '1. Ringkasan Cashflow',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          _pdfRow('Pemasukan Pasti (Terealisasi)', MoneyFormatter.formatIdr(wf.fixedReceived)),
          _pdfRow('Pemasukan Tambahan (Terealisasi)', MoneyFormatter.formatIdr(wf.variableReceived)),
          _pdfRow('Total Pemasukan', MoneyFormatter.formatIdr(wf.totalReceivedIncome)),
          _pdfRow('Total Pengeluaran', MoneyFormatter.formatIdr(wf.totalSpent)),
          _pdfRow('Sisa Dana Bersih', MoneyFormatter.formatSignedIdr(report.netCashflow)),
          _pdfRow(
            'Estimasi Pemasukan Belum Masuk',
            MoneyFormatter.formatIdr(wf.totalEstimatedPending),
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            '2. Realisasi Per Tingkatan Prioritas',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          _pdfRow(
            'Prioritas 1 (Wajib)',
            '${MoneyFormatter.formatIdr(wf.p1.spent)} / ${MoneyFormatter.formatIdr(wf.p1.budgetLimit)}',
          ),
          _pdfRow(
            'Prioritas 2 (Penting)',
            '${MoneyFormatter.formatIdr(wf.p2.spent)} / ${MoneyFormatter.formatIdr(wf.p2.budgetLimit)}',
          ),
          _pdfRow(
            'Prioritas 3 (Fleksibel)',
            '${MoneyFormatter.formatIdr(wf.p3.spent)} / ${MoneyFormatter.formatIdr(wf.p3.budgetLimit)}',
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            '3. Tagihan Belum Ditunaikan (${report.unpaidBills.length})',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (report.unpaidBills.isEmpty)
            pw.Text('Semua tagihan periode ini sudah ditunaikan.')
          else ...[
            for (final bill in report.unpaidBills)
              _pdfRow(
                '${bill.title} (${DateFormat('dd MMM yyyy').format(bill.dueAt.toLocal())})',
                MoneyFormatter.formatIdr(bill.estimatedAmount),
              ),
            _pdfRow(
              'Total Kewajiban Tertunda',
              MoneyFormatter.formatIdr(report.totalUnpaidBillsAmount),
            ),
          ],
          pw.SizedBox(height: 16),
          pw.Text(
            '4. Pengeluaran Over-Budget (${report.overBudgetItems.length})',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (report.overBudgetItems.isEmpty)
            pw.Text('Tidak ada pengeluaran yang melewati anggaran bulan ini.')
          else
            for (final over in report.overBudgetItems)
              _pdfRow(
                'P${over.priority} - ${over.categoryName}',
                'Lebih ${MoneyFormatter.formatIdr(over.overAmount)} (+${over.overPercent.toStringAsFixed(0)}%)',
              ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _pdfRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label),
          pw.Text(value, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }
}
