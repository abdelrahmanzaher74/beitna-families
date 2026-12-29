import 'package:flutter/material.dart';

import 'store.dart';
import 'ui.dart';

/// السنين اللي العيلة ليها فيها ذكريات أو إجابات
List<int> bookYears(Store s) => List<int>.from(s.state?['books'] ?? const []);

/// السنة اللي بتخلص: من 25 ديسمبر لحد 7 يناير كتابها بيظهر في صفحة النهاردة
int? yearEnding(List<int> books, DateTime now) {
  final y = now.month == 12 && now.day >= 25
      ? now.year
      : now.month == 1 && now.day <= 7
          ? now.year - 1
          : null;
  return books.contains(y) ? y : null;
}

/// كتاب العيلة: صور السنة وكلامها في صفحة واحدة، بتتفتح في المتصفح بلينك بيشتغل ساعة
class BookCard extends StatelessWidget {
  const BookCard(this.s, {super.key, this.year});
  final Store s;
  final int? year;

  Future<void> _open(BuildContext context, int y) async {
    try {
      final r = await s.act('book_link', {'year': y});
      if (context.mounted) await openPage(context, '${s.base}${r['path']}');
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
        color: cream,
        onTap: () => sheet(
            context,
            'كتاب العيلة',
            (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('صور السنة وذكرياتها وكلامكم الحلو في صفحة واحدة. بتتفتح في المتصفح، ومنها تطبع الكتاب أو تحفظه PDF.',
                      style: TextStyle(height: 1.5)),
                  const SizedBox(height: 14),
                  for (final y in bookYears(s))
                    Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FilledButton.tonal(onPressed: () => _open(c, y), child: Text('افتح كتاب $y'))),
                  const Text('اللينك بيشتغل ساعة واحدة، فماتبعتوش لحد برا العيلة.', style: faded),
                ])),
        child: Row(children: [
          const Text('📖', style: TextStyle(fontSize: 28)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(year == null ? 'كتاب العيلة' : 'كتاب $year جاهز', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text(year == null ? 'سنتكم كلها في صفحة تتقري سوا أو تتطبع' : 'سنتكم كلها في صفحة. افتحوه وانتم قاعدين سوا', style: faded),
          ])),
          const Icon(Icons.chevron_right, color: Colors.black38),
        ]),
      );
}
