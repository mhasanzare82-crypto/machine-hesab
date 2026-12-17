import 'dart:math' as math;

enum CalculationKind {
  percentageOfB,
  percentOfB,
  increaseByPercent,
  decreaseByPercent,
  liquidationDistance,
  liquidationLeverage,
}

class CalculationDefinition {
  final CalculationKind kind;
  final String title;
  final String help;
  final String resultLabel;

  const CalculationDefinition({
    required this.kind,
    required this.title,
    required this.help,
    required this.resultLabel,
  });

  static const all = <CalculationDefinition>[
    CalculationDefinition(
      kind: CalculationKind.percentageOfB,
      title: 'آ چند درصد از ب است؟',
      help: 'عدد آ را در کادر اول و عدد ب را در کادر دوم وارد کنید. نتیجه از تقسیم آ بر ب و ضرب در ۱۰۰ به دست می‌آید.',
      resultLabel: 'درصد آ از ب',
    ),
    CalculationDefinition(
      kind: CalculationKind.percentOfB,
      title: 'آ درصد از ب چقدر می‌شود؟',
      help: 'در کادر آ درصد موردنظر و در کادر ب مقدار پایه را وارد کنید. نتیجه، آ درصد از ب است.',
      resultLabel: 'مقدار محاسبه‌شده',
    ),
    CalculationDefinition(
      kind: CalculationKind.increaseByPercent,
      title: 'آ + ب درصد تغییر چقدر می‌شود؟',
      help: 'آ مقدار اولیه و ب درصد افزایش است. نتیجه مقدار آ پس از افزایش ب درصدی خواهد بود.',
      resultLabel: 'مقدار پس از افزایش',
    ),
    CalculationDefinition(
      kind: CalculationKind.decreaseByPercent,
      title: 'آ - ب درصد تغییر چقدر می‌شود؟',
      help: 'آ مقدار اولیه و ب درصد کاهش است. نتیجه مقدار آ پس از کاهش ب درصدی خواهد بود.',
      resultLabel: 'مقدار پس از کاهش',
    ),
    CalculationDefinition(
      kind: CalculationKind.liquidationDistance,
      title: 'اهرم آ چقدر تا لیکویید شدن فاصله دارد؟',
      help: 'آ اهرم پوزیشن و ب درصد مارجین نگهداری (Maintenance Margin) است. این محاسبه تخمینی برای پوزیشن ایزوله خطی است و کارمزد، فاندینگ، مارجین کراس و پلکان‌های متفاوت مارجین نگهداری را لحاظ نمی‌کند.',
      resultLabel: 'فاصله تقریبی تا لیکویید شدن',
    ),
    CalculationDefinition(
      kind: CalculationKind.liquidationLeverage,
      title: 'آ درصد تغییر با چه اهرمی لیکویید می‌شود؟',
      help: 'آ درصد حرکت قیمت و ب درصد مارجین نگهداری است. خروجی، اهرم تقریبی متناظر با این حرکت در مدل ساده پوزیشن ایزوله خطی است؛ کارمزد، فاندینگ، مارجین کراس و پلکان‌های صرافی در آن لحاظ نشده‌اند.',
      resultLabel: 'اهرم تقریبی',
    ),
  ];

  double calculate(double a, double b) {
    switch (kind) {
      case CalculationKind.percentageOfB:
        if (b == 0) throw const CalculationException('عدد ب نمی‌تواند صفر باشد.');
        return (a / b) * 100;
      case CalculationKind.percentOfB:
        return (b * a) / 100;
      case CalculationKind.increaseByPercent:
        return a * (1 + b / 100);
      case CalculationKind.decreaseByPercent:
        return a * (1 - b / 100);
      case CalculationKind.liquidationDistance:
        if (a <= 0) throw const CalculationException('اهرم باید بزرگ‌تر از صفر باشد.');
        if (b < 0 || b >= 100) throw const CalculationException('درصد مارجین نگهداری باید از صفر تا کمتر از ۱۰۰ باشد.');
        final distance = (100 / a) - b;
        if (distance <= 0) throw const CalculationException('با این اهرم و مارجین نگهداری، فاصله مثبت و معتبری به دست نمی‌آید.');
        return distance;
      case CalculationKind.liquidationLeverage:
        if (a == 0) throw const CalculationException('درصد تغییر قیمت نمی‌تواند صفر باشد.');
        if (b < 0 || b >= 100) throw const CalculationException('درصد مارجین نگهداری باید از صفر تا کمتر از ۱۰۰ باشد.');
        final denominator = a.abs() + b;
        if (denominator <= 0) throw const CalculationException('مقادیر واردشده معتبر نیستند.');
        return 100 / denominator;
    }
  }
}

class CalculationException implements Exception {
  final String message;
  const CalculationException(this.message);
  @override
  String toString() => message;
}

String normalizeDigits(String input) {
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var output = input;
  for (var i = 0; i < 10; i++) {
    output = output.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
  }
  return output.replaceAll('٫', '.').replaceAll(',', '.').trim();
}

String toPersianDigits(String input) {
  const digits = '۰۱۲۳۴۵۶۷۸۹';
  return input.replaceAllMapped(RegExp(r'[0-9]'), (m) => digits[int.parse(m[0]!)]);
}

String formatCalculationNumber(double value) {
  if (!value.isFinite) return 'نامعتبر';
  final absValue = value.abs();
  final decimals = absValue >= 1000000000 ? 2 : absValue >= 1 ? 4 : 8;
  var text = value.toStringAsFixed(decimals);
  text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  final parts = text.split('.');
  final integer = parts.first;
  final grouped = integer.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final result = parts.length > 1 ? '$grouped.${parts[1]}' : grouped;
  return toPersianDigits(result);
}
