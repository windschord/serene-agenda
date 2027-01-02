import 'package:material_ui/material_ui.dart';

// REQ-0036: Serene Agenda独自モチーフのアプリアイコン適用（TDD placeholder）
class SereneBrandIcon extends StatelessWidget {
  final double size;
  final String semanticLabel;

  const SereneBrandIcon({
    super.key,
    this.size = 24,
    this.semanticLabel = 'Serene Agenda',
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: size, height: size);
  }
}
