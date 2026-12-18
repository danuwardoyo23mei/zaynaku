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
      ..writeln('Total Saldo Kantong Dana: ${MoneyFormatter.formatIdr(wf.totalFundingBalance)}')
      ..writeln('Pemasukan Pasti (Masuk): ${MoneyFormatter.formatIdr(wf.fixedReceived)}')
      ..writeln('Pemasukan Tambahan (Masuk): ${MoneyFormatter.formatIdr(wf.variableReceived)}')
      ..writeln('Total Pemasukan Bulan Ini: ${MoneyFormatter.formatIdr(wf.totalReceivedIncome)}')
      ..writeln('Pengeluaran & Tabungan Bulan Ini: ${MoneyFormatter.formatIdr(wf.totalOutflow)}')
      ..writeln('Total Saldo Tersedia: ${MoneyFormatter.formatIdr(report.availableCashBeforeBills)}')
      ..writeln('Tagihan Belum Tertunaikan: ${MoneyFormatter.formatIdr(report.totalUnpaidBillsAmount)}')
      ..writeln('Uang Bersih (Setelah Kewajiban): ${MoneyFormatter.formatSignedIdr(report.safeBalanceAfterUnpaidBills)}')
      ..writeln('Cadangan Sisa Anggaran Bulanan: ${MoneyFormatter.formatIdr(report.remainingBudgetCommitment)}')
      ..writeln('*Uang Bebas (Siap Alokasi): ${MoneyFormatter.formatSignedIdr(report.freeCash)}*')
      ..writeln('')
      ..writeln('Rencana Anggaran Bulanan:')
      ..writeln('- P1 (Wajib): ${MoneyFormatter.formatIdr(wf.p1.budgetLimit)}')
      ..writeln('- P2 (Penting): ${MoneyFormatter.formatIdr(wf.p2.budgetLimit)}')
      ..writeln('- P3 (Fleksibel): ${MoneyFormatter.formatIdr(wf.p3.budgetLimit)}')
      ..writeln('- Total Semua Anggaran: ${MoneyFormatter.formatIdr(wf.totalBudgeted)}')
      ..writeln('- Proyeksi Sisa Rencana Arus Kas: ${MoneyFormatter.formatSignedIdr(report.plannedCashflowSurplus)}')
      ..writeln('');

    if (report.savingFunds.isNotEmpty) {
      buf.writeln('Monitor Dana Tabungan & Tujuan:');
      for (final sf in report.savingFunds) {
        buf.writeln(
          '- ${sf.category.name}: Terkumpul ${MoneyFormatter.formatIdr(sf.totalCollected)}, Terpakai ${MoneyFormatter.formatIdr(sf.totalSpent)}, Sisa ${MoneyFormatter.formatIdr(sf.availableBalance)}',
        );
      }
      buf.writeln('');
    }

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
            '1. Arus Kas & Uang Bebas',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          _pdfRow('Total Saldo Kantong Dana', MoneyFormatter.formatIdr(wf.totalFundingBalance)),
          _pdfRow('Pemasukan Pasti (Terealisasi)', MoneyFormatter.formatIdr(wf.fixedReceived)),
          _pdfRow('Pemasukan Tambahan (Terealisasi)', MoneyFormatter.formatIdr(wf.variableReceived)),
          _pdfRow('Total Pemasukan Bulan Ini', MoneyFormatter.formatIdr(wf.totalReceivedIncome)),
          _pdfRow('Pengeluaran & Tabungan Bulan Ini', MoneyFormatter.formatIdr(wf.totalOutflow)),
          _pdfRow('Total Saldo Tersedia', MoneyFormatter.formatIdr(report.availableCashBeforeBills)),
          _pdfRow('Tagihan Belum Tertunaikan', MoneyFormatter.formatIdr(report.totalUnpaidBillsAmount)),
          _pdfRow('Uang Bersih (Setelah Kewajiban)', MoneyFormatter.formatSignedIdr(report.safeBalanceAfterUnpaidBills)),
          _pdfRow('Cadangan Sisa Anggaran Bulanan', MoneyFormatter.formatIdr(report.remainingBudgetCommitment)),
          _pdfRow('Uang Bebas (Siap Alokasi)', MoneyFormatter.formatSignedIdr(report.freeCash)),
          _pdfRow('Proyeksi Sisa Rencana Arus Kas', MoneyFormatter.formatSignedIdr(report.plannedCashflowSurplus)),
          _pdfRow(
            'Estimasi Pemasukan Belum Masuk',
            MoneyFormatter.formatIdr(wf.totalEstimatedPending),
          ),
          if (report.savingFunds.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              '2. Monitor Dana Tabungan & Tujuan',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            for (final sf in report.savingFunds)
              _pdfRow(
                sf.category.name,
                'Terkumpul ${MoneyFormatter.formatIdr(sf.totalCollected)} | Terpakai ${MoneyFormatter.formatIdr(sf.totalSpent)} | Sisa ${MoneyFormatter.formatIdr(sf.availableBalance)}',
              ),
          ],
          pw.SizedBox(height: 16),
          pw.Text(
            '3. Realisasi Per Tingkatan Prioritas',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          _pdfRow(
            'Prioritas 1 (Wajib)',
            '${MoneyFormatter.formatIdr(wf.p1.totalRealized)} / ${MoneyFormatter.formatIdr(wf.p1.budgetLimit)}',
          ),
          _pdfRow(
            'Prioritas 2 (Penting)',
            '${MoneyFormatter.formatIdr(wf.p2.totalRealized)} / ${MoneyFormatter.formatIdr(wf.p2.budgetLimit)}',
          ),
          _pdfRow(
            'Prioritas 3 (Fleksibel)',
            '${MoneyFormatter.formatIdr(wf.p3.totalRealized)} / ${MoneyFormatter.formatIdr(wf.p3.budgetLimit)}',
          ),
          _pdfRow(
            'Total Semua Anggaran',
            '${MoneyFormatter.formatIdr(wf.totalOutflow)} / ${MoneyFormatter.formatIdr(wf.totalBudgeted)}',
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            '4. Tagihan Belum Ditunaikan (${report.unpaidBills.length})',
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
            '5. Pengeluaran Over-Budget (${report.overBudgetItems.length})',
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
