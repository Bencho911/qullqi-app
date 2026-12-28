import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:inti/core/format/dates.dart';
import 'package:inti/core/theme/app_theme.dart';
import 'package:inti/core/theme/app_tokens.dart';
import 'package:inti/core/theme/app_typography.dart';
import 'package:inti/core/widgets/app_button.dart';
import 'package:inti/core/widgets/double_tap.dart';
import 'package:inti/core/widgets/sheets.dart';

/// Elige una fecha con el selector de cada sistema: el calendario de Android
/// o las ruedas de iOS. Devuelve `null` si se cierra sin elegir.
Future<DateTime?> pickDate(
  BuildContext context, {
  required String title,
  required DateTime initial,
  required DateTime first,
  required DateTime last,
}) {
  // El selector exige que la fecha de partida esté dentro del rango.
  final from = initial.isBefore(first)
      ? first
      : initial.isAfter(last)
      ? last
      : initial;
  if (!context.isApple) {
    // En un teléfono angosto y con letra grande los días no caben en su casilla
    // y se leen a medias: ahí la fecha se escribe.
    final width = MediaQuery.sizeOf(context).width;
    final letter = MediaQuery.textScalerOf(context).scale(10) / 10;
    final cramped = letter >= 1.5 && width < 380;
    return withoutDoubleTap(
      context,
      () => showDatePicker(
        context: context,
        initialEntryMode: cramped
            ? DatePickerEntryMode.inputOnly
            : DatePickerEntryMode.calendar,
        initialDate: from,
        firstDate: first,
        lastDate: last,
        calendarDelegate: width / letter < 360
            ? const _ShortMonths()
            : const GregorianCalendarDelegate(),
        helpText: title,
        confirmText: 'Elegir fecha',
        cancelText: 'Cerrar',
      ),
    );
  }
  var picked = from;
  return showAppSheet<DateTime>(
    context,
    title: title,
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 216,
          // Las ruedas son del sistema; la letra, la de Inti.
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: Theme.of(context).brightness,
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: AppTypography.heading.copyWith(
                  color: context.colors.ink,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: from,
              minimumDate: first,
              maximumDate: last,
              onDateTimeChanged: (d) => picked = d,
            ),
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Padding(
          padding: AppSpace.side,
          child: AppButton(
            label: 'Elegir fecha',
            onPressed: () => Navigator.of(context).pop(picked),
          ),
        ),
      ],
    ),
  );
}

/// El mes corto ("dic 2026"): en un teléfono angosto o con letra grande,
/// "diciembre de 2026" no cabe entre las flechas y se perdía el año.
class _ShortMonths extends GregorianCalendarDelegate {
  const _ShortMonths();

  @override
  String formatMonthYear(DateTime date, MaterialLocalizations localizations) =>
      '${Dates.month(date).substring(0, 3)} ${date.year}';
}
