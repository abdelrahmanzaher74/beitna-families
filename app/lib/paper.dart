import 'package:flutter/material.dart';

import 'store.dart';
import 'today.dart';
import 'together.dart';
import 'tree.dart';
import 'ui.dart';

/// آخر أسبوع كامل، لو العيلة عملت فيه حاجة سوا
Json? paperWeek(Store s) {
  final w = s.list('weeks');
  return w.length > 1 && w[1]['drops'] > 0 ? w[1] : null;
}

void openPaper(BuildContext context, Store s) => open(context, s, 'جريدة الأسبوع', (_) => PaperPage(s));

/// جريدة العيلة: الأسبوع اللي خلص في صفحة واحدة، تتقري سوا على الشاي
class PaperPage extends StatelessWidget {
  const PaperPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final w = paperWeek(s);
    if (w == null) return const Empty('أول جريدة هتنزل لما أسبوع يخلص وتكونوا عملتوا فيه حاجة سوا');
    final from = DateTime.parse(w['start']), to = DateTime(from.year, from.month, from.day + 7);
    bool during(DateTime d) => !d.isBefore(from) && d.isBefore(to);

    final did = Json.from(w['did']);
    final memories = s.list('memories').where((m) => during(DateTime.parse(m['day']))).toList()
      // الصورة قبل الكلام، وبعدها اللي خد قلوب أكتر
      ..sort((a, b) => a['photo'] != b['photo'] ? b['photo'] - a['photo'] : (b['hearts'] as List).length - (a['hearts'] as List).length);
    final thanks = s.list('thanks').where((t) => during(at(t['at']))).take(3).toList();
    final questions = List<Json>.from(s.map('question')['past']).where((q) => during(DateTime.parse(q['day']))).toList()
      ..sort((a, b) => (b['answers'] as List).length - (a['answers'] as List).length);
    final next = [
      for (final p in s.list('plans')) if (at(p['at']).isAfter(DateTime.now())) ('🎈', p['title'] as String, when(at(p['at']))),
      for (final o in s.list('occasions')) if (o['left'] <= 7) (occasionIcon(o), occasionTitle(o), inDays(o['left'])),
    ];

    return PageList(store: s, children: [
      const SizedBox(height: 4),
      Text(s.map('family')['name'], textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: teal)),
      Text(weekRange(w), textAlign: TextAlign.center, style: faded),
      const Divider(height: 20, thickness: 2, color: teal),
      GrowingTree(w, height: 180, hill: false),
      Text(stageNames[w['stage']], textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const Section('الأسبوع بالأرقام'),
      Panel(
          child: Column(children: [
        for (final d in deeds.entries)
          if ((did[d.key] ?? 0) > 0)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(d.value.$1, style: const TextStyle(fontSize: 16))),
                  Text(times(did[d.key]), style: const TextStyle(fontWeight: FontWeight.w800, color: teal)),
                ])),
      ])),
      if (memories.isNotEmpty) ...[const Section('ذكرى الأسبوع'), _memory(memories.first)],
      if (thanks.isNotEmpty) const Section('كلام حلو اتقال'),
      for (final t in thanks)
        Panel(
            color: cream,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('«${t['text']}»', style: const TextStyle(fontSize: 16, height: 1.5)),
              Text('${s.nameOf(t['sender'])} لـ${s.nameOf(t['target'])}', style: faded),
            ])),
      if (questions.isNotEmpty) ...[
        const Section('من أسئلة الأسبوع'),
        Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(questions.first['text'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.4)),
          for (final a in List<Json>.from(questions.first['answers'])) AnswerRow(s, a),
        ])),
      ],
      const Section('اللي جاي'),
      if (next.isEmpty) const Empty('لسه مفيش حاجة متحددة'),
      if (next.isNotEmpty)
        Panel(
            child: Column(children: [
          for (final (icon, title, sub) in next)
            ListTile(contentPadding: EdgeInsets.zero, leading: Text(icon, style: const TextStyle(fontSize: 26)), title: Text(title), subtitle: Text(sub)),
        ])),
      FilledButton.icon(onPressed: () => newPlan(context, s), icon: const Icon(Icons.add), label: const Text('لمّ العيلة الأسبوع ده')),
    ]);
  }

  Widget _memory(Json m) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (m['photo'] == 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: Image.network(s.photoUrl(m['id']),
                          headers: s.auth, fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: leaf)))),
            ),
          if ('${m['text']}'.isNotEmpty) Text(tidy(m['text']), style: const TextStyle(fontSize: 16, height: 1.5)),
          Text(s.nameOf(m['by']), style: faded),
        ]),
      );
}
