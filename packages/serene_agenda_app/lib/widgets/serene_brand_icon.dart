import 'package:material_ui/material_ui.dart';

// REQ-0036: Serene Agenda独自モチーフのアプリアイコン適用
/// Displays the custom Serene Agenda brand icon asset.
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
    return Image.asset(
      'assets/branding/serene_agenda_icon.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: semanticLabel,
    );
  }
}
