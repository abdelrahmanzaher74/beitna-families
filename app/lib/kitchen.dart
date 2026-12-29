import 'package:flutter/material.dart';

import 'store.dart';
import 'ui.dart';

const places = {'freezer': 'الفريزر', 'fridge': 'التلاجة', 'pantry': 'الخزين'};

class FridgePage extends StatelessWidget {
  const FridgePage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final items = s.list('items');
    List<Json> of(String p) => items.where((i) => i['place'] == p).toList();
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (s.can('fridge'))
        FilledButton.icon(
            onPressed: () => addGroceries(context, s), icon: const Icon(Icons.shopping_basket), label: const Text('جبت طلبات')),
      const SizedBox(height: 16),
      // جسم التلاجة: باب الفريزر فوق وباب التلاجة تحت
      Container(
        decoration: BoxDecoration(
            color: const Color(0xFFC9D6D3),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFFAFC0BC), width: 2)),
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          _Door(s, 'freezer', of('freezer'), const Color(0xFFDCEEFA), 90),
          const SizedBox(height: 10),
          _Door(s, 'fridge', of('fridge'), Colors.white, 220),
        ]),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (var i = 0; i < 2; i++)
          Container(
              margin: const EdgeInsets.symmetric(horizontal: 34),
              width: 34,
              height: 10,
              decoration: const BoxDecoration(
                  color: Color(0xFF7E918C), borderRadius: BorderRadius.vertical(bottom: Radius.circular(6))))
      ]),
      const SizedBox(height: 18),
      Container(
        decoration: BoxDecoration(color: const Color(0xFFB98A5A), borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.all(8),
        child: _Door(s, 'pantry', of('pantry'), const Color(0xFFFBF1E3), 90),
      ),
    ]);
  }
}

class _Door extends StatelessWidget {
  const _Door(this.s, this.place, this.items, this.color, this.minHeight);
  final Store s;
  final String place;
  final List<Json> items;
  final Color color;
  final double minHeight;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: minHeight),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${places[place]} (${items.length})', style: const TextStyle(fontWeight: FontWeight.w700, color: teal)),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const Empty('فاضي')
          else
            LayoutBuilder(builder: (context, box) {
              final cols = (box.maxWidth / 92).floor().clamp(3, 8);
              return Column(children: [
                for (var i = 0; i < items.length; i += cols)
                  // كل صف هو رف
                  Container(
                    decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: Color(0x557E918C), width: 3))),
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (var j = i; j < i + cols; j++)
                        Expanded(child: j < items.length ? _Item(s, items[j]) : const SizedBox()),
                    ]),
                  ),
              ]);
            }),
        ]),
      );
}

class _Item extends StatelessWidget {
  const _Item(this.s, this.item);
  final Store s;
  final Json item;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => sheet(context, '${emojiFor(item['name'])} ${item['name']}', (_) => _ItemSheet(s, item['id'])),
        child: Column(children: [
          Text(emojiFor(item['name']), style: const TextStyle(fontSize: 32, height: 1.25)),
          Text(item['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          Text('${num2(item['qty'])} ${item['unit']}', style: const TextStyle(fontSize: 12, color: soft)),
        ]),
      );
}

class _ItemSheet extends StatelessWidget {
  const _ItemSheet(this.s, this.id);
  final Store s;
  final int id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final item = s.list('items').where((i) => i['id'] == id).firstOrNull;
        if (item == null) return const Empty('الصنف ده خلص');
        final num q = item['qty'];
        if (!s.can('fridge')) {
          return Text('${num2(q)} ${item['unit']}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall);
        }
        final num step = item['unit'] == 'جرام' ? 100 : (q % 1 != 0 || ['كيلو', 'لتر'].contains(item['unit'])) ? 0.5 : 1;
        Future<void> finish(bool shop) async {
          final nav = Navigator.of(context);
          if (await run(context, s, 'item_set', {'id': id, 'qty': 0, 'to_shopping': shop})) nav.pop();
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton.filledTonal(
                tooltip: 'نقص',
                onPressed: q > step ? () => run(context, s, 'item_set', {'id': id, 'qty': q - step}) : null,
                icon: const Icon(Icons.remove)),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('${num2(q)} ${item['unit']}', style: Theme.of(context).textTheme.headlineSmall)),
            IconButton.filledTonal(
                tooltip: 'زود',
                onPressed: () => run(context, s, 'item_set', {'id': id, 'qty': q + step}),
                icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 20),
          if (s.can('shopping')) FilledButton(onPressed: () => finish(true), child: const Text('خلص، ضيفه للطلبات')),
          TextButton(onPressed: () => finish(false), child: const Text('خلص ومش محتاجينه')),
        ]);
      });
}

Future<void> addGroceries(BuildContext context, Store s) async {
  final t = await askText(context, 'جبت إيه؟',
      label: 'مثلًا: 2 كيلو طماطم ب 40 وفرختين ولبن', button: 'رتّبهم', lines: 3);
  if (t == null || !context.mounted) return;
  try {
    final r = await s.act('parse', {'text': t});
    if (!context.mounted) return;
    final parsed = List<Json>.from(r['parsed']);
    if (parsed.isEmpty) return toast(context, 'مفهمتش. اكتب الصنف والكمية');
    await sheet(context, 'راجع قبل ما نحطهم', (_) => _Review(s, parsed));
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
  }
}

class _Review extends StatefulWidget {
  const _Review(this.s, this.items);
  final Store s;
  final List<Json> items;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final total = items.fold<num>(0, (a, i) => a + i['price']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final i in items)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Text(emojiFor(i['name']), style: const TextStyle(fontSize: 28)),
          title: Text(i['name']),
          subtitle: Text('${num2(i['qty'])} ${i['unit']}${i['price'] > 0 ? '، ${money(i['price'])}' : ''}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<String>(
                value: i['place'],
                underline: const SizedBox(),
                items: [for (final p in places.entries) DropdownMenuItem(value: p.key, child: Text(p.value))],
                onChanged: (v) => setState(() => i['place'] = v)),
            IconButton(tooltip: 'شيل', onPressed: () => setState(() => items.remove(i)), icon: const Icon(Icons.close)),
          ]),
        ),
      if (total > 0) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('هيتسجل ${money(total)} في ${widget.s.can('money') ? 'مصاريف البيت' : 'مصروفك'}')),
      const SizedBox(height: 8),
      FilledButton(
          onPressed: items.isEmpty
              ? null
              : () async {
                  final nav = Navigator.of(context);
                  if (await run(context, widget.s, 'items_add', {'items': items}, ok: 'اتحطوا في مكانهم')) nav.pop();
                },
          child: const Text('حطهم')),
    ]);
  }
}

class ShoppingPage extends StatelessWidget {
  const ShoppingPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final list = s.list('shopping');
    final edit = s.can('shopping');
    Future<void> add() async {
      final t = await askText(context, 'محتاجين إيه؟', label: 'اسم الحاجة', button: 'ضيف');
      if (t != null && context.mounted) await run(context, s, 'shop_add', {'name': t});
    }

    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (edit) Row(children: [
        Expanded(child: FilledButton.icon(onPressed: add, icon: const Icon(Icons.add), label: const Text('ضيف طلب'))),
        const SizedBox(width: 10),
        Expanded(
            child: OutlinedButton.icon(
                onPressed: () => run(context, s, 'post', {'kind': 'out', 'text': 'حد محتاج حاجة أجيبها معايا؟'},
                    ok: 'اتبعتت للعيلة'),
                icon: const Icon(Icons.directions_walk),
                label: const Text('هنزل أشتري'))),
      ]),
      const SizedBox(height: 12),
      if (list.isEmpty) const Empty('مفيش طلبات. ضيف أي حاجة ناقصة والعيلة كلها هتشوفها'),
      if (list.isNotEmpty) Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [for (final i in list) CheckboxListTile(
            value: i['done'] == 1,
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: edit ? (_) => run(context, s, 'shop_toggle', {'id': i['id']}) : null,
            title: Text('${emojiFor(i['name'])} ${i['name']}',
                style: i['done'] == 1
                    ? const TextStyle(decoration: TextDecoration.lineThrough, color: pale)
                    : null),
            subtitle: Text(s.nameOf(i['user'])))])),
      if (edit && list.any((i) => i['done'] == 1))
        TextButton(onPressed: () => run(context, s, 'shop_clear', {}), child: const Text('امسح اللي اتجاب')),
    ]);
  }
}

class RecipesPage extends StatelessWidget {
  const RecipesPage(this.s, {super.key});
  final Store s;

  @override
  Widget build(BuildContext context) {
    final all = s.list('recipes');
    final ready = all.where((r) => (r['missing'] as List).isEmpty).toList();
    final rest = all.where((r) => (r['missing'] as List).isNotEmpty).toList();
    final edit = s.can('meals');
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      if (edit)
        FilledButton.icon(
            onPressed: () => sheet(context, 'أكلة جديدة', (_) => _RecipeForm(s, null)), icon: const Icon(Icons.add), label: const Text('ضيف أكلة بتعملوها')),
      if (all.isEmpty) const Empty('اكتبوا أكلاتكم ومكوناتها مرة واحدة، وكل يوم هتعرفوا تعملوا إيه من اللي في التلاجة'),
      if (ready.isNotEmpty) const Section('تتعمل دلوقتي'),
      for (final r in ready) _card(context, r),
      if (rest.isNotEmpty) const Section('ناقصها حاجات'),
      for (final r in rest) _card(context, r),
    ]);
  }

  Widget _card(BuildContext context, Json r) {
    final missing = List<String>.from(r['missing']), edit = s.can('meals');
    return Panel(
      onTap: edit ? () => sheet(context, 'تعديل الأكلة', (_) => _RecipeForm(s, r)) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(r['name'], style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text((r['ingredients'] as List).join('، '), style: const TextStyle(color: soft)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (edit)
            FilledButton.tonal(
                onPressed: () => run(context, s, 'post', {'kind': 'lunch', 'text': r['name']}, ok: 'بلغنا العيلة'), child: const Text('هناكلها النهاردة'))
          else
            FilledButton.tonal(
                onPressed: () => run(context, s, 'post', {'kind': 'request', 'text': 'نفسي في ${r['name']}'}, ok: 'اتبعتت'), child: const Text('نفسي فيها')),
          if (missing.isNotEmpty && s.can('shopping'))
            TextButton(
                onPressed: () async {
                  for (final m in missing) {
                    if (!context.mounted || !await run(context, s, 'shop_add', {'name': m})) return;
                  }
                  if (context.mounted) toast(context, 'النواقص اتضافت للطلبات');
                },
                child: Text('اطلب الناقص: ${missing.join('، ')}')),
        ]),
      ]),
    );
  }
}

class _RecipeForm extends StatefulWidget {
  const _RecipeForm(this.s, this.r);
  final Store s;
  final Json? r;
  @override
  State<_RecipeForm> createState() => _RecipeFormState();
}

class _RecipeFormState extends State<_RecipeForm> {
  late final name = TextEditingController(text: widget.r?['name']);
  late final ing = TextEditingController(text: (widget.r?['ingredients'] as List?)?.join('، '));

  @override
  void dispose() {
    name.dispose();
    ing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم الأكلة')),
        const SizedBox(height: 12),
        TextField(
            controller: ing,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'المكونات', helperText: 'افصل بينهم بفاصلة: رز، عدس، مكرونة')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await run(context, widget.s, 'recipe_save', {
                'id': widget.r?['id'],
                'name': name.text,
                'ingredients': ing.text.split(RegExp('[،,\n]')),
              })) {
                nav.pop();
              }
            },
            child: const Text('حفظ')),
        if (widget.r != null)
          TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await confirm(context, 'نمسح ${widget.r!['name']}؟', 'امسح') &&
                    context.mounted &&
                    await run(context, widget.s, 'recipe_delete', {'id': widget.r!['id']})) {
                  nav.pop();
                }
              },
              child: const Text('مسح الأكلة', style: TextStyle(color: tomato))),
      ]);
}
