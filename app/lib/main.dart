import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_colors.dart';
import 'core/widgets/screen_transitions.dart';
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

class KadirApp extends StatefulWidget {
  const KadirApp({super.key});

  @override
  State<KadirApp> createState() => _KadirAppState();
}

class _KadirAppState extends State<KadirApp> {
  KadirPaletteMode _palette = KadirPaletteMode.orbita;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<KadirPaletteChanged>(
      onNotification: (event) {
        if (_palette != event.mode) setState(() => _palette = event.mode);
        return true;
      },
      child: MaterialApp(
        title: 'KADIR',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          pageTransitionsTheme: PageTransitionsTheme(
            builders: {
              ...const PageTransitionsTheme().builders,
              TargetPlatform.android: KadirPageTransitions(
                fallbackColor: AppColors.fromMode(_palette).bgMain,
              ),
            },
          ),
        ),
        home: const SplashScreen(),
      ),
    );
  }
}
