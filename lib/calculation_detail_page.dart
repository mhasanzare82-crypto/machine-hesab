import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'calculation_model.dart';

class CalculationDetailPage extends StatefulWidget {
  final CalculationDefinition definition;
  const CalculationDetailPage({super.key, required this.definition});

  @override
  State<CalculationDetailPage> createState() => _CalculationDetailPageState();
}

class _CalculationDetailPageState extends State<CalculationDetailPage> {
  final _aController = TextEditingController();
  final _bController = TextEditingController();
  String? _result;
  String? _error;

  @override
  void dispose() {
    _aController.dispose();
    _bController.dispose();
    super.dispose();
  }

  double? _parse(String value) {
    final normalized = normalizeDigits(value);
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  void _calculate() {
    FocusScope.of(context).unfocus();
    final a = _parse(_aController.text);
    final b = _parse(_bController.text);
    if (a == null || b == null) {
      setState(() {
        _result = null;
        _error = 'لطفاً هر دو مقدار آ و ب را وارد کنید.';
      });
      return;
    }
    try {
      final value = widget.definition.calculate(a, b);
      setState(() {
        _result = formatCalculationNumber(value);
        _error = null;
      });
    } on CalculationException catch (e) {
      setState(() {
        _result = null;
        _error = e.message;
      });
    }
  }

  void _clear() {
    _aController.clear();
    _bController.clear();
    setState(() {
      _result = null;
      _error = null;
    });
  }

  void _swap() {
    final a = _aController.text;
    final b = _bController.text;
    _aController.value = TextEditingValue(
      text: b,
      selection: TextSelection.collapsed(offset: b.length),
    );
    _bController.value = TextEditingValue(
      text: a,
      selection: TextSelection.collapsed(offset: a.length),
    );
    setState(() {
      _result = null;
      _error = null;
    });
  }

  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('راهنمای محاسبه', textAlign: TextAlign.center),
        content: Text(widget.definition.help, textAlign: TextAlign.right),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('متوجه شدم'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLiquidation = widget.definition.kind == CalculationKind.liquidationDistance ||
        widget.definition.kind == CalculationKind.liquidationLeverage;
    return Theme(
      data: ThemeData(
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2196E8)),
        scaffoldBackgroundColor: Colors.white,
        useMaterial3: true,
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF252525),
            elevation: 0,
            centerTitle: true,
            title: Text(
              widget.definition.title,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            leading: IconButton(
              tooltip: 'بازگشت',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              IconButton(
                tooltip: 'راهنما',
                icon: const Icon(Icons.help_outline),
                onPressed: _showHelp,
              ),
            ],
          ),
          body: SafeArea(
            child: GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 24),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'جابه‌جایی آ و ب',
                        onPressed: _swap,
                        icon: const Icon(Icons.swap_vert, size: 34, color: Color(0xFF666666)),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            _numberField(controller: _aController, hint: 'آ', onSubmitted: (_) => FocusScope.of(context).nextFocus()),
                            const SizedBox(height: 14),
                            _numberField(controller: _bController, hint: 'ب', onSubmitted: (_) => _calculate()),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'پاک کردن',
                        onPressed: _clear,
                        icon: const Icon(Icons.delete_outline, size: 30, color: Color(0xFF666666)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  Center(
                    child: SizedBox(
                      width: 156,
                      height: 58,
                      child: ElevatedButton(
                        onPressed: _calculate,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2196E8),
                          foregroundColor: Colors.white,
                          elevation: 2,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                        ),
                        child: const Text('محاسبه', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 22),
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red, fontSize: 14)),
                  ],
                  if (_result != null) ...[
                    const SizedBox(height: 28),
                    Text(widget.definition.resultLabel, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF666666), fontSize: 15)),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F2FC),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        widget.definition.kind == CalculationKind.percentageOfB ||
                                widget.definition.kind == CalculationKind.liquidationDistance
                            ? '$_result٪'
                            : widget.definition.kind == CalculationKind.liquidationLeverage
                                ? '$_result x'
                                : _result!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w600, color: Color(0xFF242424)),
                      ),
                    ),
                    if (isLiquidation)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'مقدار تقریبی است و جایگزین قیمت لیکوییدیشن اعلام‌شده توسط صرافی نیست.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: Color(0xFF777777)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onSubmitted,
  }) {
    return TextField(
      controller: controller,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9۰-۹٠-٩.,٫-]')),
      ],
      onSubmitted: onSubmitted,
      style: const TextStyle(fontSize: 27, color: Color(0xFF222222)),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF8C91A3), fontSize: 22),
        filled: true,
        fillColor: const Color(0xFFF0F2FC),
        contentPadding: const EdgeInsets.symmetric(vertical: 21, horizontal: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: const BorderSide(color: Color(0xFF2196E8), width: 1.4)),
      ),
    );
  }
}
