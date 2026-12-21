import 'package:material_ui/material_ui.dart';

class CampusMapPage extends StatelessWidget {
  const CampusMapPage({super.key, this.room = ''});
  final String room;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(room.isEmpty ? '校园地图' : '校园地图 · $room')),
    body: SafeArea(
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 8,
        child: SizedBox.expand(
          child: Image.asset(
            'assets/campus_map.jpg',
            fit: BoxFit.contain,
            semanticLabel: '威海职业学院校园地图，双指缩放',
          ),
        ),
      ),
    ),
  );
}
