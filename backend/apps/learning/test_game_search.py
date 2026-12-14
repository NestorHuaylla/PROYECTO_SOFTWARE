import json
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

from django.core.cache import cache
from django.test import SimpleTestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

from apps.users.models import Usuario


@override_settings(
    RAWG_API_KEY='dummy-catalog-key',
    TUTOR_CACHE_ALIAS='default',
    CACHES={'default': {'BACKEND': 'django.core.cache.backends.locmem.LocMemCache',
                        'LOCATION': 'rawg-tests'}},
)
class GameSearchTests(SimpleTestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()
        self.url = reverse('learning_games')
        user = Usuario(id_usuario=71, esta_activo=True)
        user.is_authenticated = True
        self.client.force_authenticate(user=user)
        connection = patch('apps.learning.game_search.HTTPSConnection')
        self.http = connection.start()
        self.addCleanup(connection.stop)
        self.connection = self.http.return_value
        self.response = self.connection.getresponse.return_value
        self.response.status = 200

    def test_search_requires_login_and_valid_title(self):
        self.assertEqual(APIClient().get(self.url, {'q': 'Doom'}).status_code, 401)
        for value in ('', 'x', '  ! ', 'x' * 81):
            self.assertEqual(self.client.get(self.url, {'q': value}).status_code, 400)
        self.http.assert_not_called()

    def test_games_with_same_title_and_cache(self):
        self.assertEqual(self.url, '/api/learning/videojuegos/')
        self.response.read.return_value = json.dumps({
            'next': '?key=dummy-catalog-key', 'results': [
                {'id': 42, 'name': 'DOOM', 'released': '1993-12-10', 'platforms': [
                    {'platform': {'name': 'PC'}}, {'platform': {'name': 'PC'}}, None,
                ]},
                {'id': 43, 'name': 'DOOM', 'released': '2016-05-13'},
                {'id': 43, 'name': 'Duplicado'}, {'id': -1}, None,
            ],
        }).encode()
        response = self.client.get(self.url, {'q': '  ＤＯＯＭ   II '})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {'resultados': [
            {'id': 42, 'nombre': 'DOOM', 'anio': 1993, 'plataformas': ['PC']},
            {'id': 43, 'nombre': 'DOOM', 'anio': 2016, 'plataformas': []},
        ]})
        self.http.assert_called_once_with('api.rawg.io', timeout=4)
        params = parse_qs(urlsplit(self.connection.request.call_args.args[1]).query)
        self.assertEqual(params['search'], ['DOOM II'])
        self.assertEqual(params['key'], ['dummy-catalog-key'])
        self.assertEqual(self.client.get(self.url, {'q': 'doom ii'}).json(), response.json())
        self.connection.request.assert_called_once()

    @override_settings(RAWG_API_KEY='')
    def test_missing_key(self):
        self.assertEqual(self.client.get(self.url, {'q': 'Brawl Stars'}).status_code, 503)
        self.http.assert_not_called()

    def test_failures_do_not_expose_provider_or_poison_cache(self):
        self.response.read.return_value = b'?key=dummy-catalog-key'
        for status in (429, 200):
            self.response.status = status
            response = self.client.get(self.url, {'q': 'Pokemon'})
            self.assertEqual(response.status_code, 503)
            self.assertNotIn(b'dummy-catalog-key', response.content)
        self.connection.request.side_effect = TimeoutError('dummy-catalog-key')
        response = self.client.get(self.url, {'q': 'Pokemon'})
        self.assertEqual(response.status_code, 503)
        self.assertNotIn(b'dummy-catalog-key', response.content)
        self.assertEqual(self.connection.close.call_count, 3)
