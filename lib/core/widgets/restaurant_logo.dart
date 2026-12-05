import 'package:flutter/material.dart';

/// Displays the supplied artwork without its rectangular outer margins.
/// The original image and lettering are preserved in the bundled asset.
class RestaurantLogo extends StatelessWidget {
  const RestaurantLogo({super.key, this.size = 48});

  static const assetPath = 'assets/branding/thalarana_logo.jpg';
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Thal Arana Restaurant logo',
    child: ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipOval(
          child: Stack(
            children: [
              // The circular artwork occupies (16, 105, 870, 870) in the
              // supplied 896 x 1195 photograph. Crop only its outer margin.
              Positioned(
                left: -size * 16 / 870,
                top: -size * 105 / 870,
                width: size * 896 / 870,
                height: size * 1195 / 870,
                child: Image.asset(
                  assetPath,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  cacheWidth:
                      (size *
                              MediaQuery.devicePixelRatioOf(context) *
                              896 /
                              870)
                          .ceil()
                          .clamp(64, 1024),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
