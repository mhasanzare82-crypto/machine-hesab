import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'formulas_page.dart';
import 'custom_buttons_page.dart';
import 'add_button_page.dart';
import 'color_settings_page.dart';
import 'calculation_home_page.dart';
import 'digit_utils.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await CalculatorColors.load();
  runApp(const AdvancedCalculatorApp());
}

class SavedCalculation {
  final String name;
  final String expression;
  final String result;
  final String rawResult;
  final DateTime dateTime;

  SavedCalculation({
    required this.name,
    required this.expression,
    required this.result,
    required this.dateTime,
    String? rawResult,
  }) : rawResult = rawResult ?? result;

  Map<String, dynamic> toJson() => {
        'name': name,
        'expression': expression,
        'result': result,
        'rawResult': rawResult,
        'dateTime': dateTime.toIso8601String(),
      };

  factory SavedCalculation.fromJson(Map<String, dynamic> json) {
    return SavedCalculation(
      name: (json['name'] ?? 'محاسبه').toString(),
      expression: (json['expression'] ?? '').toString(),
      result: (json['result'] ?? '0').toString(),
      rawResult: (json['rawResult'] ?? json['result'] ?? '0').toString(),
      dateTime: DateTime.tryParse((json['dateTime'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class AdvancedCalculatorApp extends StatelessWidget {
  const AdvancedCalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ماشین حساب',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: CalculatorColors.get('background'),
        useMaterial3: true,
        appBarTheme: AppBarTheme(
          backgroundColor: CalculatorColors.get('appBar'),
          foregroundColor: Colors.white,
        ),
      ),
      routes: {
        '/add-button': (_) => const AddButtonPage(),
        '/formulas': (_) => const FormulasPage(),
        '/colors': (_) => const ColorSettingsPage(),
        '/legacy-calculator': (_) => const CalculatorPage(),
      },
      home: const CalculationHomePage(),
    );
  }
}

class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key});

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> with TickerProviderStateMixin {
  int _selectedTabIndex = 0;

  String display = '0';
  String expression = '';

  double? firstNumber;
  double? exactCurrentValue;
  String? operation;
  bool startNewNumber = true;
  bool _currentOperandIsPercent = false;
  bool _resultJustCalculated = false;

  int decimalPlaces = 2;
  bool usePersianDigits = false;
  int historyIndex = -1;

  final List<SavedCalculation> history = [];
  final List<SavedCalculation> saved = [];

  Map<String, String> slots = {
    'b': '',
    'c': '',
    'd': '',
    'e': '',
    'x': '',
    'y': '',
    'z': '',
    'a': '',
  };

  Map<String, String> slotNames = {
    'b': 'B',
    'c': 'C',
    'd': 'D',
    'e': 'E',
    'x': 'X',
    'y': 'Y',
    'z': 'Z',
    'a': 'آ',
  };

  // ==========================================
  // تنظیمات اندازه نمایشگر و دکمه‌ها
  // ==========================================

  double displayHeightFactor = 0.27;
  double resultFontSize = 42;
  double buttonSpacing = 2;
  double buttonFontSize = 22;
  bool showRecentCalculations = true;
  bool buttonVibrationEnabled = true;
  String selectedNumberFont = 'RobotoMono';

  late final AnimationController _resultTransitionController;
  late final Animation<double> _expressionFade;
  late final Animation<Offset> _expressionSlide;
  late final Animation<double> _resultFade;
  bool _isResultTransitioning = false;

  @override
  void initState() {
    super.initState();
    _resultTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _expressionFade = CurvedAnimation(
      parent: _resultTransitionController,
      curve: Curves.easeOut,
    );
    _expressionSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(0, -0.9),
    ).animate(CurvedAnimation(
      parent: _resultTransitionController,
      curve: Curves.easeInCubic,
    ));
    _resultFade = CurvedAnimation(
      parent: _resultTransitionController,
      curve: Curves.easeOut,
    );
    _loadSlots();
    _loadDisplaySettings();
    _loadCalculatorData();
  }

  @override
  void dispose() {
    _resultTransitionController.dispose();
    super.dispose();
  }

  // ==========================================
  // بارگذاری تنظیمات اندازه از حافظه
  // ==========================================

  Future<void> _loadDisplaySettings() async {
    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    setState(() {
      displayHeightFactor = prefs.getDouble('displayHeightFactor') ?? 0.27;

      resultFontSize = prefs.getDouble('resultFontSize') ?? 42;

      buttonSpacing = prefs.getDouble('buttonSpacing') ?? 2;

      buttonFontSize = prefs.getDouble('buttonFontSize') ?? 22;
      showRecentCalculations =
          prefs.getBool('showRecentCalculations') ?? true;
      buttonVibrationEnabled =
          prefs.getBool('buttonVibrationEnabled') ?? true;
      selectedNumberFont = prefs.getString('calculator_number_font') ?? 'RobotoMono';
    });
  }

  // ==========================================
  // ذخیره و بازیابی تنظیمات اعشار و محاسبات
  // ==========================================

  static const String _decimalPlacesKey = 'calculator_decimal_places';
  static const String _historyKey = 'calculator_history_v2';
  static const String _savedCalculationsKey = 'calculator_saved_v2';

  Future<void> _loadCalculatorData() async {
    final prefs = await SharedPreferences.getInstance();

    List<SavedCalculation> readList(String key) {
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return [];
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded
            .map((item) => SavedCalculation.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ))
            .toList();
      } catch (_) {
        return [];
      }
    }

    if (!mounted) return;
    setState(() {
      decimalPlaces = (prefs.getInt(_decimalPlacesKey) ?? 2).clamp(0, 10).toInt();
      usePersianDigits = prefs.getBool('calculator_use_persian_digits') ?? false;
      CalculatorDigitDisplay.usePersianDigits = usePersianDigits;
      history
        ..clear()
        ..addAll(readList(_historyKey));
      saved
        ..clear()
        ..addAll(readList(_savedCalculationsKey));
      historyIndex = -1;
    });
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _historyKey,
      jsonEncode(history.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> _saveSavedCalculations() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _savedCalculationsKey,
      jsonEncode(saved.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> _saveDecimalPlaces() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_decimalPlacesKey, decimalPlaces);
  }

  // ==========================================
  // ذخیره تنظیمات اندازه در حافظه
  // ==========================================

  Future<void> _saveDisplaySettings() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setDouble(
      'displayHeightFactor',
      displayHeightFactor,
    );

    await prefs.setDouble(
      'resultFontSize',
      resultFontSize,
    );

    await prefs.setDouble(
      'buttonSpacing',
      buttonSpacing,
    );

    await prefs.setDouble(
      'buttonFontSize',
      buttonFontSize,
    );

    await prefs.setBool(
      'showRecentCalculations',
      showRecentCalculations,
    );

    await prefs.setBool(
      'buttonVibrationEnabled',
      buttonVibrationEnabled,
    );
  }

  // ==========================================
  // صفحه تنظیمات اندازه نمایشگر و دکمه‌ها
  // ==========================================

  Future<void> openLayoutSettings() async {
    double tempDisplayHeight = displayHeightFactor;
    double tempResultFontSize = resultFontSize;
    double tempButtonSpacing = buttonSpacing;
    double tempButtonFontSize = buttonFontSize;
    bool tempShowRecentCalculations = showRecentCalculations;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Widget buildSlider({
              required String title,
              required String valueText,
              required double value,
              required double min,
              required double max,
              required int divisions,
              required ValueChanged<double> onChanged,
            }) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        valueText,
                        style: const TextStyle(
                          color: Colors.amber,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: value.clamp(min, max).toDouble(),
                    min: min,
                    max: max,
                    divisions: divisions,
                    onChanged: onChanged,
                  ),
                  const SizedBox(height: 8),
                ],
              );
            }

            return AlertDialog(
              title: const Text(
                'تنظیم اندازه نمایشگر و دکمه‌ها',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17),
              ),
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      buildSlider(
                        title: 'ارتفاع نمایشگر',
                        valueText: '${(tempDisplayHeight * 100).round()}٪',
                        value: tempDisplayHeight,
                        min: 0.18,
                        max: 0.38,
                        divisions: 20,
                        onChanged: (value) {
                          setDialogState(() {
                            tempDisplayHeight = value;
                          });
                        },
                      ),
                      buildSlider(
                        title: 'اندازه عدد نتیجه',
                        valueText: '${tempResultFontSize.round()}',
                        value: tempResultFontSize,
                        min: 28,
                        max: 60,
                        divisions: 32,
                        onChanged: (value) {
                          setDialogState(() {
                            tempResultFontSize = value;
                          });
                        },
                      ),
                      buildSlider(
                        title: 'فاصله بین دکمه‌ها',
                        valueText: tempButtonSpacing.toStringAsFixed(1),
                        value: tempButtonSpacing,
                        min: 0,
                        max: 6,
                        divisions: 12,
                        onChanged: (value) {
                          setDialogState(() {
                            tempButtonSpacing = value;
                          });
                        },
                      ),
                      buildSlider(
                        title: 'اندازه نوشته دکمه‌ها',
                        valueText: '${tempButtonFontSize.round()}',
                        value: tempButtonFontSize,
                        min: 14,
                        max: 30,
                        divisions: 16,
                        onChanged: (value) {
                          setDialogState(() {
                            tempButtonFontSize = value;
                          });
                        },
                      ),
                      const Divider(),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'نمایش محاسبات قبلی در نمایشگر',
                          style: TextStyle(fontSize: 13),
                        ),
                        subtitle: const Text(
                          'نمایش یا مخفی‌کردن چهار محاسبه اخیر',
                          style: TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                        value: tempShowRecentCalculations,
                        onChanged: (value) {
                          setDialogState(() {
                            tempShowRecentCalculations = value;
                          });
                        },
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'پس از تنظیم مقادیر، گزینه اعمال را بزنید.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actionsAlignment: MainAxisAlignment.spaceBetween,
              actions: [
                TextButton(
                  onPressed: () {
                    setDialogState(() {
                      tempDisplayHeight = 0.27;
                      tempResultFontSize = 42;
                      tempButtonSpacing = 2;
                      tempButtonFontSize = 22;
                      tempShowRecentCalculations = true;
                    });
                  },
                  child: const Text('بازنشانی'),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, false);
                  },
                  child: const Text('انصراف'),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, true);
                  },
                  child: const Text('اعمال'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != true || !mounted) return;

    setState(() {
      displayHeightFactor = tempDisplayHeight;
      resultFontSize = tempResultFontSize;
      buttonSpacing = tempButtonSpacing;
      buttonFontSize = tempButtonFontSize;
      showRecentCalculations = tempShowRecentCalculations;
    });

    await _saveDisplaySettings();

    if (mounted) {
      _showMessage('تنظیمات اندازه ذخیره شد');
    }
  }

  // ==========================================
  // بارگذاری دکمه‌های اختصاصی
  // ==========================================

  Future<void> _loadSlots() async {
    final prefs = await SharedPreferences.getInstance();
    final items = await FormulaStorage.load();

    if (!mounted) return;

    final newSlots = <String, String>{
      'b': prefs.getString('calculator_slot_b') ?? '',
      'c': prefs.getString('calculator_slot_c') ?? '',
      'd': prefs.getString('calculator_slot_d') ?? '',
      'e': prefs.getString('calculator_slot_e') ?? '',
      'x': prefs.getString('calculator_slot_x') ?? '',
      'y': prefs.getString('calculator_slot_y') ?? '',
      'z': prefs.getString('calculator_slot_z') ?? '',
      'a': prefs.getString('calculator_slot_a') ?? '',
    };

    final newNames = <String, String>{};

    for (final slot in ['b', 'c', 'd', 'e', 'x', 'y', 'z', 'a']) {
      final id = newSlots[slot] ?? '';

      if (id.isEmpty) {
        newNames[slot] = const {'b': 'B', 'c': 'C', 'd': 'D', 'e': 'E', 'a': 'آ'}[slot] ?? slot.toUpperCase();
      } else if (id.startsWith('builtin:')) {
        newNames[slot] = _builtInDisplayName(
          id.substring('builtin:'.length),
        );
      } else {
        FormulaItem? match;

        for (final item in items) {
          if (item.id == id) {
            match = item;
            break;
          }
        }

        newNames[slot] = match?.name ?? slot;
      }
    }

    setState(() {
      slots = newSlots;
      slotNames = newNames;
    });
  }

  String _builtInDisplayName(String label) {
    switch (label) {
      case 'CHECK قبلی':
      case 'previous':
        return 'CHECK قبلی';
      case 'CHECK بعدی':
      case 'next':
        return 'CHECK بعدی';
      case 'تنظیم اعشار':
      case 'decimal':
        return 'تنظیم اعشار';
      case 'تنظیم رنگ‌ها':
      case 'colors':
        return 'تنظیم رنگ‌ها';
      case 'SAVE':
        return 'SAVE';
      case 'TXT خروجی':
        return 'TXT خروجی';
      case 'ذخیره‌ها':
        return 'ذخیره‌ها';
      case 'A% FROM B':
        return 'A% FROM B';
      case 'A%B=?':
      case 'آ، چند درصد از ب؟':
        return 'آ، چند درصد از ب؟';
      case 'فرمول‌ها':
        return 'فرمول‌ها';
      case 'درصد عدد جاری':
      case 'percent':
        return '%';
      case 'پاک کردن نمایشگر':
      case 'clear':
        return 'AC';
      case 'حذف رقم آخر':
      case 'backspace':
        return 'Back';
      case 'محاسبه نتیجه':
      case 'equals':
        return '=';
      default:
        return label;
    }
  }

  // ==========================================
  // قالب‌بندی اعداد
  // ==========================================

  String localizeDigits(String value) =>
      CalculatorDigitDisplay.format(value, usePersianDigits);

  String formatInput(String value) {
    if (value.isEmpty) return '0';

    String sign = '';

    if (value.startsWith('-')) {
      sign = '-';
      value = value.substring(1);
    }

    final parts = value.split('.');
    String integerPart = parts[0].replaceAll(',', '');

    if (integerPart.isEmpty) {
      integerPart = '0';
    }

    final buffer = StringBuffer();

    for (int i = 0; i < integerPart.length; i++) {
      if (i > 0 && (integerPart.length - i) % 3 == 0) {
        buffer.write(',');
      }

      buffer.write(integerPart[i]);
    }

    if (parts.length > 1) {
      return '$sign${buffer.toString()}.${parts[1]}';
    }

    return '$sign${buffer.toString()}';
  }

  // دقت محاسبات مستقل از تنظیمات نمایش است و تا ۱۰ رقم اعشار نگه داشته می‌شود.
  double _roundInternal(double value) {
    if (!value.isFinite) return value;
    return double.parse(value.toStringAsFixed(10));
  }

  double parseDisplay(String value) {
    return _roundInternal(
      double.tryParse(value.replaceAll(',', '')) ?? 0,
    );
  }

  String formatNumber(double value) {
    if (!value.isFinite) return 'Error';

    String fixed = value.toStringAsFixed(decimalPlaces);

    if (fixed.contains('.')) {
      fixed = fixed.replaceFirst(RegExp(r'0+
  // ==========================================
  // ورود اعداد و عملیات اصلی
  // ==========================================

  void inputNumber(String value) {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = value;
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = false;
        return;
      }

      final raw = display.replaceAll(',', '');

      if (raw.replaceAll('.', '').length >= 20) return;

      display = formatInput(raw + value);
      exactCurrentValue = null;
    });
  }

  void inputDecimal() {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = '0.';
        _currentOperandIsPercent = false;
        startNewNumber = false;
      } else if (!display.contains('.')) {
        display += '.';
      }
      exactCurrentValue = null;
    });
  }

  void selectOperator(String op) {
    _resultJustCalculated = false;

    // اگر هنوز عدد دوم وارد نشده، فشار دوباره عملگر نباید محاسبه کند.
    // فقط عملگر انتخابی را جایگزین/تأیید می‌کنیم.
    // محاسبه زنجیره‌ای فقط وقتی انجام می‌شود که عدد دوم وارد شده باشد.
    if (firstNumber != null && operation != null &&
        (!startNewNumber || _currentOperandIsPercent)) {
      calculate();
    }

    final current = exactCurrentValue ?? parseDisplay(display);

    setState(() {
      firstNumber = current;
      operation = op;
      expression = '${formatNumber(current)} $op';
      exactCurrentValue = current;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void calculate() {
    // بعد از انجام یک محاسبه، فشار دوباره دکمه مساوی نباید همان عملیات را تکرار کند.
    if (_resultJustCalculated || firstNumber == null || operation == null) {
      return;
    }

    final a = firstNumber!;
    final enteredSecondNumber = parseDisplay(display);
    final b = _currentOperandIsPercent
        ? (operation == '+' || operation == '−'
            ? a * enteredSecondNumber / 100
            : enteredSecondNumber / 100)
        : enteredSecondNumber;

    double result;

    switch (operation) {
      case '+':
        result = a + b;
        break;
      case '−':
        result = a - b;
        break;
      case '×':
        result = a * b;
        break;
      case '÷':
        if (b == 0) {
          setState(() {
            display = 'Error';
            expression = '';
            firstNumber = null;
            exactCurrentValue = null;
            operation = null;
            startNewNumber = true;
          });

          _showMessage('تقسیم بر صفر امکان‌پذیر نیست');
          return;
        }

        result = a / b;
        break;
      default:
        return;
    }

    result = _roundInternal(result);
    final resultText = formatNumber(result);
    final calculationExpression =
        '${formatNumber(a)} $operation ${formatNumber(enteredSecondNumber)}${_currentOperandIsPercent ? '%' : ''}';

    history.add(
      SavedCalculation(
        name: 'محاسبه ${history.length + 1}',
        expression: calculationExpression,
        result: resultText,
        rawResult: result.toString(),
        dateTime: DateTime.now(),
      ),
    );

    historyIndex = history.length - 1;
    _saveHistory();

    setState(() {
      _isResultTransitioning = false;
      expression = '';
      display = resultText;
      exactCurrentValue = result;
      firstNumber = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
      _resultJustCalculated = true;
    });
  }

  void clearAll() {
    setState(() {
      _resultJustCalculated = false;
      display = '0';
      expression = '';
      firstNumber = null;
      exactCurrentValue = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void backspace() {
    setState(() {
      if (startNewNumber || display == 'Error') {
        display = '0';
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = true;
        return;
      }

      String raw = display.replaceAll(',', '');

      if (raw.length <= 1) {
        display = '0';
        return;
      }

      raw = raw.substring(0, raw.length - 1);

      display = raw.isEmpty || raw == '-' ? '0' : formatInput(raw);
      exactCurrentValue = null;
    });
  }

  void percent() {
    _resultJustCalculated = false;

    // وقتی عملوند دوم یک عملیات وارد شده، درصد باید نسبت به عملوند اول
    // محاسبه شود؛ خود عدد واردشده را نگه می‌داریم تا در خط Y با % دیده شود.
    if (firstNumber != null && operation != null) {
      if (startNewNumber || _currentOperandIsPercent) return;
      setState(() {
        _currentOperandIsPercent = true;
        startNewNumber = true;
      });
      return;
    }

    final value = exactCurrentValue ?? parseDisplay(display);
    setState(() {
      final result = _roundInternal(value / 100);
      display = formatNumber(result);
      exactCurrentValue = result;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  // ==========================================
  // دریافت مقدار از کاربر
  // ==========================================

  Future<double?> _askNumber(String label) async {
    final controller = TextEditingController();

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مقدار $label'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());

              if (value != null) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('تأیید'),
          ),
        ],
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _openPercentageDialog({required bool from}) async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final title = from
        ? '«آ»% از «ب» چقدر می‌شود؟'
        : '«آ»، چند درصد از «ب» است؟';
    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }
                if (!from && b == 0) {
                  calculatedResult = null;
                  errorText = 'مقدار B نمی‌تواند صفر باشد';
                  return;
                }
                final value = from ? (a / 100) * b : (a / b) * 100;
                calculatedResult = value.isFinite ? _roundInternal(value) : null;
              });
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: Text(title, textAlign: TextAlign.center),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      from
                          ? '${aController.text.trim().isEmpty ? '{آ}' : aController.text.trim()}% از عدد ${bController.text.trim().isEmpty ? '{ب}' : bController.text.trim()} برابر است با'
                          : '${aController.text.trim().isEmpty ? 'آ' : aController.text.trim()}، چند درصد از ${bController.text.trim().isEmpty ? 'ب' : bController.text.trim()} است؟',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits('${formatNumber(calculatedResult!)}${from ? '' : '%'}')),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن ورودی‌ها و نتیجه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null || aValue == null || bValue == null || !mounted) return;

    setState(() {
      _resultJustCalculated = false;
      expression = from
          ? '${formatNumber(aValue)}% از ${formatNumber(bValue)}'
          : '${formatNumber(aValue)}، چند درصد از ${formatNumber(bValue)} است؟';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }

  Future<void> percentageFrom() async {
    await _openPercentageDialog(from: true);
  }

  Future<void> percentageOf() async {
    await _openPercentageDialog(from: false);
  }

  // افزایش یا کاهش درصدی عدد آ
  Future<void> percentageIncreaseDecrease() async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;
    bool isIncrease = true;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }

                final percentageValue = (a * b) / 100;
                final value = isIncrease
                    ? a + percentageValue
                    : a - percentageValue;

                calculatedResult =
                    value.isFinite ? _roundInternal(value) : null;
                if (calculatedResult == null) {
                  errorText = 'مقادیر واردشده معتبر نیستند';
                }
              });
            }

            String description() {
              final aText = aController.text.trim().isEmpty
                  ? 'آ'
                  : aController.text.trim();
              final bText = bController.text.trim().isEmpty
                  ? 'ب'
                  : bController.text.trim();
              final action = isIncrease ? 'افزایش' : 'کاهش';
              return '$aText با $bText درصد $action برابر است با';
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: const Text(
                'افزایش یا کاهش درصدی',
                textAlign: TextAlign.center,
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits(formatNumber(calculatedResult!))),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    isIncrease = !isIncrease;
                    updateResult();
                  },
                  child: Text(isIncrease ? '+ مثبت' : '− منفی'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن محاسبه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null ||
        aValue == null ||
        bValue == null ||
        !mounted) {
      return;
    }

    setState(() {
      _resultJustCalculated = false;
      final action = isIncrease ? 'افزایش' : 'کاهش';
      expression =
          '${formatNumber(aValue)} با ${formatNumber(bValue)}٪ $action';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }


  // ==========================================
  // ذخیره محاسبه
  // ==========================================

  Future<void> saveCalculation() async {
    if (display == 'Error') {
      _showMessage('ابتدا یک محاسبه معتبر انجام دهید');
      return;
    }

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ذخیره محاسبه'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام محاسبه',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    saved.add(
      SavedCalculation(
        name: name,
        expression: expression.isEmpty ? display : expression,
        result: display,
        rawResult: (exactCurrentValue ?? parseDisplay(display)).toString(),
        dateTime: DateTime.now(),
      ),
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
    _showMessage('محاسبه ذخیره شد');
  }

  Future<void> editSaved(int index) async {
    if (index < 0 || index >= saved.length) return;

    final controller = TextEditingController(text: saved[index].name);

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ویرایش نام'),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام جدید',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    final old = saved[index];

    saved[index] = SavedCalculation(
      name: name,
      expression: old.expression,
      result: old.result,
      rawResult: old.rawResult,
      dateTime: old.dateTime,
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
  }

  void showSaved() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101317),
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: saved.isEmpty
                ? const Center(
                    child: Text('هنوز محاسبه‌ای ذخیره نشده است'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: saved.length,
                    itemBuilder: (context, index) {
                      final item = saved[index];

                      return Card(
                        child: ListTile(
                          title: Text(localizeDigits(item.name)),
                          subtitle: Text(
                            localizeDigits('${item.expression} = ${item.result}\n'
                            '${_formatDate(item.dateTime)}'),
                          ),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  editSaved(index);
                                },
                                icon: const Icon(Icons.edit),
                              ),
                              IconButton(
                                onPressed: () {
                                  saved.removeAt(index);
                                  _saveSavedCalculations();
                                  Navigator.pop(sheetContext);
                                  setState(() {});
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');

    return localizeDigits(
      '${date.year}/${two(date.month)}/${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}',
    );
  }

  // ==========================================
  // خروجی متنی
  // ==========================================

  void exportTxt() {
    if (saved.isEmpty) {
      _showMessage('موردی برای خروجی وجود ندارد');
      return;
    }

    final buffer = StringBuffer()
      ..writeln('ماشین حساب پیشرفته')
      ..writeln('======================');

    for (final item in saved) {
      buffer
        ..writeln('نام: ${item.name}')
        ..writeln('محاسبه: ${item.expression}')
        ..writeln('نتیجه: ${item.result}')
        ..writeln('تاریخ: ${_formatDate(item.dateTime)}')
        ..writeln('----------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    _showMessage('متن خروجی در کلیپ‌بورد کپی شد');
  }

  // ==========================================
  // پیمایش محاسبات قبلی
  // ==========================================

  void previousCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = history.length - 1;
      } else if (historyIndex > 0) {
        historyIndex--;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  void nextCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = 0;
      } else if (historyIndex < history.length - 1) {
        historyIndex++;
      } else {
        return;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  // ==========================================
  // تنظیم تعداد ارقام اعشار
  // ==========================================

  Future<void> chooseDecimalPlaces() async {
    int selected = decimalPlaces;
    bool selectedPersianDigits = usePersianDigits;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تعداد ارقام اعشار'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(localizeDigits('$selected رقم')),
              Slider(
                value: selected.toDouble(),
                min: 0,
                max: 10,
                divisions: 10,
                label: localizeDigits('$selected'),
                onChanged: (value) {
                  setDialogState(() {
                    selected = value.round();
                  });
                },
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'نحوه نمایش اعداد',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Expanded(
                      child: _digitModeButton(
                        label: 'English 123',
                        selected: !selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _digitModeButton(
                        label: 'فارسی ۱۲۳',
                        selected: selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأیید'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() {
        decimalPlaces = selected.clamp(0, 10).toInt();
        usePersianDigits = selectedPersianDigits;
        CalculatorDigitDisplay.usePersianDigits = selectedPersianDigits;
      });
      await _saveDecimalPlaces();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('calculator_use_persian_digits', usePersianDigits);
    }
  }

  Widget _digitModeButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? Colors.amber.withOpacity(0.18)
            : Colors.transparent,
        foregroundColor: selected ? Colors.amber : Colors.white,
        side: BorderSide(
          color: selected ? Colors.amber : Colors.white38,
          width: selected ? 1.5 : 1,
        ),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  // ==========================================
  // تنظیم رنگ‌ها
  // ==========================================

  Future<void> openColorSettings() async {
    await Navigator.pushNamed(context, '/colors');
    await CalculatorColors.load();

    if (mounted) {
      setState(() {});
    }
  }

  // ==========================================
  // عملیات دکمه‌های اختصاصی
  // ==========================================

  Map<String, VoidCallback> _createActions() {
    return {
      'CHECK قبلی': previousCalculation,
      'CHECK بعدی': nextCalculation,
      'تنظیم اعشار': chooseDecimalPlaces,
      'تنظیم رنگ‌ها': openColorSettings,
      'SAVE': saveCalculation,
      'TXT خروجی': exportTxt,
      'ذخیره‌ها': showSaved,
      'آ درصد از ب': percentageFrom,
      'آ چند درصد از ب': percentageOf,
      'افزایش/کاهش درصدی': percentageIncreaseDecrease,
      'فرمول‌ها': () {
        Navigator.pushNamed(context, '/formulas');
      },
      'درصد عدد جاری': percent,
      'پاک کردن نمایشگر': clearAll,
      'حذف رقم آخر': backspace,
      'محاسبه نتیجه': calculate,
    };
  }

  Future<void> openButtonsPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
        ),
      ),
    );

    await _loadSlots();
  }

  Future<void> chooseSlotButton(String slot) async {
    final selectedId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
          selectionMode: true,
        ),
      ),
    );

    if (selectedId == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('calculator_slot_$slot', selectedId);

    await _loadSlots();

    if (mounted) {
      _showMessage('عملکرد دکمه ${slot.toUpperCase()} تغییر کرد');
    }
  }

  Future<void> executeCustomButton(FormulaItem item) async {
    if (item.type == 'value') {
      final number = double.tryParse(item.value);

      if (number == null) {
        _showMessage('مقدار ثابت معتبر نیست');
        return;
      }

      setState(() {
        _resultJustCalculated = false;
        expression = item.name;
        display = formatNumber(number);
        exactCurrentValue = _roundInternal(number);
        startNewNumber = true;
      });

      return;
    }

    if (item.type == 'function') {
      if (item.value.startsWith('expression:')) {
        final formulaText = item.value.substring('expression:'.length).trim();
        final currentValue = exactCurrentValue ?? parseDisplay(display);
        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));
          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = _formatPreciseResult(result);
            exactCurrentValue = result;
            startNewNumber = true;
            firstNumber = null;
            operation = null;
            _currentOperandIsPercent = false;
          });
        } catch (_) {
          _showMessage('عملیات دکمه قابل محاسبه نیست');
        }
        return;
      }

      switch (item.value) {
        case 'percent':
          percent();
          break;
        case 'clear':
          clearAll();
          break;
        case 'backspace':
          backspace();
          break;
        case 'equals':
          calculate();
          break;
        case 'previous':
          previousCalculation();
          break;
        case 'next':
          nextCalculation();
          break;
        case 'save':
          await saveCalculation();
          break;
        case 'showSaved':
          showSaved();
          break;
        case 'exportTxt':
          exportTxt();
          break;
        case 'percentageFrom':
          await percentageFrom();
          break;
        case 'percentageOf':
          await percentageOf();
          break;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
      }

      return;
    }

    if (item.type == 'formula') {
      final formulaText = item.value.trim();

      // اگر فرمول با یک عملگر شروع شود، عدد فعلی نمایشگر به‌عنوان
      // عملوند اول در نظر گرفته می‌شود؛ مثلاً *50 یعنی عدد فعلی × 50.
      final startsWithCurrentValueOperator =
          RegExp(r'^[+\-−*/×÷]').hasMatch(formulaText);

      if (startsWithCurrentValueOperator) {
        final currentValue = exactCurrentValue ?? parseDisplay(display);

        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));

          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
          });
        } catch (e) {
          _showMessage('فرمول قابل محاسبه نیست: $e');
        }
        return;
      }

      final variables = RegExp(r'\b[A-Za-z][A-Za-z0-9_]*\b')
          .allMatches(item.value)
          .map((m) => m.group(0)!)
          .where(
            (v) => !{'pi', 'e'}.contains(v.toLowerCase()),
          )
          .toSet()
          .toList();

      final values = <String, double>{};

      for (final variable in variables) {
        final value = await _askNumber(variable);

        if (value == null || !mounted) return;

        values[variable] = value;
      }

      try {
        final result = evaluateFormula(item.value, values);

        setState(() {
          _resultJustCalculated = false;
          expression = item.name;
          display = formatNumber(_roundInternal(result));
          exactCurrentValue = _roundInternal(result);
          startNewNumber = true;
        });
      } catch (e) {
        _showMessage('فرمول قابل محاسبه نیست: $e');
      }
    }
  }

  Future<void> tapSlot(String slot) async {
    final id = slots[slot] ?? '';

    if (id.isEmpty) {
      _showMessage('برای $slot هنوز دکمه‌ای اختصاص داده نشده است');
      return;
    }

    if (id.startsWith('builtin:')) {
      final label = id.substring('builtin:'.length);
      final actions = _createActions();

      final action = actions[label];

      if (action != null) {
        action();
        return;
      }

      switch (label) {
        case 'previous':
          previousCalculation();
          return;
        case 'next':
          nextCalculation();
          return;
        case 'decimal':
          await chooseDecimalPlaces();
          return;
        case 'colors':
          await openColorSettings();
          return;
        case 'percent':
          percent();
          return;
        case 'clear':
          clearAll();
          return;
        case 'backspace':
          backspace();
          return;
        case 'equals':
          calculate();
          return;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
          return;
      }
    }

    final items = await FormulaStorage.load();

    FormulaItem? selected;

    for (final item in items) {
      if (item.id == id) {
        selected = item;
        break;
      }
    }

    if (selected == null) {
      _showMessage('دکمه اختصاص‌یافته پیدا نشد');
      await _loadSlots();
      return;
    }

    await executeCustomButton(selected);
  }

  // ==========================================
  // پیام‌های برنامه
  // ==========================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textDirection: TextDirection.rtl,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ==========================================
  // ساخت دکمه عمومی
  // ==========================================

  Widget squareButton({
    required String text,
    required VoidCallback onPressed,
    required Color background,
    required Color textColor,
    double? fontSize,
    FontWeight fontWeight = FontWeight.w600,
    VoidCallback? onHold4Seconds,
    IconData? icon,
  }) {
    Timer? holdTimer;
    bool holdTriggered = false;

    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: buttonSpacing,
          vertical: buttonSpacing / 2,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            holdTriggered = false;
            if (buttonVibrationEnabled) {
              HapticFeedback.selectionClick();
            }

            if (onHold4Seconds != null) {
              holdTimer?.cancel();

              holdTimer = Timer(
                const Duration(seconds: 4),
                () {
                  holdTriggered = true;
                  onHold4Seconds();
                },
              );
            }
          },
          onTapUp: (_) {
            holdTimer?.cancel();

            if (!holdTriggered) {
              onPressed();
            }

            holdTriggered = false;
          },
          onTapCancel: () {
            holdTimer?.cancel();
            holdTriggered = false;
          },
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.72,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 1,
            ),
            child: icon == null
                ? Text(
                    localizeDigits(text),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: fontSize ?? buttonFontSize,
                      fontWeight: fontWeight,
                      fontFamily: selectedNumberFont,
                    ),
                  )
                : Icon(
                    icon,
                    color: textColor,
                    size: (fontSize ?? buttonFontSize) + 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // دکمه‌های اعداد
  // ==========================================

  Widget numberButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFF303030),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
    );
  }

  // ==========================================
  // دکمه‌های عملیات
  // ==========================================

  Widget operatorButton(
    String text,
    VoidCallback onPressed, {
    VoidCallback? onHold4Seconds,
    bool isSlotButton = false,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFFF9800),
      textColor: const Color(0xFFFFFFFF),
      // رنگ تمام دکمه‌های اختصاصی و عملگرها از دو تنظیم مشترک می‌آید.
      fontSize: isSlotButton
          ? (text.length > 5 ? 12 : 22)
          : buttonFontSize,
      fontWeight: FontWeight.bold,
      onHold4Seconds: onHold4Seconds,
    );
  }

  // ==========================================
  // دکمه‌های کمکی
  // ==========================================

  Widget utilityButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
    IconData? icon,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
      icon: icon,
    );
  }

  Widget buildRow(List<Widget> children) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  // جایگاه‌های اختصاصی ابزارهای جانبی؛ لمس برای اجرا و نگه‌داشتن برای انتخاب ابزار.
  Widget customSlotButton(String slot, {required bool operatorStyle}) {
    final label = slotNames[slot] ?? slot.toUpperCase();
    return squareButton(
      text: label,
      onPressed: () => tapSlot(slot),
      onHold4Seconds: () => chooseSlotButton(slot),
      background: operatorStyle
          ? const Color(0xFFFF9800)
          : const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: label.length > 5 ? 12 : buttonFontSize,
      fontWeight: FontWeight.bold,
    );
  }

  // ==========================================
  // نمایشگر ماشین‌حساب
  // ==========================================

  Widget buildDisplay() {
    final screenHeight = MediaQuery.of(context).size.height;
    final displayHeight =
        (screenHeight * displayHeightFactor).clamp(120.0, 300.0).toDouble();
    final liveOperationActive = firstNumber != null && operation != null;
    final expressionLine = liveOperationActive
        ? (_currentOperandIsPercent
            ? '$expression $display%'
            : (startNewNumber ? expression : '$expression $display'))
        : (expression.isEmpty ? display : expression);
    String liveResultText = '';
    if (liveOperationActive && (!startNewNumber || _currentOperandIsPercent)) {
      final enteredSecondNumber = parseDisplay(display);
      final secondNumber = _currentOperandIsPercent
          ? (operation == '+' || operation == '−'
              ? firstNumber! * enteredSecondNumber / 100
              : enteredSecondNumber / 100)
          : enteredSecondNumber;
      double? liveResult;
      switch (operation) {
        case '+':
          liveResult = firstNumber! + secondNumber;
          break;
        case '−':
          liveResult = firstNumber! - secondNumber;
          break;
        case '×':
          liveResult = firstNumber! * secondNumber;
          break;
        case '÷':
          if (secondNumber != 0) liveResult = firstNumber! / secondNumber;
          break;
      }
      if (liveResult != null) {
        liveResultText = formatNumber(_roundInternal(liveResult));
      }
    }

    return SizedBox(
      height: displayHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            SizedBox(
              height: 44,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: ReverseAnimation(_expressionFade),
                        child: SlideTransition(
                          position: _expressionSlide,
                          child: Text(
                            localizeDigits(expressionLine),
                            maxLines: 1,
                            softWrap: false,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            style: TextStyle(
                              color: Color(0xFFF4F4F4),
                              fontSize: 30,
                              fontWeight: FontWeight.w400,
                              fontFamily: selectedNumberFont,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(expressionLine),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: Color(0xFFF4F4F4),
                          fontSize: 30,
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
            SizedBox(
              height: 60,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: _resultFade,
                        child: Text(
                          localizeDigits(liveResultText),
                          maxLines: 1,
                          softWrap: false,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            color: const Color(0xFF858585),
                            fontSize: resultFontSize.clamp(24, 48),
                            fontWeight: FontWeight.w400,
                            fontFamily: selectedNumberFont,
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(liveResultText),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: const Color(0xFF858585),
                          fontSize: resultFontSize.clamp(24, 48),
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget topActionButton({
    required String label,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      constraints: const BoxConstraints(
        minWidth: 34,
        minHeight: 40,
      ),
    );
  }

  Widget buildCalculatorTab() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Column(
            children: [
              buildDisplay(),
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: topActionButton(
                            label: 'حذف رقم آخر',
                            onPressed: backspace,
                            icon: Icons.backspace_outlined,
                          ),
                        ),
                      ),
                      topActionButton(
                        label: 'تنظیمات رنگ‌ها',
                        onPressed: openColorSettings,
                        icon: Icons.settings,
                      ),
                      const SizedBox(width: 10),
                      topActionButton(
                        label: 'تاریخچه محاسبات',
                        onPressed: previousCalculation,
                        icon: Icons.history,
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'امکانات بیشتر',
                        icon: const Icon(Icons.more_horiz, color: Colors.white70),
                        onSelected: (value) {
                          if (value == 'next') nextCalculation();
                          if (value == 'decimal') chooseDecimalPlaces();
                          if (value == 'buttons') openButtonsPage();
                          if (value == 'layout') openLayoutSettings();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'next', child: Text('محاسبه بعدی')),
                          PopupMenuItem(value: 'decimal', child: Text('تنظیم اعشار')),
                          PopupMenuItem(value: 'buttons', child: Text('دکمه‌های جانبی')),
                          PopupMenuItem(value: 'layout', child: Text('اندازه نمایشگر و دکمه‌ها')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(
                    children: [
                      buildRow([
                        operatorButton('÷', () => selectOperator('÷')),
                        customSlotButton('a', operatorStyle: false),
                        utilityButton('%', percent),
                        customSlotButton('b', operatorStyle: true),
                      ]),
                      buildRow([
                        operatorButton('×', () => selectOperator('×')),
                        numberButton('1', () => inputNumber('1')),
                        numberButton('2', () => inputNumber('2')),
                        numberButton('3', () => inputNumber('3')),
                      ]),
                      buildRow([
                        operatorButton('−', () => selectOperator('−')),
                        numberButton('4', () => inputNumber('4')),
                        numberButton('5', () => inputNumber('5')),
                        numberButton('6', () => inputNumber('6')),
                      ]),
                      buildRow([
                        operatorButton('+', () => selectOperator('+')),
                        numberButton('7', () => inputNumber('7')),
                        numberButton('8', () => inputNumber('8')),
                        numberButton('9', () => inputNumber('9')),
                      ]),
                      buildRow([
                        utilityButton('AC', clearAll),
                        numberButton('.', inputDecimal),
                        numberButton('0', () => inputNumber('0')),
                        operatorButton('=', calculate),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> chooseNumberFont() async {
    const fonts = <String, String>{
      'PlayfairDisplay': 'Playfair Display',
      'RobotoMono': 'Roboto Mono',
      'NunitoSans': 'Nunito Sans',
      'SourceSans3': 'Source Sans 3',
      'Abel': 'Abel',
      'ABeeZee': 'ABeeZee',
      'AbrilFatface': 'Abril Fatface',
      'Acme': 'Acme',
      'Alata': 'Alata',
      'Alegreya': 'Alegreya',
      'Anton': 'Anton',
      'Archivo': 'Archivo',
      'Arimo': 'Arimo',
      'Arvo': 'Arvo',
      'Assistant': 'Assistant',
      'Barlow': 'Barlow',
      'BebasNeue': 'Bebas Neue',
      'Cabin': 'Cabin',
      'Comfortaa': 'Comfortaa',
      'CrimsonText': 'Crimson Text',
      'Dosis': 'Dosis',
      'Exo2': 'Exo 2',
      'FiraSans': 'Fira Sans',
      'IBMPlexMono': 'IBM Plex Mono',
      'Inconsolata': 'Inconsolata',
      'JosefinSans': 'Josefin Sans',
      'Kanit': 'Kanit',
      'Lato': 'Lato',
      'Lobster': 'Lobster',
      'Manrope': 'Manrope',
      'Montserrat': 'Montserrat',
      'OpenSans': 'Open Sans',
      'Oswald': 'Oswald',
      'Rajdhani': 'Rajdhani',
    };
    String selected = selectedNumberFont;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('انتخاب فونت اعداد'),
          content: SizedBox(
            width: 380,
            height: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: fonts.entries.map((entry) => RadioListTile<String>(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -2),
                  value: entry.key,
                  groupValue: selected,
                  title: Text(entry.value, style: TextStyle(fontFamily: entry.key)),
                  subtitle: Text('0123456789   25 + 10 = 35',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontFamily: entry.key, fontSize: 18)),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => selected = value);
                  },
                )).toList(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('اعمال فونت')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('calculator_number_font', result);
    if (!mounted) return;
    setState(() => selectedNumberFont = result);
  }

  Widget buildSettingsTab() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تنظیمات'),
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.font_download_outlined),
                title: const Text('فونت اعداد ماشین‌حساب'),
                subtitle: const Text('انتخاب فونت انگلیسی برای نمایشگر و دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseNumberFont,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('تعداد ارقام اعشار و شیوه نمایش اعداد'),
                subtitle: const Text('انتخاب دقت اعشار و ارقام فارسی یا انگلیسی'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseDecimalPlaces,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('تنظیم رنگ‌ها'),
                subtitle: const Text('تغییر رنگ اجزای برنامه'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openColorSettings,
              ),
            ),
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.vibration),
                title: const Text('لرزش کوتاه هنگام فشردن دکمه‌ها'),
                subtitle: const Text('برای دریافت بازخورد لمسی هنگام لمس دکمه‌های ماشین‌حساب'),
                value: buttonVibrationEnabled,
                onChanged: (value) async {
                  setState(() => buttonVibrationEnabled = value);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('buttonVibrationEnabled', value);
                },
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: const Text('اندازه نمایشگر و دکمه‌ها'),
                subtitle: const Text('تنظیم اندازه نمایشگر، نوشته‌ها و فاصله دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openLayoutSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = CalculatorColors.get('background');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: IndexedStack(
            index: _selectedTabIndex,
            children: [
              buildCalculatorTab(),
              buildSettingsTab(),
              CustomButtonsPage(
                actions: _createActions(),
                onCustomButton: executeCustomButton,
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTabIndex,
          onDestinationSelected: (index) {
            setState(() => _selectedTabIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calculate_outlined),
              selectedIcon: Icon(Icons.calculate),
              label: 'ماشین‌حساب',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'تنظیمات',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view),
              selectedIcon: Icon(Icons.functions),
              label: 'محاسبات جانبی',
            ),
          ],
        ),
      ),
    );
  }

}
), '');
      fixed = fixed.replaceFirst(RegExp(r'\.
  // ==========================================
  // ورود اعداد و عملیات اصلی
  // ==========================================

  void inputNumber(String value) {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = value;
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = false;
        return;
      }

      final raw = display.replaceAll(',', '');

      if (raw.replaceAll('.', '').length >= 20) return;

      display = formatInput(raw + value);
      exactCurrentValue = null;
    });
  }

  void inputDecimal() {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = '0.';
        _currentOperandIsPercent = false;
        startNewNumber = false;
      } else if (!display.contains('.')) {
        display += '.';
      }
      exactCurrentValue = null;
    });
  }

  void selectOperator(String op) {
    _resultJustCalculated = false;

    // اگر هنوز عدد دوم وارد نشده، فشار دوباره عملگر نباید محاسبه کند.
    // فقط عملگر انتخابی را جایگزین/تأیید می‌کنیم.
    // محاسبه زنجیره‌ای فقط وقتی انجام می‌شود که عدد دوم وارد شده باشد.
    if (firstNumber != null && operation != null &&
        (!startNewNumber || _currentOperandIsPercent)) {
      calculate();
    }

    final current = exactCurrentValue ?? parseDisplay(display);

    setState(() {
      firstNumber = current;
      operation = op;
      expression = '${formatNumber(current)} $op';
      exactCurrentValue = current;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void calculate() {
    // بعد از انجام یک محاسبه، فشار دوباره دکمه مساوی نباید همان عملیات را تکرار کند.
    if (_resultJustCalculated || firstNumber == null || operation == null) {
      return;
    }

    final a = firstNumber!;
    final enteredSecondNumber = parseDisplay(display);
    final b = _currentOperandIsPercent
        ? (operation == '+' || operation == '−'
            ? a * enteredSecondNumber / 100
            : enteredSecondNumber / 100)
        : enteredSecondNumber;

    double result;

    switch (operation) {
      case '+':
        result = a + b;
        break;
      case '−':
        result = a - b;
        break;
      case '×':
        result = a * b;
        break;
      case '÷':
        if (b == 0) {
          setState(() {
            display = 'Error';
            expression = '';
            firstNumber = null;
            exactCurrentValue = null;
            operation = null;
            startNewNumber = true;
          });

          _showMessage('تقسیم بر صفر امکان‌پذیر نیست');
          return;
        }

        result = a / b;
        break;
      default:
        return;
    }

    result = _roundInternal(result);
    final resultText = formatNumber(result);
    final calculationExpression =
        '${formatNumber(a)} $operation ${formatNumber(enteredSecondNumber)}${_currentOperandIsPercent ? '%' : ''}';

    history.add(
      SavedCalculation(
        name: 'محاسبه ${history.length + 1}',
        expression: calculationExpression,
        result: resultText,
        rawResult: result.toString(),
        dateTime: DateTime.now(),
      ),
    );

    historyIndex = history.length - 1;
    _saveHistory();

    setState(() {
      _isResultTransitioning = false;
      expression = '';
      display = resultText;
      exactCurrentValue = result;
      firstNumber = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
      _resultJustCalculated = true;
    });
  }

  void clearAll() {
    setState(() {
      _resultJustCalculated = false;
      display = '0';
      expression = '';
      firstNumber = null;
      exactCurrentValue = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void backspace() {
    setState(() {
      if (startNewNumber || display == 'Error') {
        display = '0';
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = true;
        return;
      }

      String raw = display.replaceAll(',', '');

      if (raw.length <= 1) {
        display = '0';
        return;
      }

      raw = raw.substring(0, raw.length - 1);

      display = raw.isEmpty || raw == '-' ? '0' : formatInput(raw);
      exactCurrentValue = null;
    });
  }

  void percent() {
    _resultJustCalculated = false;

    // وقتی عملوند دوم یک عملیات وارد شده، درصد باید نسبت به عملوند اول
    // محاسبه شود؛ خود عدد واردشده را نگه می‌داریم تا در خط Y با % دیده شود.
    if (firstNumber != null && operation != null) {
      if (startNewNumber || _currentOperandIsPercent) return;
      setState(() {
        _currentOperandIsPercent = true;
        startNewNumber = true;
      });
      return;
    }

    final value = exactCurrentValue ?? parseDisplay(display);
    setState(() {
      final result = _roundInternal(value / 100);
      display = formatNumber(result);
      exactCurrentValue = result;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  // ==========================================
  // دریافت مقدار از کاربر
  // ==========================================

  Future<double?> _askNumber(String label) async {
    final controller = TextEditingController();

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مقدار $label'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());

              if (value != null) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('تأیید'),
          ),
        ],
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _openPercentageDialog({required bool from}) async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final title = from
        ? '«آ»% از «ب» چقدر می‌شود؟'
        : '«آ»، چند درصد از «ب» است؟';
    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }
                if (!from && b == 0) {
                  calculatedResult = null;
                  errorText = 'مقدار B نمی‌تواند صفر باشد';
                  return;
                }
                final value = from ? (a / 100) * b : (a / b) * 100;
                calculatedResult = value.isFinite ? _roundInternal(value) : null;
              });
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: Text(title, textAlign: TextAlign.center),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      from
                          ? '${aController.text.trim().isEmpty ? '{آ}' : aController.text.trim()}% از عدد ${bController.text.trim().isEmpty ? '{ب}' : bController.text.trim()} برابر است با'
                          : '${aController.text.trim().isEmpty ? 'آ' : aController.text.trim()}، چند درصد از ${bController.text.trim().isEmpty ? 'ب' : bController.text.trim()} است؟',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits('${formatNumber(calculatedResult!)}${from ? '' : '%'}')),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن ورودی‌ها و نتیجه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null || aValue == null || bValue == null || !mounted) return;

    setState(() {
      _resultJustCalculated = false;
      expression = from
          ? '${formatNumber(aValue)}% از ${formatNumber(bValue)}'
          : '${formatNumber(aValue)}، چند درصد از ${formatNumber(bValue)} است؟';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }

  Future<void> percentageFrom() async {
    await _openPercentageDialog(from: true);
  }

  Future<void> percentageOf() async {
    await _openPercentageDialog(from: false);
  }

  // افزایش یا کاهش درصدی عدد آ
  Future<void> percentageIncreaseDecrease() async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;
    bool isIncrease = true;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }

                final percentageValue = (a * b) / 100;
                final value = isIncrease
                    ? a + percentageValue
                    : a - percentageValue;

                calculatedResult =
                    value.isFinite ? _roundInternal(value) : null;
                if (calculatedResult == null) {
                  errorText = 'مقادیر واردشده معتبر نیستند';
                }
              });
            }

            String description() {
              final aText = aController.text.trim().isEmpty
                  ? 'آ'
                  : aController.text.trim();
              final bText = bController.text.trim().isEmpty
                  ? 'ب'
                  : bController.text.trim();
              final action = isIncrease ? 'افزایش' : 'کاهش';
              return '$aText با $bText درصد $action برابر است با';
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: const Text(
                'افزایش یا کاهش درصدی',
                textAlign: TextAlign.center,
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits(formatNumber(calculatedResult!))),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    isIncrease = !isIncrease;
                    updateResult();
                  },
                  child: Text(isIncrease ? '+ مثبت' : '− منفی'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن محاسبه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null ||
        aValue == null ||
        bValue == null ||
        !mounted) {
      return;
    }

    setState(() {
      _resultJustCalculated = false;
      final action = isIncrease ? 'افزایش' : 'کاهش';
      expression =
          '${formatNumber(aValue)} با ${formatNumber(bValue)}٪ $action';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }


  // ==========================================
  // ذخیره محاسبه
  // ==========================================

  Future<void> saveCalculation() async {
    if (display == 'Error') {
      _showMessage('ابتدا یک محاسبه معتبر انجام دهید');
      return;
    }

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ذخیره محاسبه'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام محاسبه',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    saved.add(
      SavedCalculation(
        name: name,
        expression: expression.isEmpty ? display : expression,
        result: display,
        rawResult: (exactCurrentValue ?? parseDisplay(display)).toString(),
        dateTime: DateTime.now(),
      ),
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
    _showMessage('محاسبه ذخیره شد');
  }

  Future<void> editSaved(int index) async {
    if (index < 0 || index >= saved.length) return;

    final controller = TextEditingController(text: saved[index].name);

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ویرایش نام'),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام جدید',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    final old = saved[index];

    saved[index] = SavedCalculation(
      name: name,
      expression: old.expression,
      result: old.result,
      rawResult: old.rawResult,
      dateTime: old.dateTime,
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
  }

  void showSaved() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101317),
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: saved.isEmpty
                ? const Center(
                    child: Text('هنوز محاسبه‌ای ذخیره نشده است'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: saved.length,
                    itemBuilder: (context, index) {
                      final item = saved[index];

                      return Card(
                        child: ListTile(
                          title: Text(localizeDigits(item.name)),
                          subtitle: Text(
                            localizeDigits('${item.expression} = ${item.result}\n'
                            '${_formatDate(item.dateTime)}'),
                          ),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  editSaved(index);
                                },
                                icon: const Icon(Icons.edit),
                              ),
                              IconButton(
                                onPressed: () {
                                  saved.removeAt(index);
                                  _saveSavedCalculations();
                                  Navigator.pop(sheetContext);
                                  setState(() {});
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');

    return localizeDigits(
      '${date.year}/${two(date.month)}/${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}',
    );
  }

  // ==========================================
  // خروجی متنی
  // ==========================================

  void exportTxt() {
    if (saved.isEmpty) {
      _showMessage('موردی برای خروجی وجود ندارد');
      return;
    }

    final buffer = StringBuffer()
      ..writeln('ماشین حساب پیشرفته')
      ..writeln('======================');

    for (final item in saved) {
      buffer
        ..writeln('نام: ${item.name}')
        ..writeln('محاسبه: ${item.expression}')
        ..writeln('نتیجه: ${item.result}')
        ..writeln('تاریخ: ${_formatDate(item.dateTime)}')
        ..writeln('----------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    _showMessage('متن خروجی در کلیپ‌بورد کپی شد');
  }

  // ==========================================
  // پیمایش محاسبات قبلی
  // ==========================================

  void previousCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = history.length - 1;
      } else if (historyIndex > 0) {
        historyIndex--;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  void nextCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = 0;
      } else if (historyIndex < history.length - 1) {
        historyIndex++;
      } else {
        return;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  // ==========================================
  // تنظیم تعداد ارقام اعشار
  // ==========================================

  Future<void> chooseDecimalPlaces() async {
    int selected = decimalPlaces;
    bool selectedPersianDigits = usePersianDigits;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تعداد ارقام اعشار'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(localizeDigits('$selected رقم')),
              Slider(
                value: selected.toDouble(),
                min: 0,
                max: 10,
                divisions: 10,
                label: localizeDigits('$selected'),
                onChanged: (value) {
                  setDialogState(() {
                    selected = value.round();
                  });
                },
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'نحوه نمایش اعداد',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Expanded(
                      child: _digitModeButton(
                        label: 'English 123',
                        selected: !selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _digitModeButton(
                        label: 'فارسی ۱۲۳',
                        selected: selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأیید'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() {
        decimalPlaces = selected.clamp(0, 10).toInt();
        usePersianDigits = selectedPersianDigits;
        CalculatorDigitDisplay.usePersianDigits = selectedPersianDigits;
      });
      await _saveDecimalPlaces();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('calculator_use_persian_digits', usePersianDigits);
    }
  }

  Widget _digitModeButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? Colors.amber.withOpacity(0.18)
            : Colors.transparent,
        foregroundColor: selected ? Colors.amber : Colors.white,
        side: BorderSide(
          color: selected ? Colors.amber : Colors.white38,
          width: selected ? 1.5 : 1,
        ),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  // ==========================================
  // تنظیم رنگ‌ها
  // ==========================================

  Future<void> openColorSettings() async {
    await Navigator.pushNamed(context, '/colors');
    await CalculatorColors.load();

    if (mounted) {
      setState(() {});
    }
  }

  // ==========================================
  // عملیات دکمه‌های اختصاصی
  // ==========================================

  Map<String, VoidCallback> _createActions() {
    return {
      'CHECK قبلی': previousCalculation,
      'CHECK بعدی': nextCalculation,
      'تنظیم اعشار': chooseDecimalPlaces,
      'تنظیم رنگ‌ها': openColorSettings,
      'SAVE': saveCalculation,
      'TXT خروجی': exportTxt,
      'ذخیره‌ها': showSaved,
      'آ درصد از ب': percentageFrom,
      'آ چند درصد از ب': percentageOf,
      'افزایش/کاهش درصدی': percentageIncreaseDecrease,
      'فرمول‌ها': () {
        Navigator.pushNamed(context, '/formulas');
      },
      'درصد عدد جاری': percent,
      'پاک کردن نمایشگر': clearAll,
      'حذف رقم آخر': backspace,
      'محاسبه نتیجه': calculate,
    };
  }

  Future<void> openButtonsPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
        ),
      ),
    );

    await _loadSlots();
  }

  Future<void> chooseSlotButton(String slot) async {
    final selectedId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
          selectionMode: true,
        ),
      ),
    );

    if (selectedId == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('calculator_slot_$slot', selectedId);

    await _loadSlots();

    if (mounted) {
      _showMessage('عملکرد دکمه ${slot.toUpperCase()} تغییر کرد');
    }
  }

  Future<void> executeCustomButton(FormulaItem item) async {
    if (item.type == 'value') {
      final number = double.tryParse(item.value);

      if (number == null) {
        _showMessage('مقدار ثابت معتبر نیست');
        return;
      }

      setState(() {
        _resultJustCalculated = false;
        expression = item.name;
        display = formatNumber(number);
        exactCurrentValue = _roundInternal(number);
        startNewNumber = true;
      });

      return;
    }

    if (item.type == 'function') {
      if (item.value.startsWith('expression:')) {
        final formulaText = item.value.substring('expression:'.length).trim();
        final currentValue = exactCurrentValue ?? parseDisplay(display);
        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));
          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
            firstNumber = null;
            operation = null;
            _currentOperandIsPercent = false;
          });
        } catch (_) {
          _showMessage('عملیات دکمه قابل محاسبه نیست');
        }
        return;
      }

      switch (item.value) {
        case 'percent':
          percent();
          break;
        case 'clear':
          clearAll();
          break;
        case 'backspace':
          backspace();
          break;
        case 'equals':
          calculate();
          break;
        case 'previous':
          previousCalculation();
          break;
        case 'next':
          nextCalculation();
          break;
        case 'save':
          await saveCalculation();
          break;
        case 'showSaved':
          showSaved();
          break;
        case 'exportTxt':
          exportTxt();
          break;
        case 'percentageFrom':
          await percentageFrom();
          break;
        case 'percentageOf':
          await percentageOf();
          break;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
      }

      return;
    }

    if (item.type == 'formula') {
      final formulaText = item.value.trim();

      // اگر فرمول با یک عملگر شروع شود، عدد فعلی نمایشگر به‌عنوان
      // عملوند اول در نظر گرفته می‌شود؛ مثلاً *50 یعنی عدد فعلی × 50.
      final startsWithCurrentValueOperator =
          RegExp(r'^[+\-−*/×÷]').hasMatch(formulaText);

      if (startsWithCurrentValueOperator) {
        final currentValue = exactCurrentValue ?? parseDisplay(display);

        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));

          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
          });
        } catch (e) {
          _showMessage('فرمول قابل محاسبه نیست: $e');
        }
        return;
      }

      final variables = RegExp(r'\b[A-Za-z][A-Za-z0-9_]*\b')
          .allMatches(item.value)
          .map((m) => m.group(0)!)
          .where(
            (v) => !{'pi', 'e'}.contains(v.toLowerCase()),
          )
          .toSet()
          .toList();

      final values = <String, double>{};

      for (final variable in variables) {
        final value = await _askNumber(variable);

        if (value == null || !mounted) return;

        values[variable] = value;
      }

      try {
        final result = evaluateFormula(item.value, values);

        setState(() {
          _resultJustCalculated = false;
          expression = item.name;
          display = formatNumber(_roundInternal(result));
          exactCurrentValue = _roundInternal(result);
          startNewNumber = true;
        });
      } catch (e) {
        _showMessage('فرمول قابل محاسبه نیست: $e');
      }
    }
  }

  Future<void> tapSlot(String slot) async {
    final id = slots[slot] ?? '';

    if (id.isEmpty) {
      _showMessage('برای $slot هنوز دکمه‌ای اختصاص داده نشده است');
      return;
    }

    if (id.startsWith('builtin:')) {
      final label = id.substring('builtin:'.length);
      final actions = _createActions();

      final action = actions[label];

      if (action != null) {
        action();
        return;
      }

      switch (label) {
        case 'previous':
          previousCalculation();
          return;
        case 'next':
          nextCalculation();
          return;
        case 'decimal':
          await chooseDecimalPlaces();
          return;
        case 'colors':
          await openColorSettings();
          return;
        case 'percent':
          percent();
          return;
        case 'clear':
          clearAll();
          return;
        case 'backspace':
          backspace();
          return;
        case 'equals':
          calculate();
          return;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
          return;
      }
    }

    final items = await FormulaStorage.load();

    FormulaItem? selected;

    for (final item in items) {
      if (item.id == id) {
        selected = item;
        break;
      }
    }

    if (selected == null) {
      _showMessage('دکمه اختصاص‌یافته پیدا نشد');
      await _loadSlots();
      return;
    }

    await executeCustomButton(selected);
  }

  // ==========================================
  // پیام‌های برنامه
  // ==========================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textDirection: TextDirection.rtl,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ==========================================
  // ساخت دکمه عمومی
  // ==========================================

  Widget squareButton({
    required String text,
    required VoidCallback onPressed,
    required Color background,
    required Color textColor,
    double? fontSize,
    FontWeight fontWeight = FontWeight.w600,
    VoidCallback? onHold4Seconds,
    IconData? icon,
  }) {
    Timer? holdTimer;
    bool holdTriggered = false;

    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: buttonSpacing,
          vertical: buttonSpacing / 2,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            holdTriggered = false;
            if (buttonVibrationEnabled) {
              HapticFeedback.selectionClick();
            }

            if (onHold4Seconds != null) {
              holdTimer?.cancel();

              holdTimer = Timer(
                const Duration(seconds: 4),
                () {
                  holdTriggered = true;
                  onHold4Seconds();
                },
              );
            }
          },
          onTapUp: (_) {
            holdTimer?.cancel();

            if (!holdTriggered) {
              onPressed();
            }

            holdTriggered = false;
          },
          onTapCancel: () {
            holdTimer?.cancel();
            holdTriggered = false;
          },
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.72,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 1,
            ),
            child: icon == null
                ? Text(
                    localizeDigits(text),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: fontSize ?? buttonFontSize,
                      fontWeight: fontWeight,
                      fontFamily: selectedNumberFont,
                    ),
                  )
                : Icon(
                    icon,
                    color: textColor,
                    size: (fontSize ?? buttonFontSize) + 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // دکمه‌های اعداد
  // ==========================================

  Widget numberButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFF303030),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
    );
  }

  // ==========================================
  // دکمه‌های عملیات
  // ==========================================

  Widget operatorButton(
    String text,
    VoidCallback onPressed, {
    VoidCallback? onHold4Seconds,
    bool isSlotButton = false,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFFF9800),
      textColor: const Color(0xFFFFFFFF),
      // رنگ تمام دکمه‌های اختصاصی و عملگرها از دو تنظیم مشترک می‌آید.
      fontSize: isSlotButton
          ? (text.length > 5 ? 12 : 22)
          : buttonFontSize,
      fontWeight: FontWeight.bold,
      onHold4Seconds: onHold4Seconds,
    );
  }

  // ==========================================
  // دکمه‌های کمکی
  // ==========================================

  Widget utilityButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
    IconData? icon,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
      icon: icon,
    );
  }

  Widget buildRow(List<Widget> children) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  // جایگاه‌های اختصاصی ابزارهای جانبی؛ لمس برای اجرا و نگه‌داشتن برای انتخاب ابزار.
  Widget customSlotButton(String slot, {required bool operatorStyle}) {
    final label = slotNames[slot] ?? slot.toUpperCase();
    return squareButton(
      text: label,
      onPressed: () => tapSlot(slot),
      onHold4Seconds: () => chooseSlotButton(slot),
      background: operatorStyle
          ? const Color(0xFFFF9800)
          : const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: label.length > 5 ? 12 : buttonFontSize,
      fontWeight: FontWeight.bold,
    );
  }

  // ==========================================
  // نمایشگر ماشین‌حساب
  // ==========================================

  Widget buildDisplay() {
    final screenHeight = MediaQuery.of(context).size.height;
    final displayHeight =
        (screenHeight * displayHeightFactor).clamp(120.0, 300.0).toDouble();
    final liveOperationActive = firstNumber != null && operation != null;
    final expressionLine = liveOperationActive
        ? (_currentOperandIsPercent
            ? '$expression $display%'
            : (startNewNumber ? expression : '$expression $display'))
        : (expression.isEmpty ? display : expression);
    String liveResultText = '';
    if (liveOperationActive && (!startNewNumber || _currentOperandIsPercent)) {
      final enteredSecondNumber = parseDisplay(display);
      final secondNumber = _currentOperandIsPercent
          ? (operation == '+' || operation == '−'
              ? firstNumber! * enteredSecondNumber / 100
              : enteredSecondNumber / 100)
          : enteredSecondNumber;
      double? liveResult;
      switch (operation) {
        case '+':
          liveResult = firstNumber! + secondNumber;
          break;
        case '−':
          liveResult = firstNumber! - secondNumber;
          break;
        case '×':
          liveResult = firstNumber! * secondNumber;
          break;
        case '÷':
          if (secondNumber != 0) liveResult = firstNumber! / secondNumber;
          break;
      }
      if (liveResult != null) {
        liveResultText = formatNumber(_roundInternal(liveResult));
      }
    }

    return SizedBox(
      height: displayHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            SizedBox(
              height: 44,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: ReverseAnimation(_expressionFade),
                        child: SlideTransition(
                          position: _expressionSlide,
                          child: Text(
                            localizeDigits(expressionLine),
                            maxLines: 1,
                            softWrap: false,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            style: TextStyle(
                              color: Color(0xFFF4F4F4),
                              fontSize: 30,
                              fontWeight: FontWeight.w400,
                              fontFamily: selectedNumberFont,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(expressionLine),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: Color(0xFFF4F4F4),
                          fontSize: 30,
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
            SizedBox(
              height: 60,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: _resultFade,
                        child: Text(
                          localizeDigits(liveResultText),
                          maxLines: 1,
                          softWrap: false,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            color: const Color(0xFF858585),
                            fontSize: resultFontSize.clamp(24, 48),
                            fontWeight: FontWeight.w400,
                            fontFamily: selectedNumberFont,
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(liveResultText),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: const Color(0xFF858585),
                          fontSize: resultFontSize.clamp(24, 48),
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget topActionButton({
    required String label,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      constraints: const BoxConstraints(
        minWidth: 34,
        minHeight: 40,
      ),
    );
  }

  Widget buildCalculatorTab() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Column(
            children: [
              buildDisplay(),
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: topActionButton(
                            label: 'حذف رقم آخر',
                            onPressed: backspace,
                            icon: Icons.backspace_outlined,
                          ),
                        ),
                      ),
                      topActionButton(
                        label: 'تنظیمات رنگ‌ها',
                        onPressed: openColorSettings,
                        icon: Icons.settings,
                      ),
                      const SizedBox(width: 10),
                      topActionButton(
                        label: 'تاریخچه محاسبات',
                        onPressed: previousCalculation,
                        icon: Icons.history,
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'امکانات بیشتر',
                        icon: const Icon(Icons.more_horiz, color: Colors.white70),
                        onSelected: (value) {
                          if (value == 'next') nextCalculation();
                          if (value == 'decimal') chooseDecimalPlaces();
                          if (value == 'buttons') openButtonsPage();
                          if (value == 'layout') openLayoutSettings();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'next', child: Text('محاسبه بعدی')),
                          PopupMenuItem(value: 'decimal', child: Text('تنظیم اعشار')),
                          PopupMenuItem(value: 'buttons', child: Text('دکمه‌های جانبی')),
                          PopupMenuItem(value: 'layout', child: Text('اندازه نمایشگر و دکمه‌ها')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(
                    children: [
                      buildRow([
                        operatorButton('÷', () => selectOperator('÷')),
                        customSlotButton('a', operatorStyle: false),
                        utilityButton('%', percent),
                        customSlotButton('b', operatorStyle: true),
                      ]),
                      buildRow([
                        operatorButton('×', () => selectOperator('×')),
                        numberButton('1', () => inputNumber('1')),
                        numberButton('2', () => inputNumber('2')),
                        numberButton('3', () => inputNumber('3')),
                      ]),
                      buildRow([
                        operatorButton('−', () => selectOperator('−')),
                        numberButton('4', () => inputNumber('4')),
                        numberButton('5', () => inputNumber('5')),
                        numberButton('6', () => inputNumber('6')),
                      ]),
                      buildRow([
                        operatorButton('+', () => selectOperator('+')),
                        numberButton('7', () => inputNumber('7')),
                        numberButton('8', () => inputNumber('8')),
                        numberButton('9', () => inputNumber('9')),
                      ]),
                      buildRow([
                        utilityButton('AC', clearAll),
                        numberButton('.', inputDecimal),
                        numberButton('0', () => inputNumber('0')),
                        operatorButton('=', calculate),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> chooseNumberFont() async {
    const fonts = <String, String>{
      'PlayfairDisplay': 'Playfair Display',
      'RobotoMono': 'Roboto Mono',
      'NunitoSans': 'Nunito Sans',
      'SourceSans3': 'Source Sans 3',
      'Abel': 'Abel',
      'ABeeZee': 'ABeeZee',
      'AbrilFatface': 'Abril Fatface',
      'Acme': 'Acme',
      'Alata': 'Alata',
      'Alegreya': 'Alegreya',
      'Anton': 'Anton',
      'Archivo': 'Archivo',
      'Arimo': 'Arimo',
      'Arvo': 'Arvo',
      'Assistant': 'Assistant',
      'Barlow': 'Barlow',
      'BebasNeue': 'Bebas Neue',
      'Cabin': 'Cabin',
      'Comfortaa': 'Comfortaa',
      'CrimsonText': 'Crimson Text',
      'Dosis': 'Dosis',
      'Exo2': 'Exo 2',
      'FiraSans': 'Fira Sans',
      'IBMPlexMono': 'IBM Plex Mono',
      'Inconsolata': 'Inconsolata',
      'JosefinSans': 'Josefin Sans',
      'Kanit': 'Kanit',
      'Lato': 'Lato',
      'Lobster': 'Lobster',
      'Manrope': 'Manrope',
      'Montserrat': 'Montserrat',
      'OpenSans': 'Open Sans',
      'Oswald': 'Oswald',
      'Rajdhani': 'Rajdhani',
    };
    String selected = selectedNumberFont;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('انتخاب فونت اعداد'),
          content: SizedBox(
            width: 380,
            height: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: fonts.entries.map((entry) => RadioListTile<String>(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -2),
                  value: entry.key,
                  groupValue: selected,
                  title: Text(entry.value, style: TextStyle(fontFamily: entry.key)),
                  subtitle: Text('0123456789   25 + 10 = 35',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontFamily: entry.key, fontSize: 18)),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => selected = value);
                  },
                )).toList(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('اعمال فونت')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('calculator_number_font', result);
    if (!mounted) return;
    setState(() => selectedNumberFont = result);
  }

  Widget buildSettingsTab() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تنظیمات'),
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.font_download_outlined),
                title: const Text('فونت اعداد ماشین‌حساب'),
                subtitle: const Text('انتخاب فونت انگلیسی برای نمایشگر و دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseNumberFont,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('تعداد ارقام اعشار و شیوه نمایش اعداد'),
                subtitle: const Text('انتخاب دقت اعشار و ارقام فارسی یا انگلیسی'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseDecimalPlaces,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('تنظیم رنگ‌ها'),
                subtitle: const Text('تغییر رنگ اجزای برنامه'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openColorSettings,
              ),
            ),
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.vibration),
                title: const Text('لرزش کوتاه هنگام فشردن دکمه‌ها'),
                subtitle: const Text('برای دریافت بازخورد لمسی هنگام لمس دکمه‌های ماشین‌حساب'),
                value: buttonVibrationEnabled,
                onChanged: (value) async {
                  setState(() => buttonVibrationEnabled = value);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('buttonVibrationEnabled', value);
                },
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: const Text('اندازه نمایشگر و دکمه‌ها'),
                subtitle: const Text('تنظیم اندازه نمایشگر، نوشته‌ها و فاصله دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openLayoutSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = CalculatorColors.get('background');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: IndexedStack(
            index: _selectedTabIndex,
            children: [
              buildCalculatorTab(),
              buildSettingsTab(),
              CustomButtonsPage(
                actions: _createActions(),
                onCustomButton: executeCustomButton,
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTabIndex,
          onDestinationSelected: (index) {
            setState(() => _selectedTabIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calculate_outlined),
              selectedIcon: Icon(Icons.calculate),
              label: 'ماشین‌حساب',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'تنظیمات',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view),
              selectedIcon: Icon(Icons.functions),
              label: 'محاسبات جانبی',
            ),
          ],
        ),
      ),
    );
  }

}
), '');
    }

    return formatInput(fixed);
  }

  // Keep useful precision for automatic custom operations (for example, 0.026).
  String _formatPreciseResult(double value) {
    if (!value.isFinite) return 'Error';
    String fixed = value.toStringAsFixed(10);
    fixed = fixed.replaceFirst(RegExp(r'0+
  // ==========================================
  // ورود اعداد و عملیات اصلی
  // ==========================================

  void inputNumber(String value) {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = value;
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = false;
        return;
      }

      final raw = display.replaceAll(',', '');

      if (raw.replaceAll('.', '').length >= 20) return;

      display = formatInput(raw + value);
      exactCurrentValue = null;
    });
  }

  void inputDecimal() {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = '0.';
        _currentOperandIsPercent = false;
        startNewNumber = false;
      } else if (!display.contains('.')) {
        display += '.';
      }
      exactCurrentValue = null;
    });
  }

  void selectOperator(String op) {
    _resultJustCalculated = false;

    // اگر هنوز عدد دوم وارد نشده، فشار دوباره عملگر نباید محاسبه کند.
    // فقط عملگر انتخابی را جایگزین/تأیید می‌کنیم.
    // محاسبه زنجیره‌ای فقط وقتی انجام می‌شود که عدد دوم وارد شده باشد.
    if (firstNumber != null && operation != null &&
        (!startNewNumber || _currentOperandIsPercent)) {
      calculate();
    }

    final current = exactCurrentValue ?? parseDisplay(display);

    setState(() {
      firstNumber = current;
      operation = op;
      expression = '${formatNumber(current)} $op';
      exactCurrentValue = current;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void calculate() {
    // بعد از انجام یک محاسبه، فشار دوباره دکمه مساوی نباید همان عملیات را تکرار کند.
    if (_resultJustCalculated || firstNumber == null || operation == null) {
      return;
    }

    final a = firstNumber!;
    final enteredSecondNumber = parseDisplay(display);
    final b = _currentOperandIsPercent
        ? (operation == '+' || operation == '−'
            ? a * enteredSecondNumber / 100
            : enteredSecondNumber / 100)
        : enteredSecondNumber;

    double result;

    switch (operation) {
      case '+':
        result = a + b;
        break;
      case '−':
        result = a - b;
        break;
      case '×':
        result = a * b;
        break;
      case '÷':
        if (b == 0) {
          setState(() {
            display = 'Error';
            expression = '';
            firstNumber = null;
            exactCurrentValue = null;
            operation = null;
            startNewNumber = true;
          });

          _showMessage('تقسیم بر صفر امکان‌پذیر نیست');
          return;
        }

        result = a / b;
        break;
      default:
        return;
    }

    result = _roundInternal(result);
    final resultText = formatNumber(result);
    final calculationExpression =
        '${formatNumber(a)} $operation ${formatNumber(enteredSecondNumber)}${_currentOperandIsPercent ? '%' : ''}';

    history.add(
      SavedCalculation(
        name: 'محاسبه ${history.length + 1}',
        expression: calculationExpression,
        result: resultText,
        rawResult: result.toString(),
        dateTime: DateTime.now(),
      ),
    );

    historyIndex = history.length - 1;
    _saveHistory();

    setState(() {
      _isResultTransitioning = false;
      expression = '';
      display = resultText;
      exactCurrentValue = result;
      firstNumber = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
      _resultJustCalculated = true;
    });
  }

  void clearAll() {
    setState(() {
      _resultJustCalculated = false;
      display = '0';
      expression = '';
      firstNumber = null;
      exactCurrentValue = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void backspace() {
    setState(() {
      if (startNewNumber || display == 'Error') {
        display = '0';
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = true;
        return;
      }

      String raw = display.replaceAll(',', '');

      if (raw.length <= 1) {
        display = '0';
        return;
      }

      raw = raw.substring(0, raw.length - 1);

      display = raw.isEmpty || raw == '-' ? '0' : formatInput(raw);
      exactCurrentValue = null;
    });
  }

  void percent() {
    _resultJustCalculated = false;

    // وقتی عملوند دوم یک عملیات وارد شده، درصد باید نسبت به عملوند اول
    // محاسبه شود؛ خود عدد واردشده را نگه می‌داریم تا در خط Y با % دیده شود.
    if (firstNumber != null && operation != null) {
      if (startNewNumber || _currentOperandIsPercent) return;
      setState(() {
        _currentOperandIsPercent = true;
        startNewNumber = true;
      });
      return;
    }

    final value = exactCurrentValue ?? parseDisplay(display);
    setState(() {
      final result = _roundInternal(value / 100);
      display = formatNumber(result);
      exactCurrentValue = result;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  // ==========================================
  // دریافت مقدار از کاربر
  // ==========================================

  Future<double?> _askNumber(String label) async {
    final controller = TextEditingController();

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مقدار $label'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());

              if (value != null) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('تأیید'),
          ),
        ],
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _openPercentageDialog({required bool from}) async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final title = from
        ? '«آ»% از «ب» چقدر می‌شود؟'
        : '«آ»، چند درصد از «ب» است؟';
    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }
                if (!from && b == 0) {
                  calculatedResult = null;
                  errorText = 'مقدار B نمی‌تواند صفر باشد';
                  return;
                }
                final value = from ? (a / 100) * b : (a / b) * 100;
                calculatedResult = value.isFinite ? _roundInternal(value) : null;
              });
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: Text(title, textAlign: TextAlign.center),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      from
                          ? '${aController.text.trim().isEmpty ? '{آ}' : aController.text.trim()}% از عدد ${bController.text.trim().isEmpty ? '{ب}' : bController.text.trim()} برابر است با'
                          : '${aController.text.trim().isEmpty ? 'آ' : aController.text.trim()}، چند درصد از ${bController.text.trim().isEmpty ? 'ب' : bController.text.trim()} است؟',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits('${formatNumber(calculatedResult!)}${from ? '' : '%'}')),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن ورودی‌ها و نتیجه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null || aValue == null || bValue == null || !mounted) return;

    setState(() {
      _resultJustCalculated = false;
      expression = from
          ? '${formatNumber(aValue)}% از ${formatNumber(bValue)}'
          : '${formatNumber(aValue)}، چند درصد از ${formatNumber(bValue)} است؟';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }

  Future<void> percentageFrom() async {
    await _openPercentageDialog(from: true);
  }

  Future<void> percentageOf() async {
    await _openPercentageDialog(from: false);
  }

  // افزایش یا کاهش درصدی عدد آ
  Future<void> percentageIncreaseDecrease() async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;
    bool isIncrease = true;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }

                final percentageValue = (a * b) / 100;
                final value = isIncrease
                    ? a + percentageValue
                    : a - percentageValue;

                calculatedResult =
                    value.isFinite ? _roundInternal(value) : null;
                if (calculatedResult == null) {
                  errorText = 'مقادیر واردشده معتبر نیستند';
                }
              });
            }

            String description() {
              final aText = aController.text.trim().isEmpty
                  ? 'آ'
                  : aController.text.trim();
              final bText = bController.text.trim().isEmpty
                  ? 'ب'
                  : bController.text.trim();
              final action = isIncrease ? 'افزایش' : 'کاهش';
              return '$aText با $bText درصد $action برابر است با';
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: const Text(
                'افزایش یا کاهش درصدی',
                textAlign: TextAlign.center,
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits(formatNumber(calculatedResult!))),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    isIncrease = !isIncrease;
                    updateResult();
                  },
                  child: Text(isIncrease ? '+ مثبت' : '− منفی'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن محاسبه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null ||
        aValue == null ||
        bValue == null ||
        !mounted) {
      return;
    }

    setState(() {
      _resultJustCalculated = false;
      final action = isIncrease ? 'افزایش' : 'کاهش';
      expression =
          '${formatNumber(aValue)} با ${formatNumber(bValue)}٪ $action';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }


  // ==========================================
  // ذخیره محاسبه
  // ==========================================

  Future<void> saveCalculation() async {
    if (display == 'Error') {
      _showMessage('ابتدا یک محاسبه معتبر انجام دهید');
      return;
    }

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ذخیره محاسبه'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام محاسبه',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    saved.add(
      SavedCalculation(
        name: name,
        expression: expression.isEmpty ? display : expression,
        result: display,
        rawResult: (exactCurrentValue ?? parseDisplay(display)).toString(),
        dateTime: DateTime.now(),
      ),
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
    _showMessage('محاسبه ذخیره شد');
  }

  Future<void> editSaved(int index) async {
    if (index < 0 || index >= saved.length) return;

    final controller = TextEditingController(text: saved[index].name);

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ویرایش نام'),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام جدید',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    final old = saved[index];

    saved[index] = SavedCalculation(
      name: name,
      expression: old.expression,
      result: old.result,
      rawResult: old.rawResult,
      dateTime: old.dateTime,
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
  }

  void showSaved() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101317),
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: saved.isEmpty
                ? const Center(
                    child: Text('هنوز محاسبه‌ای ذخیره نشده است'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: saved.length,
                    itemBuilder: (context, index) {
                      final item = saved[index];

                      return Card(
                        child: ListTile(
                          title: Text(localizeDigits(item.name)),
                          subtitle: Text(
                            localizeDigits('${item.expression} = ${item.result}\n'
                            '${_formatDate(item.dateTime)}'),
                          ),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  editSaved(index);
                                },
                                icon: const Icon(Icons.edit),
                              ),
                              IconButton(
                                onPressed: () {
                                  saved.removeAt(index);
                                  _saveSavedCalculations();
                                  Navigator.pop(sheetContext);
                                  setState(() {});
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');

    return localizeDigits(
      '${date.year}/${two(date.month)}/${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}',
    );
  }

  // ==========================================
  // خروجی متنی
  // ==========================================

  void exportTxt() {
    if (saved.isEmpty) {
      _showMessage('موردی برای خروجی وجود ندارد');
      return;
    }

    final buffer = StringBuffer()
      ..writeln('ماشین حساب پیشرفته')
      ..writeln('======================');

    for (final item in saved) {
      buffer
        ..writeln('نام: ${item.name}')
        ..writeln('محاسبه: ${item.expression}')
        ..writeln('نتیجه: ${item.result}')
        ..writeln('تاریخ: ${_formatDate(item.dateTime)}')
        ..writeln('----------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    _showMessage('متن خروجی در کلیپ‌بورد کپی شد');
  }

  // ==========================================
  // پیمایش محاسبات قبلی
  // ==========================================

  void previousCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = history.length - 1;
      } else if (historyIndex > 0) {
        historyIndex--;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  void nextCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = 0;
      } else if (historyIndex < history.length - 1) {
        historyIndex++;
      } else {
        return;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  // ==========================================
  // تنظیم تعداد ارقام اعشار
  // ==========================================

  Future<void> chooseDecimalPlaces() async {
    int selected = decimalPlaces;
    bool selectedPersianDigits = usePersianDigits;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تعداد ارقام اعشار'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(localizeDigits('$selected رقم')),
              Slider(
                value: selected.toDouble(),
                min: 0,
                max: 10,
                divisions: 10,
                label: localizeDigits('$selected'),
                onChanged: (value) {
                  setDialogState(() {
                    selected = value.round();
                  });
                },
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'نحوه نمایش اعداد',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Expanded(
                      child: _digitModeButton(
                        label: 'English 123',
                        selected: !selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _digitModeButton(
                        label: 'فارسی ۱۲۳',
                        selected: selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأیید'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() {
        decimalPlaces = selected.clamp(0, 10).toInt();
        usePersianDigits = selectedPersianDigits;
        CalculatorDigitDisplay.usePersianDigits = selectedPersianDigits;
      });
      await _saveDecimalPlaces();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('calculator_use_persian_digits', usePersianDigits);
    }
  }

  Widget _digitModeButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? Colors.amber.withOpacity(0.18)
            : Colors.transparent,
        foregroundColor: selected ? Colors.amber : Colors.white,
        side: BorderSide(
          color: selected ? Colors.amber : Colors.white38,
          width: selected ? 1.5 : 1,
        ),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  // ==========================================
  // تنظیم رنگ‌ها
  // ==========================================

  Future<void> openColorSettings() async {
    await Navigator.pushNamed(context, '/colors');
    await CalculatorColors.load();

    if (mounted) {
      setState(() {});
    }
  }

  // ==========================================
  // عملیات دکمه‌های اختصاصی
  // ==========================================

  Map<String, VoidCallback> _createActions() {
    return {
      'CHECK قبلی': previousCalculation,
      'CHECK بعدی': nextCalculation,
      'تنظیم اعشار': chooseDecimalPlaces,
      'تنظیم رنگ‌ها': openColorSettings,
      'SAVE': saveCalculation,
      'TXT خروجی': exportTxt,
      'ذخیره‌ها': showSaved,
      'آ درصد از ب': percentageFrom,
      'آ چند درصد از ب': percentageOf,
      'افزایش/کاهش درصدی': percentageIncreaseDecrease,
      'فرمول‌ها': () {
        Navigator.pushNamed(context, '/formulas');
      },
      'درصد عدد جاری': percent,
      'پاک کردن نمایشگر': clearAll,
      'حذف رقم آخر': backspace,
      'محاسبه نتیجه': calculate,
    };
  }

  Future<void> openButtonsPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
        ),
      ),
    );

    await _loadSlots();
  }

  Future<void> chooseSlotButton(String slot) async {
    final selectedId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
          selectionMode: true,
        ),
      ),
    );

    if (selectedId == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('calculator_slot_$slot', selectedId);

    await _loadSlots();

    if (mounted) {
      _showMessage('عملکرد دکمه ${slot.toUpperCase()} تغییر کرد');
    }
  }

  Future<void> executeCustomButton(FormulaItem item) async {
    if (item.type == 'value') {
      final number = double.tryParse(item.value);

      if (number == null) {
        _showMessage('مقدار ثابت معتبر نیست');
        return;
      }

      setState(() {
        _resultJustCalculated = false;
        expression = item.name;
        display = formatNumber(number);
        exactCurrentValue = _roundInternal(number);
        startNewNumber = true;
      });

      return;
    }

    if (item.type == 'function') {
      if (item.value.startsWith('expression:')) {
        final formulaText = item.value.substring('expression:'.length).trim();
        final currentValue = exactCurrentValue ?? parseDisplay(display);
        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));
          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
            firstNumber = null;
            operation = null;
            _currentOperandIsPercent = false;
          });
        } catch (_) {
          _showMessage('عملیات دکمه قابل محاسبه نیست');
        }
        return;
      }

      switch (item.value) {
        case 'percent':
          percent();
          break;
        case 'clear':
          clearAll();
          break;
        case 'backspace':
          backspace();
          break;
        case 'equals':
          calculate();
          break;
        case 'previous':
          previousCalculation();
          break;
        case 'next':
          nextCalculation();
          break;
        case 'save':
          await saveCalculation();
          break;
        case 'showSaved':
          showSaved();
          break;
        case 'exportTxt':
          exportTxt();
          break;
        case 'percentageFrom':
          await percentageFrom();
          break;
        case 'percentageOf':
          await percentageOf();
          break;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
      }

      return;
    }

    if (item.type == 'formula') {
      final formulaText = item.value.trim();

      // اگر فرمول با یک عملگر شروع شود، عدد فعلی نمایشگر به‌عنوان
      // عملوند اول در نظر گرفته می‌شود؛ مثلاً *50 یعنی عدد فعلی × 50.
      final startsWithCurrentValueOperator =
          RegExp(r'^[+\-−*/×÷]').hasMatch(formulaText);

      if (startsWithCurrentValueOperator) {
        final currentValue = exactCurrentValue ?? parseDisplay(display);

        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));

          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
          });
        } catch (e) {
          _showMessage('فرمول قابل محاسبه نیست: $e');
        }
        return;
      }

      final variables = RegExp(r'\b[A-Za-z][A-Za-z0-9_]*\b')
          .allMatches(item.value)
          .map((m) => m.group(0)!)
          .where(
            (v) => !{'pi', 'e'}.contains(v.toLowerCase()),
          )
          .toSet()
          .toList();

      final values = <String, double>{};

      for (final variable in variables) {
        final value = await _askNumber(variable);

        if (value == null || !mounted) return;

        values[variable] = value;
      }

      try {
        final result = evaluateFormula(item.value, values);

        setState(() {
          _resultJustCalculated = false;
          expression = item.name;
          display = formatNumber(_roundInternal(result));
          exactCurrentValue = _roundInternal(result);
          startNewNumber = true;
        });
      } catch (e) {
        _showMessage('فرمول قابل محاسبه نیست: $e');
      }
    }
  }

  Future<void> tapSlot(String slot) async {
    final id = slots[slot] ?? '';

    if (id.isEmpty) {
      _showMessage('برای $slot هنوز دکمه‌ای اختصاص داده نشده است');
      return;
    }

    if (id.startsWith('builtin:')) {
      final label = id.substring('builtin:'.length);
      final actions = _createActions();

      final action = actions[label];

      if (action != null) {
        action();
        return;
      }

      switch (label) {
        case 'previous':
          previousCalculation();
          return;
        case 'next':
          nextCalculation();
          return;
        case 'decimal':
          await chooseDecimalPlaces();
          return;
        case 'colors':
          await openColorSettings();
          return;
        case 'percent':
          percent();
          return;
        case 'clear':
          clearAll();
          return;
        case 'backspace':
          backspace();
          return;
        case 'equals':
          calculate();
          return;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
          return;
      }
    }

    final items = await FormulaStorage.load();

    FormulaItem? selected;

    for (final item in items) {
      if (item.id == id) {
        selected = item;
        break;
      }
    }

    if (selected == null) {
      _showMessage('دکمه اختصاص‌یافته پیدا نشد');
      await _loadSlots();
      return;
    }

    await executeCustomButton(selected);
  }

  // ==========================================
  // پیام‌های برنامه
  // ==========================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textDirection: TextDirection.rtl,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ==========================================
  // ساخت دکمه عمومی
  // ==========================================

  Widget squareButton({
    required String text,
    required VoidCallback onPressed,
    required Color background,
    required Color textColor,
    double? fontSize,
    FontWeight fontWeight = FontWeight.w600,
    VoidCallback? onHold4Seconds,
    IconData? icon,
  }) {
    Timer? holdTimer;
    bool holdTriggered = false;

    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: buttonSpacing,
          vertical: buttonSpacing / 2,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            holdTriggered = false;
            if (buttonVibrationEnabled) {
              HapticFeedback.selectionClick();
            }

            if (onHold4Seconds != null) {
              holdTimer?.cancel();

              holdTimer = Timer(
                const Duration(seconds: 4),
                () {
                  holdTriggered = true;
                  onHold4Seconds();
                },
              );
            }
          },
          onTapUp: (_) {
            holdTimer?.cancel();

            if (!holdTriggered) {
              onPressed();
            }

            holdTriggered = false;
          },
          onTapCancel: () {
            holdTimer?.cancel();
            holdTriggered = false;
          },
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.72,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 1,
            ),
            child: icon == null
                ? Text(
                    localizeDigits(text),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: fontSize ?? buttonFontSize,
                      fontWeight: fontWeight,
                      fontFamily: selectedNumberFont,
                    ),
                  )
                : Icon(
                    icon,
                    color: textColor,
                    size: (fontSize ?? buttonFontSize) + 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // دکمه‌های اعداد
  // ==========================================

  Widget numberButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFF303030),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
    );
  }

  // ==========================================
  // دکمه‌های عملیات
  // ==========================================

  Widget operatorButton(
    String text,
    VoidCallback onPressed, {
    VoidCallback? onHold4Seconds,
    bool isSlotButton = false,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFFF9800),
      textColor: const Color(0xFFFFFFFF),
      // رنگ تمام دکمه‌های اختصاصی و عملگرها از دو تنظیم مشترک می‌آید.
      fontSize: isSlotButton
          ? (text.length > 5 ? 12 : 22)
          : buttonFontSize,
      fontWeight: FontWeight.bold,
      onHold4Seconds: onHold4Seconds,
    );
  }

  // ==========================================
  // دکمه‌های کمکی
  // ==========================================

  Widget utilityButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
    IconData? icon,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
      icon: icon,
    );
  }

  Widget buildRow(List<Widget> children) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  // جایگاه‌های اختصاصی ابزارهای جانبی؛ لمس برای اجرا و نگه‌داشتن برای انتخاب ابزار.
  Widget customSlotButton(String slot, {required bool operatorStyle}) {
    final label = slotNames[slot] ?? slot.toUpperCase();
    return squareButton(
      text: label,
      onPressed: () => tapSlot(slot),
      onHold4Seconds: () => chooseSlotButton(slot),
      background: operatorStyle
          ? const Color(0xFFFF9800)
          : const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: label.length > 5 ? 12 : buttonFontSize,
      fontWeight: FontWeight.bold,
    );
  }

  // ==========================================
  // نمایشگر ماشین‌حساب
  // ==========================================

  Widget buildDisplay() {
    final screenHeight = MediaQuery.of(context).size.height;
    final displayHeight =
        (screenHeight * displayHeightFactor).clamp(120.0, 300.0).toDouble();
    final liveOperationActive = firstNumber != null && operation != null;
    final expressionLine = liveOperationActive
        ? (_currentOperandIsPercent
            ? '$expression $display%'
            : (startNewNumber ? expression : '$expression $display'))
        : (expression.isEmpty ? display : expression);
    String liveResultText = '';
    if (liveOperationActive && (!startNewNumber || _currentOperandIsPercent)) {
      final enteredSecondNumber = parseDisplay(display);
      final secondNumber = _currentOperandIsPercent
          ? (operation == '+' || operation == '−'
              ? firstNumber! * enteredSecondNumber / 100
              : enteredSecondNumber / 100)
          : enteredSecondNumber;
      double? liveResult;
      switch (operation) {
        case '+':
          liveResult = firstNumber! + secondNumber;
          break;
        case '−':
          liveResult = firstNumber! - secondNumber;
          break;
        case '×':
          liveResult = firstNumber! * secondNumber;
          break;
        case '÷':
          if (secondNumber != 0) liveResult = firstNumber! / secondNumber;
          break;
      }
      if (liveResult != null) {
        liveResultText = formatNumber(_roundInternal(liveResult));
      }
    }

    return SizedBox(
      height: displayHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            SizedBox(
              height: 44,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: ReverseAnimation(_expressionFade),
                        child: SlideTransition(
                          position: _expressionSlide,
                          child: Text(
                            localizeDigits(expressionLine),
                            maxLines: 1,
                            softWrap: false,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            style: TextStyle(
                              color: Color(0xFFF4F4F4),
                              fontSize: 30,
                              fontWeight: FontWeight.w400,
                              fontFamily: selectedNumberFont,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(expressionLine),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: Color(0xFFF4F4F4),
                          fontSize: 30,
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
            SizedBox(
              height: 60,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: _resultFade,
                        child: Text(
                          localizeDigits(liveResultText),
                          maxLines: 1,
                          softWrap: false,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            color: const Color(0xFF858585),
                            fontSize: resultFontSize.clamp(24, 48),
                            fontWeight: FontWeight.w400,
                            fontFamily: selectedNumberFont,
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(liveResultText),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: const Color(0xFF858585),
                          fontSize: resultFontSize.clamp(24, 48),
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget topActionButton({
    required String label,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      constraints: const BoxConstraints(
        minWidth: 34,
        minHeight: 40,
      ),
    );
  }

  Widget buildCalculatorTab() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Column(
            children: [
              buildDisplay(),
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: topActionButton(
                            label: 'حذف رقم آخر',
                            onPressed: backspace,
                            icon: Icons.backspace_outlined,
                          ),
                        ),
                      ),
                      topActionButton(
                        label: 'تنظیمات رنگ‌ها',
                        onPressed: openColorSettings,
                        icon: Icons.settings,
                      ),
                      const SizedBox(width: 10),
                      topActionButton(
                        label: 'تاریخچه محاسبات',
                        onPressed: previousCalculation,
                        icon: Icons.history,
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'امکانات بیشتر',
                        icon: const Icon(Icons.more_horiz, color: Colors.white70),
                        onSelected: (value) {
                          if (value == 'next') nextCalculation();
                          if (value == 'decimal') chooseDecimalPlaces();
                          if (value == 'buttons') openButtonsPage();
                          if (value == 'layout') openLayoutSettings();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'next', child: Text('محاسبه بعدی')),
                          PopupMenuItem(value: 'decimal', child: Text('تنظیم اعشار')),
                          PopupMenuItem(value: 'buttons', child: Text('دکمه‌های جانبی')),
                          PopupMenuItem(value: 'layout', child: Text('اندازه نمایشگر و دکمه‌ها')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(
                    children: [
                      buildRow([
                        operatorButton('÷', () => selectOperator('÷')),
                        customSlotButton('a', operatorStyle: false),
                        utilityButton('%', percent),
                        customSlotButton('b', operatorStyle: true),
                      ]),
                      buildRow([
                        operatorButton('×', () => selectOperator('×')),
                        numberButton('1', () => inputNumber('1')),
                        numberButton('2', () => inputNumber('2')),
                        numberButton('3', () => inputNumber('3')),
                      ]),
                      buildRow([
                        operatorButton('−', () => selectOperator('−')),
                        numberButton('4', () => inputNumber('4')),
                        numberButton('5', () => inputNumber('5')),
                        numberButton('6', () => inputNumber('6')),
                      ]),
                      buildRow([
                        operatorButton('+', () => selectOperator('+')),
                        numberButton('7', () => inputNumber('7')),
                        numberButton('8', () => inputNumber('8')),
                        numberButton('9', () => inputNumber('9')),
                      ]),
                      buildRow([
                        utilityButton('AC', clearAll),
                        numberButton('.', inputDecimal),
                        numberButton('0', () => inputNumber('0')),
                        operatorButton('=', calculate),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> chooseNumberFont() async {
    const fonts = <String, String>{
      'PlayfairDisplay': 'Playfair Display',
      'RobotoMono': 'Roboto Mono',
      'NunitoSans': 'Nunito Sans',
      'SourceSans3': 'Source Sans 3',
      'Abel': 'Abel',
      'ABeeZee': 'ABeeZee',
      'AbrilFatface': 'Abril Fatface',
      'Acme': 'Acme',
      'Alata': 'Alata',
      'Alegreya': 'Alegreya',
      'Anton': 'Anton',
      'Archivo': 'Archivo',
      'Arimo': 'Arimo',
      'Arvo': 'Arvo',
      'Assistant': 'Assistant',
      'Barlow': 'Barlow',
      'BebasNeue': 'Bebas Neue',
      'Cabin': 'Cabin',
      'Comfortaa': 'Comfortaa',
      'CrimsonText': 'Crimson Text',
      'Dosis': 'Dosis',
      'Exo2': 'Exo 2',
      'FiraSans': 'Fira Sans',
      'IBMPlexMono': 'IBM Plex Mono',
      'Inconsolata': 'Inconsolata',
      'JosefinSans': 'Josefin Sans',
      'Kanit': 'Kanit',
      'Lato': 'Lato',
      'Lobster': 'Lobster',
      'Manrope': 'Manrope',
      'Montserrat': 'Montserrat',
      'OpenSans': 'Open Sans',
      'Oswald': 'Oswald',
      'Rajdhani': 'Rajdhani',
    };
    String selected = selectedNumberFont;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('انتخاب فونت اعداد'),
          content: SizedBox(
            width: 380,
            height: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: fonts.entries.map((entry) => RadioListTile<String>(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -2),
                  value: entry.key,
                  groupValue: selected,
                  title: Text(entry.value, style: TextStyle(fontFamily: entry.key)),
                  subtitle: Text('0123456789   25 + 10 = 35',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontFamily: entry.key, fontSize: 18)),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => selected = value);
                  },
                )).toList(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('اعمال فونت')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('calculator_number_font', result);
    if (!mounted) return;
    setState(() => selectedNumberFont = result);
  }

  Widget buildSettingsTab() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تنظیمات'),
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.font_download_outlined),
                title: const Text('فونت اعداد ماشین‌حساب'),
                subtitle: const Text('انتخاب فونت انگلیسی برای نمایشگر و دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseNumberFont,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('تعداد ارقام اعشار و شیوه نمایش اعداد'),
                subtitle: const Text('انتخاب دقت اعشار و ارقام فارسی یا انگلیسی'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseDecimalPlaces,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('تنظیم رنگ‌ها'),
                subtitle: const Text('تغییر رنگ اجزای برنامه'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openColorSettings,
              ),
            ),
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.vibration),
                title: const Text('لرزش کوتاه هنگام فشردن دکمه‌ها'),
                subtitle: const Text('برای دریافت بازخورد لمسی هنگام لمس دکمه‌های ماشین‌حساب'),
                value: buttonVibrationEnabled,
                onChanged: (value) async {
                  setState(() => buttonVibrationEnabled = value);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('buttonVibrationEnabled', value);
                },
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: const Text('اندازه نمایشگر و دکمه‌ها'),
                subtitle: const Text('تنظیم اندازه نمایشگر، نوشته‌ها و فاصله دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openLayoutSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = CalculatorColors.get('background');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: IndexedStack(
            index: _selectedTabIndex,
            children: [
              buildCalculatorTab(),
              buildSettingsTab(),
              CustomButtonsPage(
                actions: _createActions(),
                onCustomButton: executeCustomButton,
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTabIndex,
          onDestinationSelected: (index) {
            setState(() => _selectedTabIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calculate_outlined),
              selectedIcon: Icon(Icons.calculate),
              label: 'ماشین‌حساب',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'تنظیمات',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view),
              selectedIcon: Icon(Icons.functions),
              label: 'محاسبات جانبی',
            ),
          ],
        ),
      ),
    );
  }

}
), '');
    fixed = fixed.replaceFirst(RegExp(r'\.
  // ==========================================
  // ورود اعداد و عملیات اصلی
  // ==========================================

  void inputNumber(String value) {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = value;
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = false;
        return;
      }

      final raw = display.replaceAll(',', '');

      if (raw.replaceAll('.', '').length >= 20) return;

      display = formatInput(raw + value);
      exactCurrentValue = null;
    });
  }

  void inputDecimal() {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = '0.';
        _currentOperandIsPercent = false;
        startNewNumber = false;
      } else if (!display.contains('.')) {
        display += '.';
      }
      exactCurrentValue = null;
    });
  }

  void selectOperator(String op) {
    _resultJustCalculated = false;

    // اگر هنوز عدد دوم وارد نشده، فشار دوباره عملگر نباید محاسبه کند.
    // فقط عملگر انتخابی را جایگزین/تأیید می‌کنیم.
    // محاسبه زنجیره‌ای فقط وقتی انجام می‌شود که عدد دوم وارد شده باشد.
    if (firstNumber != null && operation != null &&
        (!startNewNumber || _currentOperandIsPercent)) {
      calculate();
    }

    final current = exactCurrentValue ?? parseDisplay(display);

    setState(() {
      firstNumber = current;
      operation = op;
      expression = '${formatNumber(current)} $op';
      exactCurrentValue = current;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void calculate() {
    // بعد از انجام یک محاسبه، فشار دوباره دکمه مساوی نباید همان عملیات را تکرار کند.
    if (_resultJustCalculated || firstNumber == null || operation == null) {
      return;
    }

    final a = firstNumber!;
    final enteredSecondNumber = parseDisplay(display);
    final b = _currentOperandIsPercent
        ? (operation == '+' || operation == '−'
            ? a * enteredSecondNumber / 100
            : enteredSecondNumber / 100)
        : enteredSecondNumber;

    double result;

    switch (operation) {
      case '+':
        result = a + b;
        break;
      case '−':
        result = a - b;
        break;
      case '×':
        result = a * b;
        break;
      case '÷':
        if (b == 0) {
          setState(() {
            display = 'Error';
            expression = '';
            firstNumber = null;
            exactCurrentValue = null;
            operation = null;
            startNewNumber = true;
          });

          _showMessage('تقسیم بر صفر امکان‌پذیر نیست');
          return;
        }

        result = a / b;
        break;
      default:
        return;
    }

    result = _roundInternal(result);
    final resultText = formatNumber(result);
    final calculationExpression =
        '${formatNumber(a)} $operation ${formatNumber(enteredSecondNumber)}${_currentOperandIsPercent ? '%' : ''}';

    history.add(
      SavedCalculation(
        name: 'محاسبه ${history.length + 1}',
        expression: calculationExpression,
        result: resultText,
        rawResult: result.toString(),
        dateTime: DateTime.now(),
      ),
    );

    historyIndex = history.length - 1;
    _saveHistory();

    setState(() {
      _isResultTransitioning = false;
      expression = '';
      display = resultText;
      exactCurrentValue = result;
      firstNumber = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
      _resultJustCalculated = true;
    });
  }

  void clearAll() {
    setState(() {
      _resultJustCalculated = false;
      display = '0';
      expression = '';
      firstNumber = null;
      exactCurrentValue = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void backspace() {
    setState(() {
      if (startNewNumber || display == 'Error') {
        display = '0';
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = true;
        return;
      }

      String raw = display.replaceAll(',', '');

      if (raw.length <= 1) {
        display = '0';
        return;
      }

      raw = raw.substring(0, raw.length - 1);

      display = raw.isEmpty || raw == '-' ? '0' : formatInput(raw);
      exactCurrentValue = null;
    });
  }

  void percent() {
    _resultJustCalculated = false;

    // وقتی عملوند دوم یک عملیات وارد شده، درصد باید نسبت به عملوند اول
    // محاسبه شود؛ خود عدد واردشده را نگه می‌داریم تا در خط Y با % دیده شود.
    if (firstNumber != null && operation != null) {
      if (startNewNumber || _currentOperandIsPercent) return;
      setState(() {
        _currentOperandIsPercent = true;
        startNewNumber = true;
      });
      return;
    }

    final value = exactCurrentValue ?? parseDisplay(display);
    setState(() {
      final result = _roundInternal(value / 100);
      display = formatNumber(result);
      exactCurrentValue = result;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  // ==========================================
  // دریافت مقدار از کاربر
  // ==========================================

  Future<double?> _askNumber(String label) async {
    final controller = TextEditingController();

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مقدار $label'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());

              if (value != null) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('تأیید'),
          ),
        ],
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _openPercentageDialog({required bool from}) async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final title = from
        ? '«آ»% از «ب» چقدر می‌شود؟'
        : '«آ»، چند درصد از «ب» است؟';
    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }
                if (!from && b == 0) {
                  calculatedResult = null;
                  errorText = 'مقدار B نمی‌تواند صفر باشد';
                  return;
                }
                final value = from ? (a / 100) * b : (a / b) * 100;
                calculatedResult = value.isFinite ? _roundInternal(value) : null;
              });
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: Text(title, textAlign: TextAlign.center),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      from
                          ? '${aController.text.trim().isEmpty ? '{آ}' : aController.text.trim()}% از عدد ${bController.text.trim().isEmpty ? '{ب}' : bController.text.trim()} برابر است با'
                          : '${aController.text.trim().isEmpty ? 'آ' : aController.text.trim()}، چند درصد از ${bController.text.trim().isEmpty ? 'ب' : bController.text.trim()} است؟',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits('${formatNumber(calculatedResult!)}${from ? '' : '%'}')),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن ورودی‌ها و نتیجه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null || aValue == null || bValue == null || !mounted) return;

    setState(() {
      _resultJustCalculated = false;
      expression = from
          ? '${formatNumber(aValue)}% از ${formatNumber(bValue)}'
          : '${formatNumber(aValue)}، چند درصد از ${formatNumber(bValue)} است؟';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }

  Future<void> percentageFrom() async {
    await _openPercentageDialog(from: true);
  }

  Future<void> percentageOf() async {
    await _openPercentageDialog(from: false);
  }

  // افزایش یا کاهش درصدی عدد آ
  Future<void> percentageIncreaseDecrease() async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;
    bool isIncrease = true;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }

                final percentageValue = (a * b) / 100;
                final value = isIncrease
                    ? a + percentageValue
                    : a - percentageValue;

                calculatedResult =
                    value.isFinite ? _roundInternal(value) : null;
                if (calculatedResult == null) {
                  errorText = 'مقادیر واردشده معتبر نیستند';
                }
              });
            }

            String description() {
              final aText = aController.text.trim().isEmpty
                  ? 'آ'
                  : aController.text.trim();
              final bText = bController.text.trim().isEmpty
                  ? 'ب'
                  : bController.text.trim();
              final action = isIncrease ? 'افزایش' : 'کاهش';
              return '$aText با $bText درصد $action برابر است با';
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: const Text(
                'افزایش یا کاهش درصدی',
                textAlign: TextAlign.center,
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits(formatNumber(calculatedResult!))),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    isIncrease = !isIncrease;
                    updateResult();
                  },
                  child: Text(isIncrease ? '+ مثبت' : '− منفی'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن محاسبه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null ||
        aValue == null ||
        bValue == null ||
        !mounted) {
      return;
    }

    setState(() {
      _resultJustCalculated = false;
      final action = isIncrease ? 'افزایش' : 'کاهش';
      expression =
          '${formatNumber(aValue)} با ${formatNumber(bValue)}٪ $action';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }


  // ==========================================
  // ذخیره محاسبه
  // ==========================================

  Future<void> saveCalculation() async {
    if (display == 'Error') {
      _showMessage('ابتدا یک محاسبه معتبر انجام دهید');
      return;
    }

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ذخیره محاسبه'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام محاسبه',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    saved.add(
      SavedCalculation(
        name: name,
        expression: expression.isEmpty ? display : expression,
        result: display,
        rawResult: (exactCurrentValue ?? parseDisplay(display)).toString(),
        dateTime: DateTime.now(),
      ),
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
    _showMessage('محاسبه ذخیره شد');
  }

  Future<void> editSaved(int index) async {
    if (index < 0 || index >= saved.length) return;

    final controller = TextEditingController(text: saved[index].name);

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ویرایش نام'),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام جدید',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    final old = saved[index];

    saved[index] = SavedCalculation(
      name: name,
      expression: old.expression,
      result: old.result,
      rawResult: old.rawResult,
      dateTime: old.dateTime,
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
  }

  void showSaved() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101317),
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: saved.isEmpty
                ? const Center(
                    child: Text('هنوز محاسبه‌ای ذخیره نشده است'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: saved.length,
                    itemBuilder: (context, index) {
                      final item = saved[index];

                      return Card(
                        child: ListTile(
                          title: Text(localizeDigits(item.name)),
                          subtitle: Text(
                            localizeDigits('${item.expression} = ${item.result}\n'
                            '${_formatDate(item.dateTime)}'),
                          ),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  editSaved(index);
                                },
                                icon: const Icon(Icons.edit),
                              ),
                              IconButton(
                                onPressed: () {
                                  saved.removeAt(index);
                                  _saveSavedCalculations();
                                  Navigator.pop(sheetContext);
                                  setState(() {});
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');

    return localizeDigits(
      '${date.year}/${two(date.month)}/${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}',
    );
  }

  // ==========================================
  // خروجی متنی
  // ==========================================

  void exportTxt() {
    if (saved.isEmpty) {
      _showMessage('موردی برای خروجی وجود ندارد');
      return;
    }

    final buffer = StringBuffer()
      ..writeln('ماشین حساب پیشرفته')
      ..writeln('======================');

    for (final item in saved) {
      buffer
        ..writeln('نام: ${item.name}')
        ..writeln('محاسبه: ${item.expression}')
        ..writeln('نتیجه: ${item.result}')
        ..writeln('تاریخ: ${_formatDate(item.dateTime)}')
        ..writeln('----------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    _showMessage('متن خروجی در کلیپ‌بورد کپی شد');
  }

  // ==========================================
  // پیمایش محاسبات قبلی
  // ==========================================

  void previousCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = history.length - 1;
      } else if (historyIndex > 0) {
        historyIndex--;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  void nextCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = 0;
      } else if (historyIndex < history.length - 1) {
        historyIndex++;
      } else {
        return;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  // ==========================================
  // تنظیم تعداد ارقام اعشار
  // ==========================================

  Future<void> chooseDecimalPlaces() async {
    int selected = decimalPlaces;
    bool selectedPersianDigits = usePersianDigits;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تعداد ارقام اعشار'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(localizeDigits('$selected رقم')),
              Slider(
                value: selected.toDouble(),
                min: 0,
                max: 10,
                divisions: 10,
                label: localizeDigits('$selected'),
                onChanged: (value) {
                  setDialogState(() {
                    selected = value.round();
                  });
                },
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'نحوه نمایش اعداد',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Expanded(
                      child: _digitModeButton(
                        label: 'English 123',
                        selected: !selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _digitModeButton(
                        label: 'فارسی ۱۲۳',
                        selected: selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأیید'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() {
        decimalPlaces = selected.clamp(0, 10).toInt();
        usePersianDigits = selectedPersianDigits;
        CalculatorDigitDisplay.usePersianDigits = selectedPersianDigits;
      });
      await _saveDecimalPlaces();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('calculator_use_persian_digits', usePersianDigits);
    }
  }

  Widget _digitModeButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? Colors.amber.withOpacity(0.18)
            : Colors.transparent,
        foregroundColor: selected ? Colors.amber : Colors.white,
        side: BorderSide(
          color: selected ? Colors.amber : Colors.white38,
          width: selected ? 1.5 : 1,
        ),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  // ==========================================
  // تنظیم رنگ‌ها
  // ==========================================

  Future<void> openColorSettings() async {
    await Navigator.pushNamed(context, '/colors');
    await CalculatorColors.load();

    if (mounted) {
      setState(() {});
    }
  }

  // ==========================================
  // عملیات دکمه‌های اختصاصی
  // ==========================================

  Map<String, VoidCallback> _createActions() {
    return {
      'CHECK قبلی': previousCalculation,
      'CHECK بعدی': nextCalculation,
      'تنظیم اعشار': chooseDecimalPlaces,
      'تنظیم رنگ‌ها': openColorSettings,
      'SAVE': saveCalculation,
      'TXT خروجی': exportTxt,
      'ذخیره‌ها': showSaved,
      'آ درصد از ب': percentageFrom,
      'آ چند درصد از ب': percentageOf,
      'افزایش/کاهش درصدی': percentageIncreaseDecrease,
      'فرمول‌ها': () {
        Navigator.pushNamed(context, '/formulas');
      },
      'درصد عدد جاری': percent,
      'پاک کردن نمایشگر': clearAll,
      'حذف رقم آخر': backspace,
      'محاسبه نتیجه': calculate,
    };
  }

  Future<void> openButtonsPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
        ),
      ),
    );

    await _loadSlots();
  }

  Future<void> chooseSlotButton(String slot) async {
    final selectedId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
          selectionMode: true,
        ),
      ),
    );

    if (selectedId == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('calculator_slot_$slot', selectedId);

    await _loadSlots();

    if (mounted) {
      _showMessage('عملکرد دکمه ${slot.toUpperCase()} تغییر کرد');
    }
  }

  Future<void> executeCustomButton(FormulaItem item) async {
    if (item.type == 'value') {
      final number = double.tryParse(item.value);

      if (number == null) {
        _showMessage('مقدار ثابت معتبر نیست');
        return;
      }

      setState(() {
        _resultJustCalculated = false;
        expression = item.name;
        display = formatNumber(number);
        exactCurrentValue = _roundInternal(number);
        startNewNumber = true;
      });

      return;
    }

    if (item.type == 'function') {
      if (item.value.startsWith('expression:')) {
        final formulaText = item.value.substring('expression:'.length).trim();
        final currentValue = exactCurrentValue ?? parseDisplay(display);
        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));
          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
            firstNumber = null;
            operation = null;
            _currentOperandIsPercent = false;
          });
        } catch (_) {
          _showMessage('عملیات دکمه قابل محاسبه نیست');
        }
        return;
      }

      switch (item.value) {
        case 'percent':
          percent();
          break;
        case 'clear':
          clearAll();
          break;
        case 'backspace':
          backspace();
          break;
        case 'equals':
          calculate();
          break;
        case 'previous':
          previousCalculation();
          break;
        case 'next':
          nextCalculation();
          break;
        case 'save':
          await saveCalculation();
          break;
        case 'showSaved':
          showSaved();
          break;
        case 'exportTxt':
          exportTxt();
          break;
        case 'percentageFrom':
          await percentageFrom();
          break;
        case 'percentageOf':
          await percentageOf();
          break;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
      }

      return;
    }

    if (item.type == 'formula') {
      final formulaText = item.value.trim();

      // اگر فرمول با یک عملگر شروع شود، عدد فعلی نمایشگر به‌عنوان
      // عملوند اول در نظر گرفته می‌شود؛ مثلاً *50 یعنی عدد فعلی × 50.
      final startsWithCurrentValueOperator =
          RegExp(r'^[+\-−*/×÷]').hasMatch(formulaText);

      if (startsWithCurrentValueOperator) {
        final currentValue = exactCurrentValue ?? parseDisplay(display);

        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));

          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
          });
        } catch (e) {
          _showMessage('فرمول قابل محاسبه نیست: $e');
        }
        return;
      }

      final variables = RegExp(r'\b[A-Za-z][A-Za-z0-9_]*\b')
          .allMatches(item.value)
          .map((m) => m.group(0)!)
          .where(
            (v) => !{'pi', 'e'}.contains(v.toLowerCase()),
          )
          .toSet()
          .toList();

      final values = <String, double>{};

      for (final variable in variables) {
        final value = await _askNumber(variable);

        if (value == null || !mounted) return;

        values[variable] = value;
      }

      try {
        final result = evaluateFormula(item.value, values);

        setState(() {
          _resultJustCalculated = false;
          expression = item.name;
          display = formatNumber(_roundInternal(result));
          exactCurrentValue = _roundInternal(result);
          startNewNumber = true;
        });
      } catch (e) {
        _showMessage('فرمول قابل محاسبه نیست: $e');
      }
    }
  }

  Future<void> tapSlot(String slot) async {
    final id = slots[slot] ?? '';

    if (id.isEmpty) {
      _showMessage('برای $slot هنوز دکمه‌ای اختصاص داده نشده است');
      return;
    }

    if (id.startsWith('builtin:')) {
      final label = id.substring('builtin:'.length);
      final actions = _createActions();

      final action = actions[label];

      if (action != null) {
        action();
        return;
      }

      switch (label) {
        case 'previous':
          previousCalculation();
          return;
        case 'next':
          nextCalculation();
          return;
        case 'decimal':
          await chooseDecimalPlaces();
          return;
        case 'colors':
          await openColorSettings();
          return;
        case 'percent':
          percent();
          return;
        case 'clear':
          clearAll();
          return;
        case 'backspace':
          backspace();
          return;
        case 'equals':
          calculate();
          return;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
          return;
      }
    }

    final items = await FormulaStorage.load();

    FormulaItem? selected;

    for (final item in items) {
      if (item.id == id) {
        selected = item;
        break;
      }
    }

    if (selected == null) {
      _showMessage('دکمه اختصاص‌یافته پیدا نشد');
      await _loadSlots();
      return;
    }

    await executeCustomButton(selected);
  }

  // ==========================================
  // پیام‌های برنامه
  // ==========================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textDirection: TextDirection.rtl,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ==========================================
  // ساخت دکمه عمومی
  // ==========================================

  Widget squareButton({
    required String text,
    required VoidCallback onPressed,
    required Color background,
    required Color textColor,
    double? fontSize,
    FontWeight fontWeight = FontWeight.w600,
    VoidCallback? onHold4Seconds,
    IconData? icon,
  }) {
    Timer? holdTimer;
    bool holdTriggered = false;

    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: buttonSpacing,
          vertical: buttonSpacing / 2,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            holdTriggered = false;
            if (buttonVibrationEnabled) {
              HapticFeedback.selectionClick();
            }

            if (onHold4Seconds != null) {
              holdTimer?.cancel();

              holdTimer = Timer(
                const Duration(seconds: 4),
                () {
                  holdTriggered = true;
                  onHold4Seconds();
                },
              );
            }
          },
          onTapUp: (_) {
            holdTimer?.cancel();

            if (!holdTriggered) {
              onPressed();
            }

            holdTriggered = false;
          },
          onTapCancel: () {
            holdTimer?.cancel();
            holdTriggered = false;
          },
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.72,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 1,
            ),
            child: icon == null
                ? Text(
                    localizeDigits(text),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: fontSize ?? buttonFontSize,
                      fontWeight: fontWeight,
                      fontFamily: selectedNumberFont,
                    ),
                  )
                : Icon(
                    icon,
                    color: textColor,
                    size: (fontSize ?? buttonFontSize) + 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // دکمه‌های اعداد
  // ==========================================

  Widget numberButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFF303030),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
    );
  }

  // ==========================================
  // دکمه‌های عملیات
  // ==========================================

  Widget operatorButton(
    String text,
    VoidCallback onPressed, {
    VoidCallback? onHold4Seconds,
    bool isSlotButton = false,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFFF9800),
      textColor: const Color(0xFFFFFFFF),
      // رنگ تمام دکمه‌های اختصاصی و عملگرها از دو تنظیم مشترک می‌آید.
      fontSize: isSlotButton
          ? (text.length > 5 ? 12 : 22)
          : buttonFontSize,
      fontWeight: FontWeight.bold,
      onHold4Seconds: onHold4Seconds,
    );
  }

  // ==========================================
  // دکمه‌های کمکی
  // ==========================================

  Widget utilityButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
    IconData? icon,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
      icon: icon,
    );
  }

  Widget buildRow(List<Widget> children) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  // جایگاه‌های اختصاصی ابزارهای جانبی؛ لمس برای اجرا و نگه‌داشتن برای انتخاب ابزار.
  Widget customSlotButton(String slot, {required bool operatorStyle}) {
    final label = slotNames[slot] ?? slot.toUpperCase();
    return squareButton(
      text: label,
      onPressed: () => tapSlot(slot),
      onHold4Seconds: () => chooseSlotButton(slot),
      background: operatorStyle
          ? const Color(0xFFFF9800)
          : const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: label.length > 5 ? 12 : buttonFontSize,
      fontWeight: FontWeight.bold,
    );
  }

  // ==========================================
  // نمایشگر ماشین‌حساب
  // ==========================================

  Widget buildDisplay() {
    final screenHeight = MediaQuery.of(context).size.height;
    final displayHeight =
        (screenHeight * displayHeightFactor).clamp(120.0, 300.0).toDouble();
    final liveOperationActive = firstNumber != null && operation != null;
    final expressionLine = liveOperationActive
        ? (_currentOperandIsPercent
            ? '$expression $display%'
            : (startNewNumber ? expression : '$expression $display'))
        : (expression.isEmpty ? display : expression);
    String liveResultText = '';
    if (liveOperationActive && (!startNewNumber || _currentOperandIsPercent)) {
      final enteredSecondNumber = parseDisplay(display);
      final secondNumber = _currentOperandIsPercent
          ? (operation == '+' || operation == '−'
              ? firstNumber! * enteredSecondNumber / 100
              : enteredSecondNumber / 100)
          : enteredSecondNumber;
      double? liveResult;
      switch (operation) {
        case '+':
          liveResult = firstNumber! + secondNumber;
          break;
        case '−':
          liveResult = firstNumber! - secondNumber;
          break;
        case '×':
          liveResult = firstNumber! * secondNumber;
          break;
        case '÷':
          if (secondNumber != 0) liveResult = firstNumber! / secondNumber;
          break;
      }
      if (liveResult != null) {
        liveResultText = formatNumber(_roundInternal(liveResult));
      }
    }

    return SizedBox(
      height: displayHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            SizedBox(
              height: 44,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: ReverseAnimation(_expressionFade),
                        child: SlideTransition(
                          position: _expressionSlide,
                          child: Text(
                            localizeDigits(expressionLine),
                            maxLines: 1,
                            softWrap: false,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            style: TextStyle(
                              color: Color(0xFFF4F4F4),
                              fontSize: 30,
                              fontWeight: FontWeight.w400,
                              fontFamily: selectedNumberFont,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(expressionLine),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: Color(0xFFF4F4F4),
                          fontSize: 30,
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
            SizedBox(
              height: 60,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: _resultFade,
                        child: Text(
                          localizeDigits(liveResultText),
                          maxLines: 1,
                          softWrap: false,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            color: const Color(0xFF858585),
                            fontSize: resultFontSize.clamp(24, 48),
                            fontWeight: FontWeight.w400,
                            fontFamily: selectedNumberFont,
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(liveResultText),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: const Color(0xFF858585),
                          fontSize: resultFontSize.clamp(24, 48),
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget topActionButton({
    required String label,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      constraints: const BoxConstraints(
        minWidth: 34,
        minHeight: 40,
      ),
    );
  }

  Widget buildCalculatorTab() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Column(
            children: [
              buildDisplay(),
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: topActionButton(
                            label: 'حذف رقم آخر',
                            onPressed: backspace,
                            icon: Icons.backspace_outlined,
                          ),
                        ),
                      ),
                      topActionButton(
                        label: 'تنظیمات رنگ‌ها',
                        onPressed: openColorSettings,
                        icon: Icons.settings,
                      ),
                      const SizedBox(width: 10),
                      topActionButton(
                        label: 'تاریخچه محاسبات',
                        onPressed: previousCalculation,
                        icon: Icons.history,
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'امکانات بیشتر',
                        icon: const Icon(Icons.more_horiz, color: Colors.white70),
                        onSelected: (value) {
                          if (value == 'next') nextCalculation();
                          if (value == 'decimal') chooseDecimalPlaces();
                          if (value == 'buttons') openButtonsPage();
                          if (value == 'layout') openLayoutSettings();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'next', child: Text('محاسبه بعدی')),
                          PopupMenuItem(value: 'decimal', child: Text('تنظیم اعشار')),
                          PopupMenuItem(value: 'buttons', child: Text('دکمه‌های جانبی')),
                          PopupMenuItem(value: 'layout', child: Text('اندازه نمایشگر و دکمه‌ها')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(
                    children: [
                      buildRow([
                        operatorButton('÷', () => selectOperator('÷')),
                        customSlotButton('a', operatorStyle: false),
                        utilityButton('%', percent),
                        customSlotButton('b', operatorStyle: true),
                      ]),
                      buildRow([
                        operatorButton('×', () => selectOperator('×')),
                        numberButton('1', () => inputNumber('1')),
                        numberButton('2', () => inputNumber('2')),
                        numberButton('3', () => inputNumber('3')),
                      ]),
                      buildRow([
                        operatorButton('−', () => selectOperator('−')),
                        numberButton('4', () => inputNumber('4')),
                        numberButton('5', () => inputNumber('5')),
                        numberButton('6', () => inputNumber('6')),
                      ]),
                      buildRow([
                        operatorButton('+', () => selectOperator('+')),
                        numberButton('7', () => inputNumber('7')),
                        numberButton('8', () => inputNumber('8')),
                        numberButton('9', () => inputNumber('9')),
                      ]),
                      buildRow([
                        utilityButton('AC', clearAll),
                        numberButton('.', inputDecimal),
                        numberButton('0', () => inputNumber('0')),
                        operatorButton('=', calculate),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> chooseNumberFont() async {
    const fonts = <String, String>{
      'PlayfairDisplay': 'Playfair Display',
      'RobotoMono': 'Roboto Mono',
      'NunitoSans': 'Nunito Sans',
      'SourceSans3': 'Source Sans 3',
      'Abel': 'Abel',
      'ABeeZee': 'ABeeZee',
      'AbrilFatface': 'Abril Fatface',
      'Acme': 'Acme',
      'Alata': 'Alata',
      'Alegreya': 'Alegreya',
      'Anton': 'Anton',
      'Archivo': 'Archivo',
      'Arimo': 'Arimo',
      'Arvo': 'Arvo',
      'Assistant': 'Assistant',
      'Barlow': 'Barlow',
      'BebasNeue': 'Bebas Neue',
      'Cabin': 'Cabin',
      'Comfortaa': 'Comfortaa',
      'CrimsonText': 'Crimson Text',
      'Dosis': 'Dosis',
      'Exo2': 'Exo 2',
      'FiraSans': 'Fira Sans',
      'IBMPlexMono': 'IBM Plex Mono',
      'Inconsolata': 'Inconsolata',
      'JosefinSans': 'Josefin Sans',
      'Kanit': 'Kanit',
      'Lato': 'Lato',
      'Lobster': 'Lobster',
      'Manrope': 'Manrope',
      'Montserrat': 'Montserrat',
      'OpenSans': 'Open Sans',
      'Oswald': 'Oswald',
      'Rajdhani': 'Rajdhani',
    };
    String selected = selectedNumberFont;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('انتخاب فونت اعداد'),
          content: SizedBox(
            width: 380,
            height: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: fonts.entries.map((entry) => RadioListTile<String>(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -2),
                  value: entry.key,
                  groupValue: selected,
                  title: Text(entry.value, style: TextStyle(fontFamily: entry.key)),
                  subtitle: Text('0123456789   25 + 10 = 35',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontFamily: entry.key, fontSize: 18)),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => selected = value);
                  },
                )).toList(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('اعمال فونت')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('calculator_number_font', result);
    if (!mounted) return;
    setState(() => selectedNumberFont = result);
  }

  Widget buildSettingsTab() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تنظیمات'),
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.font_download_outlined),
                title: const Text('فونت اعداد ماشین‌حساب'),
                subtitle: const Text('انتخاب فونت انگلیسی برای نمایشگر و دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseNumberFont,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('تعداد ارقام اعشار و شیوه نمایش اعداد'),
                subtitle: const Text('انتخاب دقت اعشار و ارقام فارسی یا انگلیسی'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseDecimalPlaces,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('تنظیم رنگ‌ها'),
                subtitle: const Text('تغییر رنگ اجزای برنامه'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openColorSettings,
              ),
            ),
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.vibration),
                title: const Text('لرزش کوتاه هنگام فشردن دکمه‌ها'),
                subtitle: const Text('برای دریافت بازخورد لمسی هنگام لمس دکمه‌های ماشین‌حساب'),
                value: buttonVibrationEnabled,
                onChanged: (value) async {
                  setState(() => buttonVibrationEnabled = value);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('buttonVibrationEnabled', value);
                },
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: const Text('اندازه نمایشگر و دکمه‌ها'),
                subtitle: const Text('تنظیم اندازه نمایشگر، نوشته‌ها و فاصله دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openLayoutSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = CalculatorColors.get('background');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: IndexedStack(
            index: _selectedTabIndex,
            children: [
              buildCalculatorTab(),
              buildSettingsTab(),
              CustomButtonsPage(
                actions: _createActions(),
                onCustomButton: executeCustomButton,
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTabIndex,
          onDestinationSelected: (index) {
            setState(() => _selectedTabIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calculate_outlined),
              selectedIcon: Icon(Icons.calculate),
              label: 'ماشین‌حساب',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'تنظیمات',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view),
              selectedIcon: Icon(Icons.functions),
              label: 'محاسبات جانبی',
            ),
          ],
        ),
      ),
    );
  }

}
), '');
    return formatInput(fixed);
  }

  // ==========================================
  // ورود اعداد و عملیات اصلی
  // ==========================================

  void inputNumber(String value) {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = value;
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = false;
        return;
      }

      final raw = display.replaceAll(',', '');

      if (raw.replaceAll('.', '').length >= 20) return;

      display = formatInput(raw + value);
      exactCurrentValue = null;
    });
  }

  void inputDecimal() {
    setState(() {
      _resultJustCalculated = false;
      if (startNewNumber || display == 'Error') {
        display = '0.';
        _currentOperandIsPercent = false;
        startNewNumber = false;
      } else if (!display.contains('.')) {
        display += '.';
      }
      exactCurrentValue = null;
    });
  }

  void selectOperator(String op) {
    _resultJustCalculated = false;

    // اگر هنوز عدد دوم وارد نشده، فشار دوباره عملگر نباید محاسبه کند.
    // فقط عملگر انتخابی را جایگزین/تأیید می‌کنیم.
    // محاسبه زنجیره‌ای فقط وقتی انجام می‌شود که عدد دوم وارد شده باشد.
    if (firstNumber != null && operation != null &&
        (!startNewNumber || _currentOperandIsPercent)) {
      calculate();
    }

    final current = exactCurrentValue ?? parseDisplay(display);

    setState(() {
      firstNumber = current;
      operation = op;
      expression = '${formatNumber(current)} $op';
      exactCurrentValue = current;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void calculate() {
    // بعد از انجام یک محاسبه، فشار دوباره دکمه مساوی نباید همان عملیات را تکرار کند.
    if (_resultJustCalculated || firstNumber == null || operation == null) {
      return;
    }

    final a = firstNumber!;
    final enteredSecondNumber = parseDisplay(display);
    final b = _currentOperandIsPercent
        ? (operation == '+' || operation == '−'
            ? a * enteredSecondNumber / 100
            : enteredSecondNumber / 100)
        : enteredSecondNumber;

    double result;

    switch (operation) {
      case '+':
        result = a + b;
        break;
      case '−':
        result = a - b;
        break;
      case '×':
        result = a * b;
        break;
      case '÷':
        if (b == 0) {
          setState(() {
            display = 'Error';
            expression = '';
            firstNumber = null;
            exactCurrentValue = null;
            operation = null;
            startNewNumber = true;
          });

          _showMessage('تقسیم بر صفر امکان‌پذیر نیست');
          return;
        }

        result = a / b;
        break;
      default:
        return;
    }

    result = _roundInternal(result);
    final resultText = formatNumber(result);
    final calculationExpression =
        '${formatNumber(a)} $operation ${formatNumber(enteredSecondNumber)}${_currentOperandIsPercent ? '%' : ''}';

    history.add(
      SavedCalculation(
        name: 'محاسبه ${history.length + 1}',
        expression: calculationExpression,
        result: resultText,
        rawResult: result.toString(),
        dateTime: DateTime.now(),
      ),
    );

    historyIndex = history.length - 1;
    _saveHistory();

    setState(() {
      _isResultTransitioning = false;
      expression = '';
      display = resultText;
      exactCurrentValue = result;
      firstNumber = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
      _resultJustCalculated = true;
    });
  }

  void clearAll() {
    setState(() {
      _resultJustCalculated = false;
      display = '0';
      expression = '';
      firstNumber = null;
      exactCurrentValue = null;
      operation = null;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  void backspace() {
    setState(() {
      if (startNewNumber || display == 'Error') {
        display = '0';
        exactCurrentValue = null;
        _currentOperandIsPercent = false;
        startNewNumber = true;
        return;
      }

      String raw = display.replaceAll(',', '');

      if (raw.length <= 1) {
        display = '0';
        return;
      }

      raw = raw.substring(0, raw.length - 1);

      display = raw.isEmpty || raw == '-' ? '0' : formatInput(raw);
      exactCurrentValue = null;
    });
  }

  void percent() {
    _resultJustCalculated = false;

    // وقتی عملوند دوم یک عملیات وارد شده، درصد باید نسبت به عملوند اول
    // محاسبه شود؛ خود عدد واردشده را نگه می‌داریم تا در خط Y با % دیده شود.
    if (firstNumber != null && operation != null) {
      if (startNewNumber || _currentOperandIsPercent) return;
      setState(() {
        _currentOperandIsPercent = true;
        startNewNumber = true;
      });
      return;
    }

    final value = exactCurrentValue ?? parseDisplay(display);
    setState(() {
      final result = _roundInternal(value / 100);
      display = formatNumber(result);
      exactCurrentValue = result;
      _currentOperandIsPercent = false;
      startNewNumber = true;
    });
  }

  // ==========================================
  // دریافت مقدار از کاربر
  // ==========================================

  Future<double?> _askNumber(String label) async {
    final controller = TextEditingController();

    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مقدار $label'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());

              if (value != null) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('تأیید'),
          ),
        ],
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _openPercentageDialog({required bool from}) async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final title = from
        ? '«آ»% از «ب» چقدر می‌شود؟'
        : '«آ»، چند درصد از «ب» است؟';
    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }
                if (!from && b == 0) {
                  calculatedResult = null;
                  errorText = 'مقدار B نمی‌تواند صفر باشد';
                  return;
                }
                final value = from ? (a / 100) * b : (a / b) * 100;
                calculatedResult = value.isFinite ? _roundInternal(value) : null;
              });
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: Text(title, textAlign: TextAlign.center),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      from
                          ? '${aController.text.trim().isEmpty ? '{آ}' : aController.text.trim()}% از عدد ${bController.text.trim().isEmpty ? '{ب}' : bController.text.trim()} برابر است با'
                          : '${aController.text.trim().isEmpty ? 'آ' : aController.text.trim()}، چند درصد از ${bController.text.trim().isEmpty ? 'ب' : bController.text.trim()} است؟',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits('${formatNumber(calculatedResult!)}${from ? '' : '%'}')),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن ورودی‌ها و نتیجه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null || aValue == null || bValue == null || !mounted) return;

    setState(() {
      _resultJustCalculated = false;
      expression = from
          ? '${formatNumber(aValue)}% از ${formatNumber(bValue)}'
          : '${formatNumber(aValue)}، چند درصد از ${formatNumber(bValue)} است؟';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }

  Future<void> percentageFrom() async {
    await _openPercentageDialog(from: true);
  }

  Future<void> percentageOf() async {
    await _openPercentageDialog(from: false);
  }

  // افزایش یا کاهش درصدی عدد آ
  Future<void> percentageIncreaseDecrease() async {
    final aController = TextEditingController();
    final bController = TextEditingController();
    double? calculatedResult;
    String? errorText;
    bool isIncrease = true;

    double? readNumber(String value) {
      final normalized = CalculatorDigitDisplay.format(value.trim(), false);
      return double.tryParse(normalized.replaceAll(',', ''));
    }

    final dialogResult = await showDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            void updateResult() {
              final a = readNumber(aController.text);
              final b = readNumber(bController.text);

              setDialogState(() {
                errorText = null;
                if (a == null || b == null) {
                  calculatedResult = null;
                  return;
                }

                final percentageValue = (a * b) / 100;
                final value = isIncrease
                    ? a + percentageValue
                    : a - percentageValue;

                calculatedResult =
                    value.isFinite ? _roundInternal(value) : null;
                if (calculatedResult == null) {
                  errorText = 'مقادیر واردشده معتبر نیستند';
                }
              });
            }

            String description() {
              final aText = aController.text.trim().isEmpty
                  ? 'آ'
                  : aController.text.trim();
              final bText = bController.text.trim().isEmpty
                  ? 'ب'
                  : bController.text.trim();
              final action = isIncrease ? 'افزایش' : 'کاهش';
              return '$aText با $bText درصد $action برابر است با';
            }

            Widget buildPercentageInput(
              String label,
              TextEditingController controller, {
              bool autofocus = false,
            }) {
              return Row(
                textDirection: TextDirection.rtl,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      autofocus: autofocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      onChanged: (value) {
                        final localized = CalculatorDigitDisplay.format(value, true);
                        if (localized != value) {
                          final offset = controller.selection.baseOffset
                              .clamp(0, localized.length)
                              .toInt();
                          controller.value = TextEditingValue(
                            text: localized,
                            selection: TextSelection.collapsed(offset: offset),
                            composing: TextRange.empty,
                          );
                        }
                        updateResult();
                      },
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        enabledBorder: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return AlertDialog(
              title: const Text(
                'افزایش یا کاهش درصدی',
                textAlign: TextAlign.center,
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildPercentageInput('آ', aController, autofocus: true),
                    const SizedBox(height: 12),
                    buildPercentageInput('ب', bController),
                    const SizedBox(height: 14),
                    Text(
                      localizeDigits(description()),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'نتیجه',
                            style: TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            errorText ??
                                (calculatedResult == null
                                    ? '—'
                                    : localizeDigits(formatNumber(calculatedResult!))),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: errorText == null
                                  ? Colors.amber
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    isIncrease = !isIncrease;
                    updateResult();
                  },
                  child: Text(isIncrease ? '+ مثبت' : '− منفی'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'پاک کردن محاسبه',
                      onPressed: () {
                        aController.clear();
                        bController.clear();
                        setDialogState(() {
                          calculatedResult = null;
                          errorText = null;
                        });
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('بستن'),
                    ),
                    ElevatedButton(
                      onPressed: calculatedResult == null || errorText != null
                          ? null
                          : () => Navigator.pop(dialogContext, calculatedResult),
                      child: const Text('اعمال نتیجه'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );

    final aValue = readNumber(aController.text);
    final bValue = readNumber(bController.text);
    aController.dispose();
    bController.dispose();

    if (dialogResult == null ||
        aValue == null ||
        bValue == null ||
        !mounted) {
      return;
    }

    setState(() {
      _resultJustCalculated = false;
      final action = isIncrease ? 'افزایش' : 'کاهش';
      expression =
          '${formatNumber(aValue)} با ${formatNumber(bValue)}٪ $action';
      display = formatNumber(dialogResult);
      exactCurrentValue = dialogResult;
      startNewNumber = true;
    });
  }


  // ==========================================
  // ذخیره محاسبه
  // ==========================================

  Future<void> saveCalculation() async {
    if (display == 'Error') {
      _showMessage('ابتدا یک محاسبه معتبر انجام دهید');
      return;
    }

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ذخیره محاسبه'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام محاسبه',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    saved.add(
      SavedCalculation(
        name: name,
        expression: expression.isEmpty ? display : expression,
        result: display,
        rawResult: (exactCurrentValue ?? parseDisplay(display)).toString(),
        dateTime: DateTime.now(),
      ),
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
    _showMessage('محاسبه ذخیره شد');
  }

  Future<void> editSaved(int index) async {
    if (index < 0 || index >= saved.length) return;

    final controller = TextEditingController(text: saved[index].name);

    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ویرایش نام'),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.rtl,
          decoration: const InputDecoration(
            labelText: 'نام جدید',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = controller.text.trim();

              if (value.isNotEmpty) {
                Navigator.pop(ctx, value);
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || !mounted) return;

    final old = saved[index];

    saved[index] = SavedCalculation(
      name: name,
      expression: old.expression,
      result: old.result,
      rawResult: old.rawResult,
      dateTime: old.dateTime,
    );

    await _saveSavedCalculations();
    if (!mounted) return;
    setState(() {});
  }

  void showSaved() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101317),
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.75,
            child: saved.isEmpty
                ? const Center(
                    child: Text('هنوز محاسبه‌ای ذخیره نشده است'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: saved.length,
                    itemBuilder: (context, index) {
                      final item = saved[index];

                      return Card(
                        child: ListTile(
                          title: Text(localizeDigits(item.name)),
                          subtitle: Text(
                            localizeDigits('${item.expression} = ${item.result}\n'
                            '${_formatDate(item.dateTime)}'),
                          ),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(sheetContext);
                                  editSaved(index);
                                },
                                icon: const Icon(Icons.edit),
                              ),
                              IconButton(
                                onPressed: () {
                                  saved.removeAt(index);
                                  _saveSavedCalculations();
                                  Navigator.pop(sheetContext);
                                  setState(() {});
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');

    return localizeDigits(
      '${date.year}/${two(date.month)}/${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}',
    );
  }

  // ==========================================
  // خروجی متنی
  // ==========================================

  void exportTxt() {
    if (saved.isEmpty) {
      _showMessage('موردی برای خروجی وجود ندارد');
      return;
    }

    final buffer = StringBuffer()
      ..writeln('ماشین حساب پیشرفته')
      ..writeln('======================');

    for (final item in saved) {
      buffer
        ..writeln('نام: ${item.name}')
        ..writeln('محاسبه: ${item.expression}')
        ..writeln('نتیجه: ${item.result}')
        ..writeln('تاریخ: ${_formatDate(item.dateTime)}')
        ..writeln('----------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    _showMessage('متن خروجی در کلیپ‌بورد کپی شد');
  }

  // ==========================================
  // پیمایش محاسبات قبلی
  // ==========================================

  void previousCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = history.length - 1;
      } else if (historyIndex > 0) {
        historyIndex--;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  void nextCalculation() {
    if (history.isEmpty) {
      _showMessage('تاریخچه‌ای وجود ندارد');
      return;
    }

    setState(() {
      if (historyIndex == -1) {
        historyIndex = 0;
      } else if (historyIndex < history.length - 1) {
        historyIndex++;
      } else {
        return;
      }

      final item = history[historyIndex];

      expression = item.expression;
      display = item.result;
      exactCurrentValue = _roundInternal(
        double.tryParse(item.rawResult) ?? parseDisplay(item.result),
      );
      startNewNumber = true;
    });
  }

  // ==========================================
  // تنظیم تعداد ارقام اعشار
  // ==========================================

  Future<void> chooseDecimalPlaces() async {
    int selected = decimalPlaces;
    bool selectedPersianDigits = usePersianDigits;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تعداد ارقام اعشار'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(localizeDigits('$selected رقم')),
              Slider(
                value: selected.toDouble(),
                min: 0,
                max: 10,
                divisions: 10,
                label: localizeDigits('$selected'),
                onChanged: (value) {
                  setDialogState(() {
                    selected = value.round();
                  });
                },
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'نحوه نمایش اعداد',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Expanded(
                      child: _digitModeButton(
                        label: 'English 123',
                        selected: !selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _digitModeButton(
                        label: 'فارسی ۱۲۳',
                        selected: selectedPersianDigits,
                        onTap: () {
                          setDialogState(() {
                            selectedPersianDigits = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأیید'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      setState(() {
        decimalPlaces = selected.clamp(0, 10).toInt();
        usePersianDigits = selectedPersianDigits;
        CalculatorDigitDisplay.usePersianDigits = selectedPersianDigits;
      });
      await _saveDecimalPlaces();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('calculator_use_persian_digits', usePersianDigits);
    }
  }

  Widget _digitModeButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? Colors.amber.withOpacity(0.18)
            : Colors.transparent,
        foregroundColor: selected ? Colors.amber : Colors.white,
        side: BorderSide(
          color: selected ? Colors.amber : Colors.white38,
          width: selected ? 1.5 : 1,
        ),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  // ==========================================
  // تنظیم رنگ‌ها
  // ==========================================

  Future<void> openColorSettings() async {
    await Navigator.pushNamed(context, '/colors');
    await CalculatorColors.load();

    if (mounted) {
      setState(() {});
    }
  }

  // ==========================================
  // عملیات دکمه‌های اختصاصی
  // ==========================================

  Map<String, VoidCallback> _createActions() {
    return {
      'CHECK قبلی': previousCalculation,
      'CHECK بعدی': nextCalculation,
      'تنظیم اعشار': chooseDecimalPlaces,
      'تنظیم رنگ‌ها': openColorSettings,
      'SAVE': saveCalculation,
      'TXT خروجی': exportTxt,
      'ذخیره‌ها': showSaved,
      'آ درصد از ب': percentageFrom,
      'آ چند درصد از ب': percentageOf,
      'افزایش/کاهش درصدی': percentageIncreaseDecrease,
      'فرمول‌ها': () {
        Navigator.pushNamed(context, '/formulas');
      },
      'درصد عدد جاری': percent,
      'پاک کردن نمایشگر': clearAll,
      'حذف رقم آخر': backspace,
      'محاسبه نتیجه': calculate,
    };
  }

  Future<void> openButtonsPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
        ),
      ),
    );

    await _loadSlots();
  }

  Future<void> chooseSlotButton(String slot) async {
    final selectedId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomButtonsPage(
          actions: _createActions(),
          onCustomButton: executeCustomButton,
          selectionMode: true,
        ),
      ),
    );

    if (selectedId == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('calculator_slot_$slot', selectedId);

    await _loadSlots();

    if (mounted) {
      _showMessage('عملکرد دکمه ${slot.toUpperCase()} تغییر کرد');
    }
  }

  Future<void> executeCustomButton(FormulaItem item) async {
    if (item.type == 'value') {
      final number = double.tryParse(item.value);

      if (number == null) {
        _showMessage('مقدار ثابت معتبر نیست');
        return;
      }

      setState(() {
        _resultJustCalculated = false;
        expression = item.name;
        display = formatNumber(number);
        exactCurrentValue = _roundInternal(number);
        startNewNumber = true;
      });

      return;
    }

    if (item.type == 'function') {
      if (item.value.startsWith('expression:')) {
        final formulaText = item.value.substring('expression:'.length).trim();
        final currentValue = exactCurrentValue ?? parseDisplay(display);
        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));
          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
            firstNumber = null;
            operation = null;
            _currentOperandIsPercent = false;
          });
        } catch (_) {
          _showMessage('عملیات دکمه قابل محاسبه نیست');
        }
        return;
      }

      switch (item.value) {
        case 'percent':
          percent();
          break;
        case 'clear':
          clearAll();
          break;
        case 'backspace':
          backspace();
          break;
        case 'equals':
          calculate();
          break;
        case 'previous':
          previousCalculation();
          break;
        case 'next':
          nextCalculation();
          break;
        case 'save':
          await saveCalculation();
          break;
        case 'showSaved':
          showSaved();
          break;
        case 'exportTxt':
          exportTxt();
          break;
        case 'percentageFrom':
          await percentageFrom();
          break;
        case 'percentageOf':
          await percentageOf();
          break;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
      }

      return;
    }

    if (item.type == 'formula') {
      final formulaText = item.value.trim();

      // اگر فرمول با یک عملگر شروع شود، عدد فعلی نمایشگر به‌عنوان
      // عملوند اول در نظر گرفته می‌شود؛ مثلاً *50 یعنی عدد فعلی × 50.
      final startsWithCurrentValueOperator =
          RegExp(r'^[+\-−*/×÷]').hasMatch(formulaText);

      if (startsWithCurrentValueOperator) {
        final currentValue = exactCurrentValue ?? parseDisplay(display);

        try {
          final completeFormula = '${currentValue.toString()}$formulaText';
          final result = _roundInternal(evaluateFormula(completeFormula, {}));

          setState(() {
            _resultJustCalculated = false;
            expression = '${formatNumber(currentValue)} $formulaText';
            display = formatNumber(result);
            exactCurrentValue = result;
            startNewNumber = true;
          });
        } catch (e) {
          _showMessage('فرمول قابل محاسبه نیست: $e');
        }
        return;
      }

      final variables = RegExp(r'\b[A-Za-z][A-Za-z0-9_]*\b')
          .allMatches(item.value)
          .map((m) => m.group(0)!)
          .where(
            (v) => !{'pi', 'e'}.contains(v.toLowerCase()),
          )
          .toSet()
          .toList();

      final values = <String, double>{};

      for (final variable in variables) {
        final value = await _askNumber(variable);

        if (value == null || !mounted) return;

        values[variable] = value;
      }

      try {
        final result = evaluateFormula(item.value, values);

        setState(() {
          _resultJustCalculated = false;
          expression = item.name;
          display = formatNumber(_roundInternal(result));
          exactCurrentValue = _roundInternal(result);
          startNewNumber = true;
        });
      } catch (e) {
        _showMessage('فرمول قابل محاسبه نیست: $e');
      }
    }
  }

  Future<void> tapSlot(String slot) async {
    final id = slots[slot] ?? '';

    if (id.isEmpty) {
      _showMessage('برای $slot هنوز دکمه‌ای اختصاص داده نشده است');
      return;
    }

    if (id.startsWith('builtin:')) {
      final label = id.substring('builtin:'.length);
      final actions = _createActions();

      final action = actions[label];

      if (action != null) {
        action();
        return;
      }

      switch (label) {
        case 'previous':
          previousCalculation();
          return;
        case 'next':
          nextCalculation();
          return;
        case 'decimal':
          await chooseDecimalPlaces();
          return;
        case 'colors':
          await openColorSettings();
          return;
        case 'percent':
          percent();
          return;
        case 'clear':
          clearAll();
          return;
        case 'backspace':
          backspace();
          return;
        case 'equals':
          calculate();
          return;
        default:
          _showMessage('عملکرد این دکمه شناخته نشد');
          return;
      }
    }

    final items = await FormulaStorage.load();

    FormulaItem? selected;

    for (final item in items) {
      if (item.id == id) {
        selected = item;
        break;
      }
    }

    if (selected == null) {
      _showMessage('دکمه اختصاص‌یافته پیدا نشد');
      await _loadSlots();
      return;
    }

    await executeCustomButton(selected);
  }

  // ==========================================
  // پیام‌های برنامه
  // ==========================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textDirection: TextDirection.rtl,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ==========================================
  // ساخت دکمه عمومی
  // ==========================================

  Widget squareButton({
    required String text,
    required VoidCallback onPressed,
    required Color background,
    required Color textColor,
    double? fontSize,
    FontWeight fontWeight = FontWeight.w600,
    VoidCallback? onHold4Seconds,
    IconData? icon,
  }) {
    Timer? holdTimer;
    bool holdTriggered = false;

    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: buttonSpacing,
          vertical: buttonSpacing / 2,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            holdTriggered = false;
            if (buttonVibrationEnabled) {
              HapticFeedback.selectionClick();
            }

            if (onHold4Seconds != null) {
              holdTimer?.cancel();

              holdTimer = Timer(
                const Duration(seconds: 4),
                () {
                  holdTriggered = true;
                  onHold4Seconds();
                },
              );
            }
          },
          onTapUp: (_) {
            holdTimer?.cancel();

            if (!holdTriggered) {
              onPressed();
            }

            holdTriggered = false;
          },
          onTapCancel: () {
            holdTimer?.cancel();
            holdTriggered = false;
          },
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.72,
              child: AspectRatio(
                aspectRatio: 1,
                child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 1,
            ),
            child: icon == null
                ? Text(
                    localizeDigits(text),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: fontSize ?? buttonFontSize,
                      fontWeight: fontWeight,
                      fontFamily: selectedNumberFont,
                    ),
                  )
                : Icon(
                    icon,
                    color: textColor,
                    size: (fontSize ?? buttonFontSize) + 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // دکمه‌های اعداد
  // ==========================================

  Widget numberButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFF303030),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
    );
  }

  // ==========================================
  // دکمه‌های عملیات
  // ==========================================

  Widget operatorButton(
    String text,
    VoidCallback onPressed, {
    VoidCallback? onHold4Seconds,
    bool isSlotButton = false,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFFF9800),
      textColor: const Color(0xFFFFFFFF),
      // رنگ تمام دکمه‌های اختصاصی و عملگرها از دو تنظیم مشترک می‌آید.
      fontSize: isSlotButton
          ? (text.length > 5 ? 12 : 22)
          : buttonFontSize,
      fontWeight: FontWeight.bold,
      onHold4Seconds: onHold4Seconds,
    );
  }

  // ==========================================
  // دکمه‌های کمکی
  // ==========================================

  Widget utilityButton(
    String text,
    VoidCallback onPressed, {
    double? fontSize,
    IconData? icon,
  }) {
    return squareButton(
      text: text,
      onPressed: onPressed,
      background: const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: fontSize ?? buttonFontSize,
      icon: icon,
    );
  }

  Widget buildRow(List<Widget> children) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  // جایگاه‌های اختصاصی ابزارهای جانبی؛ لمس برای اجرا و نگه‌داشتن برای انتخاب ابزار.
  Widget customSlotButton(String slot, {required bool operatorStyle}) {
    final label = slotNames[slot] ?? slot.toUpperCase();
    return squareButton(
      text: label,
      onPressed: () => tapSlot(slot),
      onHold4Seconds: () => chooseSlotButton(slot),
      background: operatorStyle
          ? const Color(0xFFFF9800)
          : const Color(0xFFAAAAAA),
      textColor: const Color(0xFFFFFFFF),
      fontSize: label.length > 5 ? 12 : buttonFontSize,
      fontWeight: FontWeight.bold,
    );
  }

  // ==========================================
  // نمایشگر ماشین‌حساب
  // ==========================================

  Widget buildDisplay() {
    final screenHeight = MediaQuery.of(context).size.height;
    final displayHeight =
        (screenHeight * displayHeightFactor).clamp(120.0, 300.0).toDouble();
    final liveOperationActive = firstNumber != null && operation != null;
    final expressionLine = liveOperationActive
        ? (_currentOperandIsPercent
            ? '$expression $display%'
            : (startNewNumber ? expression : '$expression $display'))
        : (expression.isEmpty ? display : expression);
    String liveResultText = '';
    if (liveOperationActive && (!startNewNumber || _currentOperandIsPercent)) {
      final enteredSecondNumber = parseDisplay(display);
      final secondNumber = _currentOperandIsPercent
          ? (operation == '+' || operation == '−'
              ? firstNumber! * enteredSecondNumber / 100
              : enteredSecondNumber / 100)
          : enteredSecondNumber;
      double? liveResult;
      switch (operation) {
        case '+':
          liveResult = firstNumber! + secondNumber;
          break;
        case '−':
          liveResult = firstNumber! - secondNumber;
          break;
        case '×':
          liveResult = firstNumber! * secondNumber;
          break;
        case '÷':
          if (secondNumber != 0) liveResult = firstNumber! / secondNumber;
          break;
      }
      if (liveResult != null) {
        liveResultText = formatNumber(_roundInternal(liveResult));
      }
    }

    return SizedBox(
      height: displayHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            SizedBox(
              height: 44,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: ReverseAnimation(_expressionFade),
                        child: SlideTransition(
                          position: _expressionSlide,
                          child: Text(
                            localizeDigits(expressionLine),
                            maxLines: 1,
                            softWrap: false,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.left,
                            style: TextStyle(
                              color: Color(0xFFF4F4F4),
                              fontSize: 30,
                              fontWeight: FontWeight.w400,
                              fontFamily: selectedNumberFont,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(expressionLine),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: Color(0xFFF4F4F4),
                          fontSize: 30,
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
            SizedBox(
              height: 60,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _isResultTransitioning
                    ? FadeTransition(
                        opacity: _resultFade,
                        child: Text(
                          localizeDigits(liveResultText),
                          maxLines: 1,
                          softWrap: false,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            color: const Color(0xFF858585),
                            fontSize: resultFontSize.clamp(24, 48),
                            fontWeight: FontWeight.w400,
                            fontFamily: selectedNumberFont,
                          ),
                        ),
                      )
                    : Text(
                        localizeDigits(liveResultText),
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: const Color(0xFF858585),
                          fontSize: resultFontSize.clamp(24, 48),
                          fontWeight: FontWeight.w400,
                          fontFamily: selectedNumberFont,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget topActionButton({
    required String label,
    required VoidCallback onPressed,
    required IconData icon,
  }) {
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      constraints: const BoxConstraints(
        minWidth: 34,
        minHeight: 40,
      ),
    );
  }

  Widget buildCalculatorTab() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Column(
            children: [
              buildDisplay(),
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: topActionButton(
                            label: 'حذف رقم آخر',
                            onPressed: backspace,
                            icon: Icons.backspace_outlined,
                          ),
                        ),
                      ),
                      topActionButton(
                        label: 'تنظیمات رنگ‌ها',
                        onPressed: openColorSettings,
                        icon: Icons.settings,
                      ),
                      const SizedBox(width: 10),
                      topActionButton(
                        label: 'تاریخچه محاسبات',
                        onPressed: previousCalculation,
                        icon: Icons.history,
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'امکانات بیشتر',
                        icon: const Icon(Icons.more_horiz, color: Colors.white70),
                        onSelected: (value) {
                          if (value == 'next') nextCalculation();
                          if (value == 'decimal') chooseDecimalPlaces();
                          if (value == 'buttons') openButtonsPage();
                          if (value == 'layout') openLayoutSettings();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'next', child: Text('محاسبه بعدی')),
                          PopupMenuItem(value: 'decimal', child: Text('تنظیم اعشار')),
                          PopupMenuItem(value: 'buttons', child: Text('دکمه‌های جانبی')),
                          PopupMenuItem(value: 'layout', child: Text('اندازه نمایشگر و دکمه‌ها')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(
                    children: [
                      buildRow([
                        operatorButton('÷', () => selectOperator('÷')),
                        customSlotButton('a', operatorStyle: false),
                        utilityButton('%', percent),
                        customSlotButton('b', operatorStyle: true),
                      ]),
                      buildRow([
                        operatorButton('×', () => selectOperator('×')),
                        numberButton('1', () => inputNumber('1')),
                        numberButton('2', () => inputNumber('2')),
                        numberButton('3', () => inputNumber('3')),
                      ]),
                      buildRow([
                        operatorButton('−', () => selectOperator('−')),
                        numberButton('4', () => inputNumber('4')),
                        numberButton('5', () => inputNumber('5')),
                        numberButton('6', () => inputNumber('6')),
                      ]),
                      buildRow([
                        operatorButton('+', () => selectOperator('+')),
                        numberButton('7', () => inputNumber('7')),
                        numberButton('8', () => inputNumber('8')),
                        numberButton('9', () => inputNumber('9')),
                      ]),
                      buildRow([
                        utilityButton('AC', clearAll),
                        numberButton('.', inputDecimal),
                        numberButton('0', () => inputNumber('0')),
                        operatorButton('=', calculate),
                      ]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> chooseNumberFont() async {
    const fonts = <String, String>{
      'PlayfairDisplay': 'Playfair Display',
      'RobotoMono': 'Roboto Mono',
      'NunitoSans': 'Nunito Sans',
      'SourceSans3': 'Source Sans 3',
      'Abel': 'Abel',
      'ABeeZee': 'ABeeZee',
      'AbrilFatface': 'Abril Fatface',
      'Acme': 'Acme',
      'Alata': 'Alata',
      'Alegreya': 'Alegreya',
      'Anton': 'Anton',
      'Archivo': 'Archivo',
      'Arimo': 'Arimo',
      'Arvo': 'Arvo',
      'Assistant': 'Assistant',
      'Barlow': 'Barlow',
      'BebasNeue': 'Bebas Neue',
      'Cabin': 'Cabin',
      'Comfortaa': 'Comfortaa',
      'CrimsonText': 'Crimson Text',
      'Dosis': 'Dosis',
      'Exo2': 'Exo 2',
      'FiraSans': 'Fira Sans',
      'IBMPlexMono': 'IBM Plex Mono',
      'Inconsolata': 'Inconsolata',
      'JosefinSans': 'Josefin Sans',
      'Kanit': 'Kanit',
      'Lato': 'Lato',
      'Lobster': 'Lobster',
      'Manrope': 'Manrope',
      'Montserrat': 'Montserrat',
      'OpenSans': 'Open Sans',
      'Oswald': 'Oswald',
      'Rajdhani': 'Rajdhani',
    };
    String selected = selectedNumberFont;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('انتخاب فونت اعداد'),
          content: SizedBox(
            width: 380,
            height: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: fonts.entries.map((entry) => RadioListTile<String>(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -2),
                  value: entry.key,
                  groupValue: selected,
                  title: Text(entry.value, style: TextStyle(fontFamily: entry.key)),
                  subtitle: Text('0123456789   25 + 10 = 35',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontFamily: entry.key, fontSize: 18)),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => selected = value);
                  },
                )).toList(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('اعمال فونت')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('calculator_number_font', result);
    if (!mounted) return;
    setState(() => selectedNumberFont = result);
  }

  Widget buildSettingsTab() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تنظیمات'),
          centerTitle: true,
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.font_download_outlined),
                title: const Text('فونت اعداد ماشین‌حساب'),
                subtitle: const Text('انتخاب فونت انگلیسی برای نمایشگر و دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseNumberFont,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('تعداد ارقام اعشار و شیوه نمایش اعداد'),
                subtitle: const Text('انتخاب دقت اعشار و ارقام فارسی یا انگلیسی'),
                trailing: const Icon(Icons.chevron_left),
                onTap: chooseDecimalPlaces,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('تنظیم رنگ‌ها'),
                subtitle: const Text('تغییر رنگ اجزای برنامه'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openColorSettings,
              ),
            ),
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.vibration),
                title: const Text('لرزش کوتاه هنگام فشردن دکمه‌ها'),
                subtitle: const Text('برای دریافت بازخورد لمسی هنگام لمس دکمه‌های ماشین‌حساب'),
                value: buttonVibrationEnabled,
                onChanged: (value) async {
                  setState(() => buttonVibrationEnabled = value);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('buttonVibrationEnabled', value);
                },
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: const Text('اندازه نمایشگر و دکمه‌ها'),
                subtitle: const Text('تنظیم اندازه نمایشگر، نوشته‌ها و فاصله دکمه‌ها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: openLayoutSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = CalculatorColors.get('background');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: IndexedStack(
            index: _selectedTabIndex,
            children: [
              buildCalculatorTab(),
              buildSettingsTab(),
              CustomButtonsPage(
                actions: _createActions(),
                onCustomButton: executeCustomButton,
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedTabIndex,
          onDestinationSelected: (index) {
            setState(() => _selectedTabIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calculate_outlined),
              selectedIcon: Icon(Icons.calculate),
              label: 'ماشین‌حساب',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'تنظیمات',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view),
              selectedIcon: Icon(Icons.functions),
              label: 'محاسبات جانبی',
            ),
          ],
        ),
      ),
    );
  }

}
