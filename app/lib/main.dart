import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'features/auth/data/auth_service.dart';
import 'features/auth/data/pilot_tls_stub.dart'
    if (dart.library.io) 'features/auth/data/pilot_tls.dart';
import 'features/splash/presentation/screens/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configurePilotTls(AuthService.baseUrl);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const KadirApp());
}

class KadirApp extends StatelessWidget {
  const KadirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KADIR',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}
