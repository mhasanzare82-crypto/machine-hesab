import 'package:flutter/material.dart';

import 'calculation_detail_page.dart';
import 'calculation_model.dart';

class CalculationHomePage extends StatelessWidget {
  const CalculationHomePage({super.key});

  @override
  Widget build(BuildContext context) {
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
            title: const Text(
              'ماشین حساب',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            actions: [
              PopupMenuButton<String>(
                tooltip: 'امکانات دیگر',
                icon: const Icon(Icons.more_vert),
                onSelected: (value) {
                  if (value == 'legacy') {
                    Navigator.pushNamed(context, '/legacy-calculator');
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'legacy',
                    child: Text('ماشین‌حساب عمومی قبلی'),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
              itemCount: CalculationDefinition.all.length,
              separatorBuilder: (_, __) => const SizedBox(height: 13),
              itemBuilder: (context, index) {
                final item = CalculationDefinition.all[index];
                return Material(
                  color: const Color(0xFFF0F2FC),
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CalculationDetailPage(definition: item),
                        ),
                      );
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 74),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                      alignment: Alignment.centerRight,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                color: Color(0xFF252525),
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.chevron_left, color: Color(0xFF777777)),
                        ],
                      ),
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
}
