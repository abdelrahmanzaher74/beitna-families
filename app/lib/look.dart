// شكل التطبيق: الألوان، الخط، والقطع اللي كل الشاشات بتتبني منها.
import 'package:flutter/material.dart';

import 'store.dart';

/// «شبابيك البيت»: حيطة رملي، شيش أخضر، طوب، ونور أصفر.
/// النور الأصفر ليه معنى واحد في كل التطبيق: ده اللي شغال أو متختار دلوقتي.
const ink = Color(0xFF1E2B4A);
const soft = Color(0xFF57637D);
const pale = Color(0xFF8E99AD);
const teal = Color(0xFF2E7D64);
const pine = Color(0xFF1F5C49);
const yolk = Color(0xFFFFD667);
const tomato = Color(0xFFB8432F);
const sand = Color(0xFFEBCFA4);
const stone = Color(0xFFC99B63);
const mist = Color(0xFFEEF2F7);
const line = Color(0xFFD9E1EB);
const leaf = Color(0xFFDDEFE8);
const cream = Color(0xFFFFF3CF);
const blush = Color(0xFFF8E1DA);
const lilac = Color(0xFFE8E4F6);
const dew = Color(0xFFDCEAF6);
const faded = TextStyle(color: soft);

/// خط اسم العيلة وعناوين الصفحات الكبيرة بس
const sign = TextStyle(fontFamily: 'Rakkas', color: ink, height: 1.25);

/// الرقم الكبير في كارت. السطر واسع عشان ديل الـ«ج» مايلمسش اللي تحته
const figure = TextStyle(fontSize: 38, fontWeight: FontWeight.w800, height: 1.45);

ThemeData beitnaTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: teal).copyWith(
      primary: teal,
      onPrimary: Colors.white,
      primaryContainer: leaf,
      onPrimaryContainer: pine,
      secondary: yolk,
      onSecondary: ink,
      secondaryContainer: const Color(0xFFE2E9F1),
      onSecondaryContainer: ink,
      surface: Colors.white,
      onSurface: ink,
      onSurfaceVariant: soft,
      outline: pale,
      outlineVariant: line,
      error: tomato,
      surfaceTint: Colors.transparent);
  const body = TextStyle(fontFamily: 'Almarai', color: ink);
  final text = TextTheme(
      displaySmall: body.copyWith(fontSize: 34, fontWeight: FontWeight.w800, height: 1.3),
      headlineSmall: body.copyWith(fontSize: 24, fontWeight: FontWeight.w800, height: 1.35),
      titleLarge: body.copyWith(fontSize: 20, fontWeight: FontWeight.w800, height: 1.35),
      titleMedium: body.copyWith(fontSize: 17, fontWeight: FontWeight.w800, height: 1.4),
      titleSmall: body.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
      bodyLarge: body.copyWith(fontSize: 16, height: 1.45),
      bodyMedium: body.copyWith(fontSize: 15, height: 1.45),
      bodySmall: body.copyWith(fontSize: 13, height: 1.4, color: soft),
      labelLarge: body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
      labelMedium: body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700),
      labelSmall: body.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700));
  RoundedRectangleBorder round(double r) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
  ButtonStyle button(ButtonStyle s) => s.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(64, 48)), shape: WidgetStatePropertyAll(round(13)), textStyle: WidgetStatePropertyAll(text.labelLarge));
  // مش Outline، عشان اسم الخانة يطلع جواها مش على حرفها
  UnderlineInputBorder field(BorderSide side) => UnderlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: side);

  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Almarai',
    textTheme: text,
    scaffoldBackgroundColor: mist,
    appBarTheme: AppBarTheme(
        backgroundColor: mist, foregroundColor: ink, scrolledUnderElevation: 0, titleTextStyle: text.titleLarge, iconTheme: const IconThemeData(color: ink)),
    bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: line,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26)))),
    dialogTheme: DialogThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, shape: round(22), contentTextStyle: text.bodyLarge),
    inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: mist,
        border: field(BorderSide.none),
        enabledBorder: field(BorderSide.none),
        focusedBorder: field(const BorderSide(color: teal, width: 2)),
        labelStyle: faded,
        hintStyle: faded,
        helperStyle: text.bodySmall,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
    filledButtonTheme: FilledButtonThemeData(style: button(FilledButton.styleFrom())),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: button(OutlinedButton.styleFrom(foregroundColor: ink, backgroundColor: Colors.white, side: const BorderSide(color: line, width: 1.5)))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: teal, shape: round(12), textStyle: text.labelLarge)),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.selected) ? yolk : Colors.white),
            foregroundColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.disabled) ? pale : ink),
            side: const WidgetStatePropertyAll(BorderSide(color: line, width: 1.5)),
            shape: WidgetStatePropertyAll(round(11)))),
    chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: yolk,
        disabledColor: mist,
        showCheckmark: false,
        side: WidgetStateBorderSide.resolveWith((x) => BorderSide(color: x.contains(WidgetState.selected) ? const Color(0xFFE8B93C) : line, width: 1.5)),
        shape: round(12),
        labelStyle: text.titleSmall,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8)),
    navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: yolk,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((x) => text.labelMedium?.copyWith(color: x.contains(WidgetState.selected) ? ink : soft)),
        iconTheme: WidgetStateProperty.resolveWith((x) => IconThemeData(color: x.contains(WidgetState.selected) ? ink : soft))),
    tabBarTheme: TabBarThemeData(
        indicator: BoxDecoration(color: yolk, borderRadius: BorderRadius.circular(12)),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: ink,
        unselectedLabelColor: soft,
        labelStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        unselectedLabelStyle: text.titleSmall,
        splashBorderRadius: BorderRadius.circular(12)),
    listTileTheme: ListTileThemeData(titleTextStyle: text.bodyLarge, subtitleTextStyle: text.bodyMedium?.copyWith(color: soft), iconColor: ink, shape: round(12)),
    snackBarTheme: SnackBarThemeData(
        backgroundColor: ink, contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white), actionTextColor: yolk, shape: round(14), behavior: SnackBarBehavior.floating),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: teal, linearTrackColor: line),
    sliderTheme: const SliderThemeData(activeTrackColor: teal, thumbColor: teal, inactiveTrackColor: line, showValueIndicator: ShowValueIndicator.never),
    dividerTheme: const DividerThemeData(color: line, space: 1),
    iconTheme: const IconThemeData(color: ink),
    checkboxTheme: CheckboxThemeData(shape: round(5), side: const BorderSide(color: pale, width: 2)),
  );
}

/// مربع ملوّن جواه إيموجي أو أيقونة
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.tint = mist, this.color = ink, this.size = 44});
  final Object icon;
  final Color tint, color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(size * .3)),
      child: switch (icon) {
        final IconData i => Icon(i, color: color, size: size * .54),
        // الإيموجي جزء من الرسمة، فمايكبرش مع الخط ويطلع برا المربع
        final x => Text('$x', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * .5, height: 1.2)),
      });
}

const _faces = [Color(0xFF2E7D64), Color(0xFFB8432F), Color(0xFF7B5EA7), Color(0xFF2F6FA8), Color(0xFFA84B75), Color(0xFF9A6218), Color(0xFF55752B), Color(0xFF3D4F85)];
Color colorOf(int id) => _faces[id % _faces.length];

/// كل واحد شباك: أول حرف من اسمه، ولونه ثابت في كل الشاشات
class Face extends StatelessWidget {
  const Face(this.s, this.id, {super.key, this.size = 34, this.dim = false});
  final Store s;
  final int id;
  final double size;
  final bool dim;
  @override
  Widget build(BuildContext context) {
    final name = s.nameOf(id);
    return Tooltip(
      message: name,
      child: Opacity(
        opacity: dim ? .35 : 1,
        child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: colorOf(id), borderRadius: BorderRadius.vertical(top: Radius.circular(size / 2), bottom: Radius.circular(size * .2))),
            child: Text(name.characters.first,
                textScaler: TextScaler.noScaling, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * .46, height: 1.1))),
      ),
    );
  }
}

class Faces extends StatelessWidget {
  const Faces(this.s, this.ids, {super.key, this.size = 30, this.dim = false});
  final Store s;
  final Iterable<int> ids;
  final double size;
  final bool dim;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 5, runSpacing: 5, children: [for (final id in ids) Face(s, id, size: size, dim: dim)]);
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ?action,
        ]),
      );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color = Colors.white, this.onTap, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
}

/// أيقونة، وعنوان، وسطر تحته: أكتر شكل متكرر في التطبيق
class Line extends StatelessWidget {
  const Line(this.lead, this.title, this.sub, {super.key, this.end, this.late = false, this.more});
  final Widget lead;
  final String title;
  final String? sub;
  final Widget? end;

  /// ميعادها جه أو عدّى
  final bool late;

  /// حاجة تحت الكلام، بعرض الكلام
  final Widget? more;
  @override
  Widget build(BuildContext context) => Row(children: [
        lead,
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.35)),
          if (sub?.isNotEmpty ?? false)
            Text(sub!, style: TextStyle(fontSize: 14, height: 1.4, color: late ? tomato : soft, fontWeight: late ? FontWeight.w700 : null)),
          ?more,
        ])),
        if (end != null) ...[const SizedBox(width: 8), end!],
      ]);
}

const go = Icon(Icons.chevron_right, color: pale);

/// كارت بيودّي لصفحة
class LinkCard extends StatelessWidget {
  const LinkCard(this.icon, this.title, this.sub, {super.key, this.onTap, this.color = Colors.white, this.tint = mist, this.iconColor = ink});
  final Object icon;
  final String title, sub;
  final VoidCallback? onTap;
  final Color color, tint, iconColor;
  @override
  Widget build(BuildContext context) =>
      Panel(color: color, onTap: onTap, padding: const EdgeInsets.all(14), child: Line(IconTile(icon, tint: tint, color: iconColor), title, sub, end: onTap == null ? null : go));
}

/// شاشة لسه مفيهاش حاجة: شباك مقفول وسطر بيقول تعمل إيه
class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 20),
      child: Column(children: [
        const ExcludeSemantics(child: CustomPaint(size: Size(46, 46), painter: _Shut())),
        const SizedBox(height: 10),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(color: soft, height: 1.55)),
      ]));
}

class _Shut extends CustomPainter {
  const _Shut();
  @override
  void paint(Canvas canvas, Size size) {
    final o = Rect.fromLTWH(size.width * .16, 2, size.width * .68, size.height - 8), p = Paint()..color = const Color(0xFFC3D3D6);
    canvas.drawRRect(RRect.fromRectAndCorners(o, topLeft: Radius.circular(o.width / 2), topRight: Radius.circular(o.width / 2)), p);
    p
      ..color = mist
      ..strokeWidth = 2;
    canvas.drawLine(o.topCenter, o.bottomCenter, p);
    for (var y = o.top + 14; y < o.bottom - 3; y += 6) {
      canvas.drawLine(Offset(o.left + 5, y), Offset(o.center.dx - 4, y), p);
      canvas.drawLine(Offset(o.center.dx + 4, y), Offset(o.right - 5, y), p);
    }
    canvas.drawRect(Rect.fromLTRB(2, size.height - 5, size.width - 2, size.height - 1), p..color = const Color(0xFFD5DDE6));
  }

  @override
  bool shouldRepaint(_Shut old) => false;
}

/// قائمة صفحة موحدة: سحب للتحديث + مساحة تحت
class PageList extends StatelessWidget {
  const PageList({super.key, required this.store, required this.children});
  final Store store;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 48),
          children: children));
}

/// اختيار واحد من كذا، بشكل زراير صغيرة
class Pick<T> extends StatelessWidget {
  const Pick(this.options, this.value, this.onPick, {super.key});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final o in options.entries)
          ChoiceChip(label: Text(o.value), selected: o.key == value, onSelected: (_) => onPick(o.key)),
      ]);
}

/// كام كارت جنب بعض بنفس الطول، وعددهم على قد عرض الشاشة. واللي فاضل لوحده في الآخر بياخد الصف كله
class Cells extends StatelessWidget {
  const Cells(this.children, {super.key, this.wide = 180, this.min = 2});
  final List<Widget> children;
  final double wide;
  final int min;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / wide).floor().clamp(min, 5);
        return Column(children: [
          for (var i = 0; i < children.length; i += cols)
            if (children.length - i == 1) children[i] is Tile ? (children[i] as Tile).flat : SizedBox(width: double.infinity, child: children[i]) else IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = i; j < i + cols; j++) ...[
                  if (j > i) const SizedBox(width: 10),
                  Expanded(child: j < children.length ? children[j] : const SizedBox()),
                ],
              ]),
            ),
        ]);
      });
}

/// كارت مربع: أيقونة وعنوان وسطر بيقول الحال من غير ما تفتحه
class Tile extends StatelessWidget {
  const Tile(this.icon, this.title, this.line, {super.key, this.late = false, required this.onTap, this.tint = mist, this.color = ink, this.corner});
  final Object icon;
  final String title, line;
  final bool late;
  final VoidCallback onTap;
  final Color tint, color;
  final Widget? corner;

  /// نفس الكارت بعرض الصفحة
  Widget get flat =>
      Panel(onTap: onTap, padding: const EdgeInsets.all(14), child: Line(IconTile(icon, tint: tint, color: color), title, line, late: late, end: corner ?? go));

  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [IconTile(icon, tint: tint, color: color), const Spacer(), ?corner]),
          const SizedBox(height: 10),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.3)),
          const SizedBox(height: 2),
          Text(line, style: TextStyle(fontSize: 14, height: 1.35, color: late ? tomato : soft, fontWeight: late ? FontWeight.w700 : null)),
        ]),
      );
}
