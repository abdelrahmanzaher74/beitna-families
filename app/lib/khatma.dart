import 'package:flutter/material.dart';

import 'store.dart';
import 'ui.dart';

int partsDone(Json k) => Json.from(k['parts']).values.where((p) => p[1] == 1).length;

/// ختمة العيلة: كل واحد بياخد أجزاء، ولما الـ30 يخلصوا بتبدأ ختمة جديدة لوحدها
class KhatmaPage extends StatelessWidget {
  const KhatmaPage(this.s, this.x, {super.key});
  final Store s;
  final Json x;

  @override
  Widget build(BuildContext context) {
    final k = Json.from(s.map('khatma')[x['id']]), parts = Json.from(k['parts']);
    final done = partsDone(k), edit = x['level'] == 2;
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      Panel(
          color: leaf,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${k['round'] == 1 ? 'أول ختمة' : 'الختمة رقم ${k['round']}'}: $done من 30', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            LinearProgressIndicator(value: done / 30, minHeight: 10, borderRadius: BorderRadius.circular(5), backgroundColor: Colors.white),
            const SizedBox(height: 10),
            Text(edit ? 'دوس على جزء عشان تاخده، ولما تقراه دوس عليه تاني.' : 'بتشوف التقدم بس.', style: faded),
          ])),
      GridView.count(
          crossAxisCount: 5,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [for (var i = 1; i <= 30; i++) _cell(context, i, parts['$i'] as List?, edit)]),
    ]);
  }

  Widget _cell(BuildContext context, int n, List? p, bool edit) {
    final read = p != null && p[1] == 1;
    return Semantics(
      label: 'جزء $n${p == null ? '، فاضي' : '، ${s.nameOf(p[0])}${read ? '، اتقرا' : ''}'}',
      child: Material(
        color: read ? teal : p == null ? Colors.white : cream,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: edit ? () => _tap(context, n, p) : null,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('$n', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: read ? Colors.white : Colors.black87)),
                  if (p != null) Text('${read ? '✓ ' : ''}${s.nameOf(p[0])}', style: TextStyle(fontSize: 12, color: read ? Colors.white : Colors.black87)),
                ])),
          ),
        ),
      ),
    );
  }

  Future<void> _tap(BuildContext context, int n, List? p) async {
    Future<void> act(String name, String? ok) => run(context, s, name, {'section': x['id'], 'part': n}, ok: ok);
    if (p == null) return act('part_take', 'جزء $n معاك');
    final mine = p[0] == s.myId, read = p[1] == 1;
    if (!mine && (read || !s.isManager)) return toast(context, 'جزء $n ${read ? 'اتقرا، وكان ' : ''}مع ${s.nameOf(p[0])}');
    if (!mine) {
      if (await confirm(context, 'جزء $n مع ${s.nameOf(p[0])}. نرجّعه عشان حد تاني ياخده؟', 'رجّعه') && context.mounted) await act('part_take', null);
      return;
    }
    if (read) {
      if (await confirm(context, 'جزء $n لسه ماقريتوش؟', 'لسه') && context.mounted) await act('part_done', null);
      return;
    }
    final what = await sheet<String>(
        context,
        'جزء $n',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FilledButton(onPressed: () => Navigator.pop(c, 'part_done'), child: const Text('قريته')),
              TextButton(onPressed: () => Navigator.pop(c, 'part_take'), child: const Text('مش هقدر عليه، رجّعه')),
            ]));
    if (what != null && context.mounted) await act(what, what == 'part_done' ? 'تقبل الله' : null);
  }
}
