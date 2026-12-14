import 'dart:convert';
import 'dart:io';

// El piloto usa un certificado de servidor específico para esta IP, sin clave
// privada. Se mantienen la verificación de nombre y las raíces del sistema.
void configurePilotTls(String baseUrl) {
  if (Uri.tryParse(baseUrl)?.host != '3.18.3.0') return;
  const certificate = String.fromEnvironment('KADIR_TLS_CERT');
  if (certificate.isEmpty) return;
  final pem =
      '-----BEGIN CERTIFICATE-----\n$certificate\n-----END CERTIFICATE-----\n';
  SecurityContext.defaultContext.setTrustedCertificatesBytes(ascii.encode(pem));
}
