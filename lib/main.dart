import 'package:material_ui/material_ui.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Book Catalogue 2',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home ?? const HomeScreen(),
    );
  }
}
