bool trustedEndpoint(Uri endpoint) {
  if (endpoint.host.isEmpty || endpoint.userInfo.isNotEmpty) return false;
  return endpoint.scheme == 'https' ||
      (endpoint.scheme == 'http' &&
          const {
            'localhost',
            '127.0.0.1',
            '10.0.2.2',
            '::1',
          }.contains(endpoint.host));
}
