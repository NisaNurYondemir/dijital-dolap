import 'package:flutter/material.dart';
import 'package:dijital_dolap/data/api_client.dart';
import 'package:dijital_dolap/models/clothing_item.dart';
import 'package:dijital_dolap/theme/app_palette.dart';

/// Kıyafet fotoğrafının küçük, yuvarlak köşeli hâli. Fotoğraf kırpılmaz.
class ClothingThumb extends StatelessWidget {
  const ClothingThumb({
    super.key,
    required this.item,
    this.width = 80,
    this.height = 100,
  });

  final ClothingItem item;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final url = item.imagePath != null
        ? item.imageUrlFor(ApiClient.baseUrl)
        : null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        height: height,
        color: context.colors.tile,
        child: url != null
            ? Padding(
                padding: const EdgeInsets.all(5),
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, progress) => progress == null
                      ? child
                      : const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                  errorBuilder: (_, _, _) => _placeholder(context),
                ),
              )
            : _placeholder(context),
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    final color = item.color ?? context.colors.tile;
    final light =
        ThemeData.estimateBrightnessForColor(color) == Brightness.light;
    return Container(
      color: color,
      child: Icon(
        Icons.checkroom,
        color: light ? context.colors.onTile : Colors.white,
      ),
    );
  }
}
