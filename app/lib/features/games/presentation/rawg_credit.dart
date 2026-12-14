import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class RawgCredit extends StatelessWidget {
  final Color color;
  const RawgCredit(this.color, {super.key});

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(Uri.https('rawg.io', '/'))) return;
    } catch (_) {
      // Algunos dispositivos no tienen navegador.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Visita https://rawg.io/ para ver el catálogo.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => _open(context),
    style: TextButton.styleFrom(
      foregroundColor: color,
      visualDensity: VisualDensity.compact,
    ),
    child: const Text('Datos de RAWG ↗', style: TextStyle(fontSize: 12)),
  );
}
