// İki seviyeli kategori taksonomisi. Backend `taxonomy.py` ile birebir
// aynı tutulmalıdır (tek kaynak orası; değişiklik iki tarafa da yapılır).
//
// `category` alanı ALT TÜR anahtarını tutar ("tshirt", "jean" ...);
// her alt tür bir ANA kategoriye bağlıdır ("ust", "alt" ...).

/// Ana kategori anahtarı -> Türkçe etiket. Sıra, arayüzdeki gösterim sırasıdır.
/// 'diger' yalnızca tanınmayan adlar içindir.
const Map<String, String> kMainCategories = {
  'ust': 'Üst giyim',
  'dis': 'Dış giyim',
  'alt': 'Alt giyim',
  'tek': 'Tek parça',
  'ayakkabi': 'Ayakkabı',
  'aksesuar': 'Aksesuar',
  'ic': 'İç giyim',
  'diger': 'Diğer',
};

/// Alt tür anahtarı -> (ana kategori, Türkçe etiket). Sıra gösterim sırasıdır.
const Map<String, ({String main, String label})> kSubtypes = {
  // Üst giyim
  'tshirt': (main: 'ust', label: 'Tişört'),
  'uzunkollu': (main: 'ust', label: 'Uzun kollu tişört'),
  'polo': (main: 'ust', label: 'Polo'),
  'atlet': (main: 'ust', label: 'Atlet'),
  'gomlek': (main: 'ust', label: 'Gömlek'),
  'bluz': (main: 'ust', label: 'Bluz'),
  'kazak': (main: 'ust', label: 'Kazak'),
  'sweatshirt': (main: 'ust', label: 'Sweatshirt'),
  'hoodie': (main: 'ust', label: 'Kapüşonlu'),
  'esofmanust': (main: 'ust', label: 'Eşofman üstü'),
  // Dış giyim
  'ceket': (main: 'dis', label: 'Ceket'),
  'blazer': (main: 'dis', label: 'Blazer'),
  'mont': (main: 'dis', label: 'Mont'),
  'kaban': (main: 'dis', label: 'Kaban'),
  'hirka': (main: 'dis', label: 'Hırka'),
  'yelek': (main: 'dis', label: 'Yelek'),
  'trenckot': (main: 'dis', label: 'Trençkot'),
  // Alt giyim
  'pantolon': (main: 'alt', label: 'Pantolon'),
  'jean': (main: 'alt', label: 'Jean'),
  'esofman': (main: 'alt', label: 'Eşofman altı'),
  'tayt': (main: 'alt', label: 'Tayt'),
  'sort': (main: 'alt', label: 'Şort'),
  'etek': (main: 'alt', label: 'Etek'),
  // Tek parça
  'elbise': (main: 'tek', label: 'Elbise'),
  'tulum': (main: 'tek', label: 'Tulum'),
  'takim elbise': (main: 'tek', label: 'Takım elbise'),
  // Ayakkabı
  'sneaker': (main: 'ayakkabi', label: 'Sneaker'),
  'ayakkabi': (main: 'ayakkabi', label: 'Klasik ayakkabı'),
  'loafer': (main: 'ayakkabi', label: 'Loafer/babet'),
  'topuklu': (main: 'ayakkabi', label: 'Topuklu'),
  'bot': (main: 'ayakkabi', label: 'Bot'),
  'cizme': (main: 'ayakkabi', label: 'Çizme'),
  'sandalet': (main: 'ayakkabi', label: 'Sandalet'),
  'terlik': (main: 'ayakkabi', label: 'Terlik'),
  // Aksesuar
  'sapka': (main: 'aksesuar', label: 'Şapka'),
  'bere': (main: 'aksesuar', label: 'Bere'),
  'sal': (main: 'aksesuar', label: 'Şal/atkı'),
  'kemer': (main: 'aksesuar', label: 'Kemer'),
  'canta': (main: 'aksesuar', label: 'Çanta'),
  // İç giyim
  'ic camasir': (main: 'ic', label: 'İç çamaşırı'),
  'corap': (main: 'ic', label: 'Çorap'),
};

/// Geriye dönük: alt tür anahtarı -> Türkçe etiket (kSubtypes'tan türetilir).
final Map<String, String> kCategoryLabels = {
  for (final e in kSubtypes.entries) e.key: e.value.label,
};

/// Haritada yoksa (ör. 'unknown') ham adı döndürür.
String categoryLabel(String category) {
  return kCategoryLabels[category] ?? (category == 'unknown' ? 'Bilinmeyen' : category);
}

/// Ana kategori etiketi; bilinmiyorsa ham anahtar.
String mainCategoryLabel(String? main) {
  if (main == null || main.isEmpty) return kMainCategories['diger']!;
  return kMainCategories[main] ?? main;
}

/// Alt türün ana kategorisi; tanınmazsa 'diger'.
String mainOf(String subtype) => kSubtypes[subtype]?.main ?? 'diger';

/// Ana kategorideki alt tür anahtarları (gösterim sırasıyla).
List<String> subtypesOf(String main) => [
      for (final e in kSubtypes.entries)
        if (e.value.main == main) e.key,
    ];

const Map<String, String> kSeasonLabels = {
  'tum': 'Tüm mevsimler',
  'yaz': 'Yaz',
  'kis': 'Kış',
  'ilkbahar': 'İlkbahar',
  'sonbahar': 'Sonbahar',
};

/// Backend desen anahtarı -> Türkçe etiket (pattern_rules.PATTERN_TYPES).
const Map<String, String> kPatternLabels = {
  'duz': 'Düz',
  'cizgili': 'Çizgili',
  'ekose': 'Ekose',
  'puantiyeli': 'Puantiyeli',
  'cicekli': 'Çiçekli',
  'geometrik': 'Geometrik',
  'hayvan': 'Hayvan desenli',
  'baskili': 'Baskılı',
  'diger': 'Dokulu/desenli',
  'bilinmiyor': 'Bilinmiyor',
};

String patternLabel(String? pattern) {
  if (pattern == null || pattern.isEmpty) return 'Bilinmiyor';
  return kPatternLabels[pattern] ?? pattern;
}

const Map<String, String> kPatternScaleLabels = {
  'ince': 'İnce',
  'orta': 'Orta',
  'iri': 'İri',
  'bilinmiyor': 'Bilinmiyor',
};