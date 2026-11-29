class CalculatorDigitDisplay {
  static bool usePersianDigits = false;

  static String format(String value, [bool? persian]) {
    final usePersian = persian ?? usePersianDigits;
    const english = '0123456789';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
    final output = StringBuffer();

    for (final rune in value.runes) {
      final character = String.fromCharCode(rune);
      final englishIndex = english.indexOf(character);
      final persianIndex = persianDigits.indexOf(character);

      if (usePersian && englishIndex >= 0) {
        output.write(persianDigits[englishIndex]);
      } else if (!usePersian && persianIndex >= 0) {
        output.write(english[persianIndex]);
      } else {
        output.write(character);
      }
    }

    return output.toString();
  }
}
