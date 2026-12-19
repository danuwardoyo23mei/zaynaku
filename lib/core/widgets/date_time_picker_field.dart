import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/app_colors.dart';

/// Opens Material DatePicker followed by TimePicker and returns the combined local DateTime.
Future<DateTime?> pickLocalDateTime(
  BuildContext context, {
  required DateTime initialDateTime,
  DateTime? firstDate,
  DateTime? lastDate,
}) async {
  final localInitial = initialDateTime.toLocal();
  final pickedDate = await showDatePicker(
    context: context,
    initialDate: localInitial,
    firstDate: firstDate ?? DateTime(2000),
    lastDate: lastDate ?? DateTime(2100),
  );
  if (pickedDate == null || !context.mounted) return null;

  final pickedTime = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(localInitial),
  );
  if (pickedTime == null) {
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      localInitial.hour,
      localInitial.minute,
    );
  }
  return DateTime(
    pickedDate.year,
    pickedDate.month,
    pickedDate.day,
    pickedTime.hour,
    pickedTime.minute,
  );
}

/// Compact interactive row/card for selecting a timestamp (date + time) or resetting nullable anchors.
class DateTimePickerField extends StatelessWidget {
  const DateTimePickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.emptyText = 'Semua riwayat (dari awal)',
    this.helperText,
    this.allowClear = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final String emptyText;
  final String? helperText;
  final bool allowClear;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final formatted = value == null
        ? emptyText
        : DateFormat('dd MMM yyyy • HH:mm', 'id_ID').format(value!.toLocal());

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final picked = await pickLocalDateTime(
          context,
          initialDateTime: value ?? DateTime.now(),
        );
        if (picked != null) {
          onChanged(picked);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: helperText,
          helperMaxLines: 2,
          prefixIcon: const Icon(Icons.schedule_rounded, size: 18),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (allowClear && value != null)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Hapus titik acuan waktu',
                  onPressed: () => onChanged(null),
                ),
              IconButton(
                icon: const Icon(
                  Icons.edit_calendar_outlined,
                  size: 18,
                  color: AppColors.primarySage,
                ),
                tooltip: 'Pilih Tanggal & Jam',
                onPressed: () async {
                  final picked = await pickLocalDateTime(
                    context,
                    initialDateTime: value ?? DateTime.now(),
                  );
                  if (picked != null) {
                    onChanged(picked);
                  }
                },
              ),
            ],
          ),
        ),
        child: Text(
          formatted,
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: value != null ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
