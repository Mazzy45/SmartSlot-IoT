import 'package:material_ui/material_ui.dart';
import 'live_page.dart';
import 'analytics_page.dart';

void main() => runApp(const ParkGuideApp());

class ParkGuideApp extends StatelessWidget {
  const ParkGuideApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ParkGuide',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('ParkGuide — Smart Parking Dashboard'),
            bottom: const TabBar(tabs: [
              Tab(icon: Icon(Icons.local_parking), text: 'Live'),
              Tab(icon: Icon(Icons.insights), text: 'Analytics'),
            ]),
          ),
          body: const TabBarView(children: [LivePage(), AnalyticsPage()]),
        ),
      ),
    );
  }
}
