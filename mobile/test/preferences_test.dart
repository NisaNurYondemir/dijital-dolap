import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/models/clothing_categories.dart';
import 'package:dijital_dolap/models/preferences.dart';
import 'package:dijital_dolap/widgets/preference_sections.dart';

Map<String, dynamic> serverJson() => {
      'hijab': false,
      'styles': ['klasik'],
      'palette': ['soguk'],
      'avoid_colors': [],
      'avoid_patterns': ['hayvan'],
      'shoes': 'rahat',
      'thermal': null,
      'repeat_days': 7,
      'schedule': {
        '0': ['school'],
      },
      'exclusions': {
        'all': [],
        'school': ['esofman', 'esofmanust', 'tayt'],
      },
      'onboarded': false,
      'options': {
        'styles': [
          {'key': 'klasik', 'label': 'Klasik / şık'},
          {'key': 'spor', 'label': 'Sportif'},
        ],
        'palette': [
          {'key': 'soguk', 'label': 'Soğuk tonlar'},
        ],
        'avoid_colors': [],
        'avoid_patterns': [
          {'key': 'hayvan', 'label': 'Hayvan desenli'},
        ],
        'shoes': [],
        'thermal': [],
        'repeat_days': [3, 7],
        'schedule_types': [
          {'key': 'school', 'label': 'Okul / Ders'},
        ],
        'exclusion_occasions': [
          {'key': 'all', 'label': 'Hiçbir kombinde'},
          {'key': 'school', 'label': 'Okul / Ders'},
        ],
        'hijab_suggested_exclusions': ['sort', 'atlet'],
      },
    };

void main() {
  test('atkı ve şal ayrı alt türler', () {
    expect(categoryLabel('atki'), 'Atkı');
    expect(categoryLabel('sal'), 'Şal');
    expect(mainOf('atki'), 'aksesuar');
    expect(categorySeasonDefault('atki'), {'kis'});
    expect(categorySeasonDefault('sal'), isEmpty); // şal her mevsim
  });

  test('tercihler sunucu biçimiyle gidip gelir', () {
    final p = UserPreferences.fromJson(serverJson());
    expect(p.styles, {'klasik'});
    expect(p.exclusions['school'], {'esofman', 'esofmanust', 'tayt'});
    expect(p.options.repeatDays, [3, 7]);
    final json = p.toJson();
    expect(json['repeat_days'], 7);
    expect(json['schedule'], {
      '0': ['school'],
    });
    expect(json.containsKey('options'), isFalse);
  });

  test('tesettür açılınca önerilen parçalar her kombinden çıkarılır', () {
    final p = UserPreferences.fromJson(serverJson())..hijab = true;
    p.applyHijabSuggestions();
    expect(p.exclusions['all'], {'sort', 'atlet'});
  });

  testWidgets('okulda tayt seçimi kaldırılabilir', (tester) async {
    final p = UserPreferences.fromJson(serverJson());
    var changes = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ExclusionsSection(prefs: p, onChanged: () => changes++),
        ),
      ),
    ));
    await tester.tap(find.widgetWithText(FilterChip, 'Tayt').first);
    expect(p.exclusions['school']!.contains('tayt'), isFalse);
    expect(changes, 1);
  });
}
