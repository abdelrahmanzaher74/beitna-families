// أرقام التليفونات جوه الكلام: ترتيبها يفضل مظبوط، ويتداس عليها تتصل

/// الكيبورد العربي بيكتب ٣ بدل 3
String toLatin(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  return s.split('').map((c) => ar.contains(c) ? '${ar.indexOf(c)}' : (c == '٫' ? '.' : c)).join();
}

final _number = RegExp('[+]?[0-9٠-٩]+(?:[ -][0-9٠-٩]+)*');
final _date = RegExp(r'^\d{1,2}[ -]\d{1,2}[ -]\d{2,4}$');

/// الرقم جاهز للاتصال لو شكله رقم تليفون: أوله صفر أو + وطوله معقول ومش تاريخ
String? phoneOf(String part) {
  final n = toLatin(part), digits = n.replaceAll(RegExp('[ -]'), '');
  return RegExp(r'^[+0]\d{6,14}$').hasMatch(digits) && !_date.hasMatch(n) ? digits : null;
}

/// أرقام التليفونات اللي جوه الكلام، مكتوبة زي ما صاحبها كتبها
List<String> phonesIn(String t) => {
      for (final m in _number.allMatches(t))
        if (phoneOf(m[0]!) != null) m[0]! else ...m[0]!.split(RegExp('[ -]')).where((g) => phoneOf(g) != null)
    }.toList();

/// «0100 000 0000» جوه كلام عربي بيتعرض بالمقلوب، «0000 000 0100». العلامات دي بتثبّت ترتيبه
String tidy(String t) => t.replaceAllMapped(_number, (m) {
      final parts = m[0]!.split(RegExp('[ -]'));
      final long = parts.length > 1 && parts.every((g) => g.length > 2);
      if (!m[0]!.startsWith('+') && !long && (parts.length == 1 || phoneOf(m[0]!) == null)) return m[0]!;
      return '\u200E${m[0]!.replaceAll(' ', '\u00A0')}\u200E';
    });
