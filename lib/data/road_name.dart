/// So khớp tên đường giữa các nguồn dữ liệu (TomTom, Mapbox, OpenStreetMap, dữ liệu thành phố) vốn viết khác nhau:
/// "Tully Rd" = "Tully Road" = "S. Tully Road"; "Hwy 17" = "CA-17" = "State Route 17".
class RoadName {
  static const _types = {
    'street', 'st', 'avenue', 'ave', 'av', 'boulevard', 'blvd', 'road', 'rd', 'drive', 'dr', 'lane', 'ln', 'court', 'ct',
    'place', 'pl', 'parkway', 'pkwy', 'highway', 'hwy', 'freeway', 'fwy', 'expressway', 'expy', 'way', 'circle', 'cir',
    'terrace', 'ter', 'trail', 'trl', 'loop', 'alley', 'aly', 'square', 'sq', 'plaza', 'plz', 'row', 'path', 'pike',
  };
  static const _dirs = {
    'n', 's', 'e', 'w', 'ne', 'nw', 'se', 'sw', 'north', 'south', 'east', 'west', 'northeast', 'northwest', 'southeast',
    'southwest',
  };
  // từ phổ biến không đủ để phân biệt hai con đường ("San Carlos" và "San Fernando" đều bắt đầu bằng "San")
  static const _common = {
    'san', 'santa', 'el', 'la', 'las', 'los', 'de', 'del', 'the', 'saint', 'mt', 'mount', 'lake', 'new', 'old', 'jr', 'sr',
  };
  static const _ordinals = {
    'first': '1st', 'second': '2nd', 'third': '3rd', 'fourth': '4th', 'fifth': '5th', 'sixth': '6th', 'seventh': '7th',
    'eighth': '8th', 'ninth': '9th', 'tenth': '10th', 'eleventh': '11th', 'twelfth': '12th',
  };
  // "CA 85", "US-101", "I-280", "SR 87", "State Route 85", "Highway 17", "Hwy 17"
  static final _route = RegExp(r'\b(?:state route|interstate|route|highway|hwy|ca|us|sr|rt|i)\b[\s\-]*(\d{1,3})\b');

  static String _fold(String s) {
    const from = 'àáâãäåèéêëìíîïòóôõöùúûüñç';
    const to = 'aaaaaaeeeeiiiiooooouuuunc';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : c);
    }
    return b.toString();
  }

  /// (số hiệu tuyến, tập từ lõi của tên). Trả null nếu không đủ dữ liệu.
  static (String?, Set<String>)? _core(String raw) {
    var s = _fold(raw).replaceAll(RegExp(r'\([^)]*\)'), ' '); // bỏ phần trong ngoặc, vd. "(Cunningham Park)"
    final m = _route.firstMatch(s);
    if (m != null) return (m.group(1), <String>{});
    s = s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    if (s.isEmpty) return null;
    final tokens = {
      for (final w in s.split(' '))
        if (w.isNotEmpty && !_types.contains(w) && !_dirs.contains(w)) _ordinals[w] ?? w,
    };
    return (null, tokens);
  }

  /// true: cùng một con đường; false: chắc chắn là hai con đường khác nhau (không chung từ nào); null: không đủ dữ liệu
  /// để kết luận (thiếu tên, tên chỉ gồm loại đường, chung một phần, hoặc một bên là tên tuyến còn bên kia là tên thường —
  /// vd. "Hwy 85" với tên địa phương). Chỉ kết quả false mới dùng để loại một giới hạn.
  static bool? same(String? a, String? b) {
    if (a == null || b == null) return null;
    final ca = _core(a), cb = _core(b);
    if (ca == null || cb == null) return null;
    final ra = ca.$1, rb = cb.$1;
    if (ra != null || rb != null) {
      if (ra != null && rb != null) return ra == rb;
      return null;
    }
    var sa = ca.$2, sb = cb.$2;
    if (sa.isEmpty || sb.isEmpty) return null;
    // bỏ từ phổ biến để so (nếu bỏ hết thì giữ nguyên)
    final ka = sa.difference(_common), kb = sb.difference(_common);
    if (ka.isNotEmpty && kb.isNotEmpty) {
      sa = ka;
      sb = kb;
    }
    if (sa.containsAll(sb) || sb.containsAll(sa)) return true; // một tên nằm trọn trong tên kia
    if (sa.intersection(sb).isEmpty) return false; // không chung từ nào: hai con đường khác nhau
    return null; // chung một phần: không chắc, không kết luận
  }
}
