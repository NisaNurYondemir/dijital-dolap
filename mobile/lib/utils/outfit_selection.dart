import 'package:dijital_dolap/models/clothing_item.dart';

/// Bir kombinde tek parça olabilen ana kategoriler: yenisi öncekinin yerine
/// geçer. İstisnalar [_layerable] içinde.
const Set<String> _single = {'alt', 'tek', 'ayakkabi', 'dis'};

/// Üst giyim kat kat giyilebilir (tişört + gömlek + kazak gibi).
const int kMaxTops = 3;

const String _suit = 'takim elbise';

/// Mont ya da kabanın altına giyilebilen ince dış giyim.
const Set<String> _lightOuter = {'hirka', 'blazer', 'yelek'};
const Set<String> _coats = {'mont', 'kaban', 'trenckot'};

/// Aynı ana kategoriden olsa da birlikte giyilebilen iki tür: hırka + mont
/// ve etek + tayt.
bool _layerable(String a, String b) =>
    (_lightOuter.contains(a) && _coats.contains(b)) ||
    (_coats.contains(a) && _lightOuter.contains(b)) ||
    (a == 'etek' && b == 'tayt') ||
    (a == 'tayt' && b == 'etek');

/// Kombine parça eklemenin sonucu: [replaced] seçimden çıkacak parçalar;
/// [limitMessage] doluysa parça eklenmez ve bu mesaj gösterilir.
typedef SelectionChange = ({Set<int> replaced, String? limitMessage});

/// [item] seçili parçalara [current] eklenince ne olacağını belirler.
///
/// Aynı türden ikinci parça (iki tişört, iki çanta) öncekinin yerine geçer.
/// Türü bilinmeyen parçalara sınır uygulanmaz.
SelectionChange selectionChangeFor(
  ClothingItem item,
  List<ClothingItem> current,
) {
  final main = item.effectiveMainCategory;
  if (main == 'diger') return (replaced: const {}, limitMessage: null);
  final replaced = {
    for (final c in current)
      if (c.category == item.category ||
          (_single.contains(main) &&
              c.effectiveMainCategory == main &&
              !_layerable(c.category, item.category)))
        c.id,
  };
  if (main == 'ust' && replaced.isEmpty) {
    final tops = current.where((c) => c.effectiveMainCategory == 'ust').length;
    if (tops >= kMaxTops) {
      return (
        replaced: const {},
        limitMessage: 'Bir kombinde en fazla $kMaxTops üst olabilir. '
            'Önce birini çıkar.',
      );
    }
  }
  return (replaced: replaced, limitMessage: null);
}

/// Kombinde eksik kalan parçaları söyler; kombin tamamsa null.
///
/// Her kombinde ayakkabı, yanında üst + alt ya da tek parça bulunur; takım
/// elbisenin içine ayrıca bir üst gerekir. Sunucu da aynı kuralı denetler
/// (backend outfit_rules.py). [ownsShoes] false ise (dolapta hiç ayakkabı
/// yok) ayakkabı istenmez.
String? missingPieceMessage(List<ClothingItem> items, {bool ownsShoes = true}) {
  final mains = {for (final i in items) i.effectiveMainCategory};
  // Türü bilinmeyen parça eksik sanılan parça olabilir; kullanıcı engellenmez.
  if (mains.contains('diger')) return null;
  final hasTop = mains.contains('ust');
  final hasBottom = mains.contains('alt');
  final missing = <String>[];
  if (items.any((i) => i.category == _suit)) {
    if (!hasTop) missing.add('takım elbisenin içine bir üst');
  } else if (!mains.contains('tek')) {
    if (!hasTop && !hasBottom) {
      missing.add('üst ve alt giyim ya da elbise');
    } else if (!hasTop) {
      missing.add('üst giyim');
    } else if (!hasBottom) {
      missing.add('alt giyim');
    }
  }
  if (ownsShoes && !mains.contains('ayakkabi')) missing.add('ayakkabı');
  return missing.isEmpty ? null : 'Kombinde eksik: ${missing.join(', ')}';
}
