import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zaihandazi/activity_text.dart';

void main() {
  test('formats estimated amounts with thousands separators', () {
    expect(formatThousands(0), '0');
    expect(formatThousands(999), '999');
    expect(formatThousands(1000), '1,000');
    expect(formatThousands(123456789), '123,456,789');
  });

  test('price input displays separators and remains parseable', () {
    const formatter = ThousandsInputFormatter();
    final value = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: '00123456',
        selection: TextSelection.collapsed(offset: 8),
      ),
    );

    expect(value.text, '123,456');
    expect(parseFormattedAmount(value.text), 123456);
  });

  testWidgets('formats exact and open-ended KRW costs', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(activityPriceRange(context, exactAmount: 0), '预计人均：免费');
    expect(activityPriceRange(context, exactAmount: 12000), '预计人均：12,000');
    expect(activityPriceRange(context, minimum: 50000), '预计人均：50,000 以上');
  });

  testWidgets('formats optional suggested age bounds', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(activityAgeRange(context, null, null), '全年龄段');
    expect(activityAgeRange(context, 25, null), '25岁及以上');
    expect(activityAgeRange(context, null, 40), '40岁及以下');
    expect(activityAgeRange(context, 25, 40), '25–40岁');
  });

  testWidgets('activity time always uses 24-hour time without a weekday', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    final value = activityTime(context, DateTime(2026, 12, 1, 18, 5));
    expect(value, contains('18:05'));
    expect(value, isNot(contains('PM')));
    expect(value, isNot(contains('Tue')));
  });
}
