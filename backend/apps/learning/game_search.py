"""Búsqueda de títulos públicos de RAWG. La clave solo viaja al proveedor."""
import json
import unicodedata
from datetime import date
from hashlib import sha256
from http.client import HTTPException, HTTPSConnection
from urllib.parse import urlencode

from django.conf import settings
from django.core.cache import caches


class CatalogUnavailable(Exception):
    pass


def clean_query(value):
    text = ' '.join(unicodedata.normalize('NFKC', value).split())
    if not 2 <= len(text) <= 80 or not any(c.isalnum() for c in text):
        return ''
    if any(unicodedata.category(c) == 'Cc' for c in text):
        return ''
    return text


def _games(results):
    games = {}
    for row in results:
        if not isinstance(row, dict):
            continue
        game_id, title = row.get('id'), row.get('name')
        if type(game_id) is not int or not 0 < game_id <= 2147483647 or game_id in games:
            continue
        if not isinstance(title, str) or not 1 <= len(title.strip()) <= 500:
            continue
        try:
            year = date.fromisoformat(row.get('released')).year
        except (ValueError, TypeError):
            year = None
        platforms = []
        for entry in row.get('platforms') or []:
            platform = entry.get('platform') if isinstance(entry, dict) else None
            name = platform.get('name') if isinstance(platform, dict) else None
            if isinstance(name, str) and name.strip() and name.strip() not in platforms:
                platforms.append(name.strip())
            if len(platforms) == 3:
                break
        games[game_id] = {
            'id': game_id, 'nombre': title.strip(), 'anio': year, 'plataformas': platforms,
        }
        if len(games) == 20:
            break
    return list(games.values())


def search_games(query):
    if not settings.RAWG_API_KEY:
        raise CatalogUnavailable
    cache = caches[settings.TUTOR_CACHE_ALIAS]
    key = 'rawg:v1:' + sha256(query.casefold().encode()).hexdigest()
    cached = cache.get(key)
    if cached is not None:
        return cached

    params = urlencode({'key': settings.RAWG_API_KEY, 'search': query, 'page_size': 20})
    connection = HTTPSConnection('api.rawg.io', timeout=4)
    try:
        connection.request('GET', '/api/games?' + params, headers={'Accept': 'application/json'})
        response = connection.getresponse()
        if response.status != 200:
            raise CatalogUnavailable
        data = json.loads(response.read(2_000_000))
        if not isinstance(data, dict) or not isinstance(data.get('results'), list):
            raise CatalogUnavailable
        games = _games(data['results'])
    except (HTTPException, OSError, ValueError, TypeError, RecursionError):
        # Nunca reenviar la URL, los errores o la paginación con la clave de RAWG.
        raise CatalogUnavailable from None
    finally:
        connection.close()
    cache.set(key, games, timeout=600)
    return games
