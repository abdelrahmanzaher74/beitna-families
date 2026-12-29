// الخريطة لماما وبابا، والأماكن اللي بيتنبهوا منها، وصفحة «مكاني» بتاعة الابن أو البنت.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import 'corner.dart' show openTool;
import 'custom.dart' show IconPicker;
import 'front.dart';
import 'locate.dart';
import 'store.dart';
import 'ui.dart';

export 'corner.dart' show openTool;

/// الخريطة المجانية تكفي التجربة. النسخة العامة محتاجة خدمة بحساب: --dart-define=TILES=...
const _tiles = String.fromEnvironment('TILES', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');

/// الاختبارات بتبدّلها عشان ماتطلعش على النت
TileProvider Function() mapTiles = NetworkTileProvider.new;

const _blue = Color(0xFF2F6FA8);
const _cairo = LatLng(30.0444, 31.2357);

/// «200 متر»، «1.5 كم»
String far(num m) => m < 1000 ? '${m < 100 ? m.round() : (m / 10).round() * 10} متر' : '${num2((m / 100).round() / 10)} كم';

/// من إمتى: «من 5 دقايق»
String ago(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  return m < 1 ? 'دلوقتي' : m < 60 * 24 ? 'من ${howLong(m < 60 ? m : (m / 60).round() * 60)}' : when(d);
}

/// نقطة بقالها ساعة مش «دلوقتي»: الموبايل فاصل أو نايم، فالدبوس بيبهت والسطر بيحمرّ
bool _stale(Json t) => DateTime.now().difference(at(t['at'])).inMinutes >= 60;

LatLng spotOf(Json p) => LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble());

Future<void> openOutside(BuildContext context, num lat, num lng) => openPage(context, 'https://www.google.com/maps/search/?api=1&query=$lat,$lng');

class _Map extends StatelessWidget {
  const _Map({required this.options, this.controller, this.layers = const []});
  final MapOptions options;
  final MapController? controller;
  final List<Widget> layers;
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterMap(mapController: controller, options: options, children: [
          TileLayer(urlTemplate: _tiles, userAgentPackageName: 'com.beitna.families', tileProvider: mapTiles(), maxNativeZoom: 19),
          ...layers,
          Align(
              alignment: Alignment.bottomLeft,
              child: Material(
                  color: const Color(0xCCFFFFFF),
                  child: InkWell(
                      onTap: () => openPage(context, 'https://www.openstreetmap.org/copyright'),
                      child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text('© OpenStreetMap contributors', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: 11)))))),
        ]),
      );
}

/// وش حد على الخريطة، وسنّه على المكان بالظبط
class _Pin extends StatelessWidget {
  const _Pin(this.s, this.id, this.old);
  final Store s;
  final int id;
  final bool old;
  @override
  Widget build(BuildContext context) => Opacity(
      opacity: old ? .6 : 1,
      child: Column(children: [
        Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24), bottom: Radius.circular(11)),
                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2))]),
            child: Face(s, id, size: 40)),
        const CustomPaint(size: Size(14, 8), painter: _Tip()),
      ]));
}

class _Tip extends CustomPainter {
  const _Tip();
  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(Path()..addPolygon([Offset.zero, Offset(size.width, 0), Offset(size.width / 2, size.height)], true), Paint()..color = Colors.white);
  @override
  bool shouldRepaint(_Tip old) => false;
}

/// الكبير الأول، عشان نطاق «المنطقة كلها» مايغطيش على البيت اللي في نصه
List<Widget> _zones(List<Json> all) {
  final places = [...all]..sort((a, b) => (b['radius'] as num).compareTo(a['radius'] as num));
  return [
    CircleLayer(circles: [
      for (final z in places)
        CircleMarker(
            point: spotOf(z),
            radius: (z['radius'] as num).toDouble(),
            useRadiusInMeter: true,
            color: (z['home'] == 1 ? teal : _blue).withValues(alpha: .1),
            borderColor: z['home'] == 1 ? teal : _blue,
            borderStrokeWidth: 2),
    ]),
    MarkerLayer(markers: [
      for (final z in places)
        Marker(point: spotOf(z), width: 30, height: 30, child: Tooltip(message: z['name'], child: IconTile(z['icon'], tint: Colors.white, size: 30))),
    ]),
  ];
}

/// الأولاد اللي مشغّلين المكان، والأماكن وتنبيهاتها
class MapPage extends StatefulWidget {
  const MapPage(this.s, {super.key});
  final Store s;
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  final map = MapController();

  @override
  void dispose() {
    map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, places = s.list('places'), track = s.map('track');
    final on = [for (final k in s.children) if (track['${k['id']}']?['lat'] != null) k];
    final spots = [for (final k in on) spotOf(track['${k['id']}']), for (final z in places) if (z['home'] == 1) spotOf(z)];
    final wide = spots.length > 1 && spots.any((x) => const Distance()(x, spots.first) > 60);
    return LayoutBuilder(
      builder: (context, box) => Column(children: [
        SizedBox(
            height: min(380, box.maxHeight * .46),
            child: _Map(
                controller: map,
                options: MapOptions(
                    initialCenter: spots.firstOrNull ?? _cairo,
                    initialZoom: spots.isEmpty ? 10 : 15.5,
                    initialCameraFit: wide ? CameraFit.coordinates(coordinates: spots, padding: const EdgeInsets.fromLTRB(50, 70, 50, 40), maxZoom: 16) : null),
                layers: [
                  ..._zones(places),
                  MarkerLayer(markers: [
                    for (final k in on)
                      Marker(
                          point: spotOf(track['${k['id']}']),
                          width: 46,
                          height: 54,
                          alignment: Alignment.topCenter,
                          child: _Pin(s, k['id'], _stale(track['${k['id']}']))),
                  ]),
                ])),
        Expanded(
            child: PageList(store: s, children: [
          const SizedBox(height: 10),
          if (s.children.isEmpty) const Empty('لما الأولاد يدخلوا التطبيق، كل واحد يقدر يشغّل مكانه من موبايله ويظهر هنا'),
          for (final k in s.children) _kid(context, k, track['${k['id']}']),
          Section('الأماكن والتنبيهات', action: TextButton(onPressed: () => _edit(context, null), child: const Text('ضيف مكان'))),
          if (places.isEmpty) const Empty('ابدأ بالبيت: ارسم حواليه نطاق، ولو حد من الأولاد خرج براه يوصلك تنبيه'),
          for (final z in places)
            Panel(
                padding: const EdgeInsets.all(12),
                onTap: () => _edit(context, z),
                child: Line(IconTile(z['icon'], tint: z['home'] == 1 ? leaf : dew), z['name'], placeLine(s, z), end: go)),
          if (s.list('moves').isNotEmpty) const Section('خروج ودخول، آخر أسبوع'),
          if (s.list('moves').isNotEmpty) MovesCard(s),
        ])),
      ]),
    );
  }

  Widget _kid(BuildContext context, Json k, Json? t) {
    final w = widget.s.where(k['id']), has = t?['lat'] != null, low = (t?['battery'] ?? 100) <= 15;
    if (t == null) {
      return Panel(
          padding: const EdgeInsets.all(12),
          child: Line(Face(widget.s, k['id'], size: 46, dim: true), k['name'],
              '${say(k, 'لسه ماشغّلش مكانه. بيشغّله من موبايله', 'لسه ماشغّلتش مكانها. بتشغّله من موبايلها')}: ركني، وبعدها «مكاني»'));
    }
    return Panel(
        padding: const EdgeInsets.all(12),
        onTap: has ? () => map.move(spotOf(t), 16) : null,
        child: Line(
            Face(widget.s, k['id'], size: 46),
            has ? '${k['name']}${w == null || placeWord(w).isEmpty ? '' : '، ${placeWord(w)}'}' : k['name'],
            has ? ['آخر إشارة ${ago(at(t['at']))}', if (t['battery'] != null) 'شحن ${t['battery']}%'].join('، ') : 'شغّال، ومستنيين أول إشارة',
            late: low || (has && _stale(t)),
            end: has
                ? IconButton(tooltip: 'افتح في خرايط جوجل', onPressed: () => openOutside(context, t['lat'], t['lng']), icon: const Icon(Icons.directions_rounded, color: teal))
                : null));
  }

  void _edit(BuildContext context, Json? z) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => PlacePage(widget.s, z)));
}

String placeLine(Store s, Json z) {
  final only = List<int>.from(z['kids']);
  return [
    'نطاق ${far(z['radius'])}',
    if (z['leave'] == 1 && z['arrive'] == 1) 'تنبيه خروج ووصول' else if (z['leave'] == 1) 'تنبيه خروج' else if (z['arrive'] == 1) 'تنبيه وصول' else 'من غير تنبيه',
    if (only.isNotEmpty) only.map(s.nameOf).join(' و'),
  ].join('، ');
}

class MovesCard extends StatelessWidget {
  const MovesCard(this.s, {super.key, this.user, this.most = 15});
  final Store s;
  final int? user;
  final int most;
  @override
  Widget build(BuildContext context) => Panel(
          child: Column(children: [
        for (final m in s.list('moves').where((m) => user == null || m['user'] == user).take(most))
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Icon(m['out'] == 1 ? Icons.logout_rounded : Icons.login_rounded, size: 18, color: m['out'] == 1 ? tomato : teal),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(
                        '${user == s.myId ? '' : '${s.nameOf(m['user'])} '}${m['out'] == 1 ? '${say(s.person(m['user']), 'خرج', 'خرجت')} من' : say(s.person(m['user']), 'وصل', 'وصلت')} ${m['name']}')),
                Text(when(at(m['at'])), style: faded.copyWith(fontSize: 13)),
              ])),
      ]));
}

/// مكان جديد أو تعديل: حرّك الخريطة لحد ما الدبوس يقف على المكان
class PlacePage extends StatefulWidget {
  const PlacePage(this.s, this.z, {super.key});
  final Store s;
  final Json? z;
  @override
  State<PlacePage> createState() => _PlacePageState();
}

const radii = [100, 150, 200, 300, 500, 1000, 2000, 3000, 5000, 10000, 20000, 50000];

class _PlacePageState extends State<PlacePage> {
  static const high = 270.0;
  final map = MapController();
  late final s = widget.s, z = widget.z;
  // أول مكان بيبقى البيت، لأن منه بنعرف مين جوه ومين برا
  late bool home = z == null ? !s.list('places').any((x) => x['home'] == 1) : z!['home'] == 1;
  late bool leave = z == null || z!['leave'] == 1, arrive = z == null || z!['arrive'] == 1;
  late final name = TextEditingController(text: z?['name'] ?? (home ? 'البيت' : ''));
  late String icon = z?['icon'] ?? (home ? '🏠' : '🏫');
  late int radius = z?['radius'] ?? 200;
  late final only = {...List<int>.from(z?['kids'] ?? const [])};
  late LatLng center = z != null
      ? spotOf(z!)
      : [for (final t in s.map('track').values) if (t['lat'] != null) spotOf(t), for (final x in s.list('places')) spotOf(x)].firstOrNull ?? _cairo;
  bool busy = false;

  @override
  void dispose() {
    map.dispose();
    name.dispose();
    super.dispose();
  }

  /// الزووم اللي بيخلّي النطاق كله باين
  double get zoom => (log(156543 * cos(center.latitude * pi / 180) * high * .34 / radius) / ln2).clamp(3, 18);

  void moveTo(LatLng to) {
    setState(() => center = to);
    map.move(to, zoom);
  }

  Future<void> here() async {
    setState(() => busy = true);
    final w = await whereNow(ask: true);
    if (!mounted) return;
    setState(() => busy = false);
    w == null ? toast(context, 'مقدرناش نعرف مكانك. افتح المكان في الموبايل واسمح للتطبيق') : moveTo(LatLng(w.lat, w.lng));
  }

  Future<void> save() async {
    final nav = Navigator.of(context);
    if (await run(context, s, 'place_save', {
      'id': z?['id'], 'name': name.text, 'icon': icon, 'lat': center.latitude, 'lng': center.longitude, 'radius': radius,
      'home': home, 'leave': leave, 'arrive': arrive, 'kids': only.toList(),
    }, ok: 'اتحفظ')) {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = s.map('track');
    final steps = [...{...radii, radius}]..sort();
    return Scaffold(
      appBar: AppBar(title: Text(z == null ? 'مكان جديد' : 'تعديل ${z!['name']}')),
      body: Column(children: [
        SizedBox(
            height: high,
            child: Stack(children: [
              _Map(
                  controller: map,
                  options: MapOptions(initialCenter: center, initialZoom: z == null && center == _cairo ? 10 : zoom, onPositionChanged: (c, byHand) {
                    if (byHand) setState(() => center = c.center);
                  }),
                  layers: [
                    CircleLayer(circles: [
                      CircleMarker(point: center, radius: radius.toDouble(), useRadiusInMeter: true, color: teal.withValues(alpha: .14), borderColor: teal, borderStrokeWidth: 2.5),
                    ]),
                  ]),
              const IgnorePointer(child: Center(child: Padding(padding: EdgeInsets.only(bottom: 40), child: Icon(Icons.location_pin, size: 44, color: tomato)))),
            ])),
        Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          const Text('حرّك الخريطة لحد ما الدبوس يقف على المكان.', style: faded),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (hasGps) ActionChip(avatar: const Icon(Icons.my_location_rounded, size: 18), label: Text(busy ? 'ثواني...' : 'مكاني دلوقتي'), onPressed: busy ? null : here),
            for (final k in s.children)
              if (track['${k['id']}']?['lat'] != null) ActionChip(label: Text('مكان ${k['name']} دلوقتي'), onPressed: () => moveTo(spotOf(track['${k['id']}']))),
          ]),
          Section('النطاق: ${far(radius)} من كل ناحية'),
          Slider(
              value: steps.indexOf(radius).toDouble(),
              max: steps.length - 1,
              divisions: steps.length - 1,
              label: far(radius),
              onChanged: (v) {
                setState(() => radius = steps[v.round()]);
                map.move(center, zoom);
              }),
          Text(radius < 200 ? 'النطاق الصغير ممكن يدّي تنبيه غلط، لأن الموبايل بيغلط في المكان بكام متر. 200 متر أو أكتر أحسن.' : 'لو حد خرج برا الدايرة دي يوصلك تنبيه.', style: faded),
          const SizedBox(height: 14),
          TextField(controller: name, maxLength: 30, decoration: const InputDecoration(labelText: 'اسم المكان', counterText: '', fillColor: Colors.white)),
          const SizedBox(height: 12),
          IconPicker(icon, (v) => setState(() => icon = v), first: const ['🏠', '🏫', '📚', '⚽', '👵', '🕌', '🏥', '🗺️']),
          const SizedBox(height: 14),
          Panel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('نبّهونا لو حد خرج من هنا'), value: leave, onChanged: (v) => setState(() => leave = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('نبّهونا لما حد يوصل'), value: arrive, onChanged: (v) => setState(() => arrive = v)),
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ده بيتنا'),
                    subtitle: const Text('منه بنعرف مين في البيت وننوّر شباكه'),
                    value: home,
                    onChanged: (v) => setState(() => home = v)),
              ])),
          if (s.children.length > 1) ...[
            const Text('التنبيه على مين؟', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              ChoiceChip(label: const Text('كل الأولاد'), selected: only.isEmpty, onSelected: (_) => setState(only.clear)),
              for (final k in s.children) FilterChip(label: Text(k['name']), selected: only.contains(k['id']), onSelected: (on) => setState(() => on ? only.add(k['id']) : only.remove(k['id']))),
            ]),
          ],
          const SizedBox(height: 18),
          FilledButton(onPressed: save, child: const Text('حفظ المكان')),
          if (z != null)
            TextButton(
                onPressed: () async {
                  final nav = Navigator.of(context);
                  if (await askAndRun(context, s, 'نشيل ${z!['name']}؟ التنبيهات بتاعته هتقف.', 'شيله', 'place_delete', {'id': z!['id']})) nav.pop();
                },
                child: const Text('شيل المكان', style: TextStyle(color: tomato))),
        ])),
      ]),
    );
  }
}

// ---------------------------------------------------------------- مكاني: صفحة الابن أو البنت
/// حالة المشاركة في سطر
String sharingLine(Store s) => s.map('track')['${s.myId}'] == null
    ? 'مقفول'
    : whereTrouble.value && sharesHere(s)
        ? 'واقف، دوس عشان يرجع'
        : 'ظاهر لـ${s.parents.map((p) => p['name']).join(' و')}';

class MyPlacePage extends StatefulWidget {
  const MyPlacePage(this.s, {super.key});
  final Store s;
  @override
  State<MyPlacePage> createState() => _MyPlacePageState();
}

class _MyPlacePageState extends State<MyPlacePage> {
  bool busy = false;

  Future<void> turnOn() async {
    final s = widget.s;
    setState(() => busy = true);
    final got = await askWhere(share: true);
    if (!mounted) return;
    if (got == 'yes') {
      // الموبايل ده هو اللي هيبعت، والخدمة بتقوم لوحدها أول ما السيرفر يقول إنها شغالة
      await shareFromHere(s, true);
      if (mounted && !await run(context, s, 'share_set', {'on': true}, ok: 'مكانك بقى ظاهر لـ${s.parents.map((p) => p['name']).join(' و')}')) await shareFromHere(s, false);
    } else {
      await _explain(got);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _explain(String got) async {
    if (got == 'no') return toast(context, 'من غير الإذن مش هنقدر نعرف المكان');
    if (got == 'rough') return toast(context, 'اختار «دقيق» لما الموبايل يسألك. التقريبي بيغلط بكام كيلو');
    final off = got == 'off';
    if (await confirm(context, off ? 'المكان مقفول في الموبايل نفسه. افتحه من الإعدادات وارجع.' : 'الموبايل رافض يدّي المكان للتطبيق. من الإعدادات: الأذونات، المكان، «أثناء استخدام التطبيق».', 'افتح الإعدادات')) {
      await openPhoneSettings(off);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, t = s.map('track')['${s.myId}'] as Json?, on = t != null, here = sharesHere(s);
    final names = s.parents.map((p) => p['name']).join(' و'), places = s.list('places');
    Widget fact(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: teal),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ]));
    return PageList(store: s, children: [
      const SizedBox(height: 8),
      Panel(
        color: on ? cream : Colors.white,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(on ? 'مكانك ظاهر لـ$names' : 'مكانك مقفول', style: Theme.of(context).textTheme.titleLarge),
          Text(
              !on
                  ? s.parents.isEmpty
                      ? 'لسه ماما أو بابا مش على التطبيق.'
                      : 'لو شغّلته، $names يطمّنوا إنك وصلت من غير ما يتصلوا كل شوية.'
                  : t['at'] == null
                      ? 'مستنيين أول إشارة من الموبايل'
                      : 'آخر إشارة ${ago(at(t['at']))}',
              style: faded),
          if (on && here)
            ValueListenableBuilder(
                valueListenable: whereTrouble,
                builder: (_, bad, _) => !bad
                    ? const SizedBox()
                    : Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          const Text('الموبايل بطّل يدّينا المكان. الإذن غالبًا اتقفل من الإعدادات.', style: TextStyle(color: tomato, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          FilledButton(onPressed: busy ? null : turnOn, child: const Text('رجّعه يشتغل')),
                        ]))),
          const SizedBox(height: 12),
          if (!on)
            hasGps
                ? FilledButton.icon(onPressed: busy || s.parents.isEmpty ? null : turnOn, icon: const Icon(Icons.my_location_rounded), label: Text(busy ? 'ثواني...' : 'شغّل مكاني'))
                : const Text('بيتشغّل من تطبيق الموبايل، مش من المتصفح.', style: TextStyle(fontWeight: FontWeight.w700))
          else ...[
            if (!here && hasGps) ...[
              const Text('شغال من جهاز تاني. لو ده موبايلك اللي معاك على طول:', style: faded),
              const SizedBox(height: 8),
              FilledButton(onPressed: busy ? null : turnOn, child: const Text('ابعت من الموبايل ده')),
              const SizedBox(height: 8),
            ],
            OutlinedButton(onPressed: () => run(context, s, 'share_set', {'on': false}, ok: 'اتقفل، وآخر مكان اتمسح'), child: const Text('اقفله')),
          ],
        ]),
      ),
      const Section('اتفاق واضح'),
      Panel(
          child: Column(children: [
        fact(Icons.visibility_rounded, names.isEmpty ? 'ماما وبابا بس اللي بيشوفوه.' : '$names بس اللي بيشوفوه. لا إخواتك ولا حد تاني.'),
        fact(Icons.pin_drop_rounded, 'بنحفظ آخر مكان بس، مش المشوار كله. ووقت خروجك ووصولك للأماكن اللي تحت بيتمسح بعد أسبوع.'),
        fact(Icons.notifications_active_rounded, 'فيه إشعار ثابت على موبايلك طول ما هو شغال، ومنه تقدر توقفه.'),
        fact(Icons.power_settings_new_rounded, 'تقدر تقفله في أي وقت، وهم هيعرفوا إنه اتقفل.'),
      ])),
      if (places.isNotEmpty) const Section('الأماكن اللي عليها تنبيه'),
      for (final z in places)
        Panel(padding: const EdgeInsets.all(12), child: Line(IconTile(z['icon'], tint: z['home'] == 1 ? leaf : dew), z['name'], [
          'نطاق ${far(z['radius'])}',
          if (z['leave'] == 1 && z['arrive'] == 1) 'بيعرفوا لما تخرج وتوصل' else if (z['leave'] == 1) 'بيعرفوا لما تخرج' else if (z['arrive'] == 1) 'بيعرفوا لما توصل',
        ].join('، '))),
      if (s.list('moves').isNotEmpty) const Section('اللي وصلهم عنك'),
      if (s.list('moves').isNotEmpty) MovesCard(s, user: s.myId),
    ]);
  }
}
