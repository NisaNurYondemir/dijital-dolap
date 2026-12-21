import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/models/outfit.dart';
import 'package:dijital_dolap/models/wear_entry.dart';
import 'package:dijital_dolap/widgets/wardrobe_picker_sheet.dart';

Map<String, dynamic> _item(int id, String category) => {
      'id': id,
      'user_id': 7,
      'category': category,
      'season': 'tum',
      'is_dirty': false,
      'needs_ironing': false,
      'is_ironed': false,
      'created_at': '2026-12-20T10:00:00',
    };

void main() {
  group('Giyim kaydı: fotoğraf ve sonradan eklenen parça', () {
    test('photo_path ve extra_ids okunur', () {
      final entry = WearEntry.fromJson({
        'id': 3,
        'worn_at': '2026-12-20T09:00:00',
        'clothes': [_item(1, 'tshirt'), _item(2, 'jean'), _item(9, 'atki')],
        'photo_path': 'uploads/wear/7_ab.jpg',
        'extra_ids': [9],
      });
      expect(entry.hasPhoto, isTrue);
      expect(entry.photoUrlFor('http://h:8000'),
          'http://h:8000/uploads/wear/7_ab.jpg');
      expect(entry.isExtra(9), isTrue);
      expect(entry.isExtra(1), isFalse);
    });

    test('kaydedilmiş kombinin fotoğrafı okunur ve kopyada korunur', () {
      final outfit = Outfit.fromJson({
        'id': 8,
        'clothes': [_item(1, 'tshirt'), _item(2, 'ceket')],
        'photo_path': 'uploads/wear/7_boy.jpg',
      });
      expect(outfit.photoUrlFor('http://h'), 'http://h/uploads/wear/7_boy.jpg');
      expect(outfit.copyWith(name: 'Ofis').hasPhoto, isTrue);
      expect(Outfit.fromJson({'id': 9, 'clothes': []}).hasPhoto, isFalse);
    });

    test('eski yanıtlarda alanlar yoksa boş kalır', () {
      final entry = WearEntry.fromJson({
        'id': 4,
        'clothes': [_item(1, 'tshirt')],
      });
      expect(entry.hasPhoto, isFalse);
      expect(entry.photoUrlFor('http://h'), isNull);
      expect(entry.extraIds, isEmpty);
    });
  });

  testWidgets('dolaptan parça seçici seçilenleri döner', (tester) async {
    final items = [
      ClothingItem.fromJson(_item(5, 'atki')),
      ClothingItem.fromJson(_item(6, 'ceket')),
    ];
    List<ClothingItem>? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await showModalBottomSheet<List<ClothingItem>>(
                context: context,
                isScrollControlled: true,
                builder: (_) => WardrobePicker(items: items, title: 'Ekle'),
              );
            },
            child: const Text('aç'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();

    final done = find.byKey(const Key('wardrobe-picker-done'));
    expect(tester.widget<FilledButton>(done).onPressed, isNull);

    await tester.tap(find.byKey(const Key('pick-5')));
    await tester.pump();
    expect(find.text('Ekle (1)'), findsOneWidget);
    await tester.tap(done);
    await tester.pumpAndSettle();

    expect(result?.map((c) => c.id), [5]);
  });
}
