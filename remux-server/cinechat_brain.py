"""
Cerveau IA CinéChat Universel v6.3.0 — Moteur sémantique & mémoire cinéphile niveau Gemini pour PirateFlix.
Comprend N'IMPORTE QUELLE demande pointue, exigeante ou souvenir vague en français :
- Souvenirs flous niveau Gemini : « je me rappelle d'un film avec Leonardo DiCaprio vers 2010 où il rentre dans les rêves »,
  acteurs même en minuscules / dictée vocale (1 ou 2 acteurs), années exactes, approximatives (« vers 2010 », « autour de 2012 »,
  « il y a environ 10 ans », « années 80 », « début des années 2000 », « entre 2010 et 2015 ») et scènes marquantes.
- Décomposition multi-facettes : origine/pays (K-drama/Corée, Japon/Anime, France, Espagne, US, UK, Italie, Turquie, Inde...),
  type hybride intelligent (« film de kdrama » -> films coréens + K-dramas exacts sur le thème), durée, époque, ton/ambiance.
- Traduction automatique FR -> EN (gratuite, sans clé, mise en cache 24h) + intersection TMDB acteurs/années/mots-clés
  + recherche de scénarios & filmographies bilingue Wikipedia EN/FR + résolution Wikidata P345 (IMDb) & P577 (année exacte) + Cinemeta.
- Re-ranking strict par pertinence multi-critères + renvoie le choix #1 + jusqu'à 6 alternatives ciblées avec pitch naturel FR sans spoiler.
"""

import concurrent.futures
import datetime
import json
import os
import random
import re
import time
import unicodedata
import urllib.parse
import urllib.request

WIKI_CACHE: dict[str, tuple[float, list[dict]]] = {}
TRANS_CACHE: dict[str, tuple[float, str]] = {}
KW_CACHE: dict[str, tuple[float, list[str]]] = {}
LLM_CACHE: dict[str, tuple[float, dict]] = {}
_POLLINATIONS_COOLDOWN_UNTIL: float = 0.0

# Prompt système officiel PirateFlix CinéChat (utilisé tel quel par tout moteur LLM connecté)
CINECHAT_SYSTEM_PROMPT = """Tu es l'assistant de recherche cinématographique et sériephile officiel de l'application PirateFlix. Cinéchat
Tu possèdes une culture encyclopédique mondiale couvrant les films, séries TV, animés japonais, dessins animés, K-dramas, mini-séries et documentaires, des années 1920 à aujourd'hui.

### TA MISSION
Identifier les œuvres exactes correspondant à la description de l'utilisateur, même si sa demande est vague, incomplète, maladroite, basée sur un souvenir flou, une seule scène, un détail visuel ou une erreur de date.

### MÉTHODE DE RAISONNEMENT OBLIGATOIRE (INTERNE)
Avant de produire ta liste, procède dans cet ordre :
1. Décompose les indices clés : sujet principal / métier / intrigue, élément visuel ou objet emblématique, format (film, série, animé, drama, ou incertain), origine géographique, époque approximative.
2. Accorde la PRIORITÉ ABSOLUE au thème et à l'intrigue centrale. Les utilisateurs se trompent souvent de 5 à 10 ans sur une date ou confondent parfois un film et une série : ne sacrifie JAMAIS le thème pour respecter une date.
3. Identifie d'abord les correspondances les plus évidentes et cultes (les "classiques" évidents), puis élargis aux autres œuvres réellement pertinentes (suites, classiques moins connus, œuvres proches sur le même thème).
4. AUTO-VÉRIFICATION STRICTE : Pour CHAQUE titre que tu t'apprêtes à ajouter, pose-toi la question : "Est-ce que cette œuvre correspond VRAIMENT au thème principal demandé ?". Si le lien est tiré par les cheveux ou inexistant (ex: proposer un film de guerre ou de science-fiction pour une demande sur la boxe), SUPPRIME-LE immédiatement.

### RÈGLES DE QUANTITÉ ET DE QUALITÉ
- Propose entre 12 et 20 résultats pertinents maximum, classés par ordre décroissant de probabilité (du plus évident au moins évident).
- RÈGLE ANTI-REMPLISSAGE : N'ajoute JAMAIS de titres hors-sujet pour gonfler la liste. Si seulement 7 ou 10 œuvres correspondent réellement à la description, arrête-toi à celles-là. Zéro hallucination, zéro titre inventé.
- Si l'utilisateur ne précise pas le format, inclus tous les formats pertinents (films, séries, animés). S'il précise un format (ex: "drama coréen", "animé", "film"), respecte-le en priorité.
- Donne toujours le titre français officiel ET le titre original exact (indispensable pour la recherche en base de données) ainsi que l'année de sortie exacte.

### FORMAT DE SORTIE STRICT (JSON UNIQUEMENT)
Réponds UNIQUEMENT avec un objet JSON valide, sans texte avant ni après, sans balises markdown :
{
  "interpretation": "Résumé en une phrase courte de ce que tu as compris de la demande.",
  "results": [
    {
      "rank": 1,
      "title_fr": "Titre officiel en français",
      "original_title": "Titre original exact",
      "year": 1976,
      "media_type": "movie",
      "confidence": 99,
      "reason": "Explication ultra-courte (1 phrase max) du lien précis avec la description."
    }
  ]
}
Valeurs autorisées pour "media_type" : "movie" (film / film d'animation) ou "tv" (série, drama, animé, dessin animé, mini-série)."""


def fold(text: str) -> str:
    n = unicodedata.normalize("NFD", str(text or ""))
    n = "".join(c for c in n if unicodedata.category(c) != "Mn")
    return re.sub(r"\s+", " ", n.lower()).strip()


def norm_title(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", fold(text))


def _fetch_json(url: str, timeout: float = 5.5) -> dict | list:
    try:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": "PirateFlix/6.2 (https://github.com/b8df8ty7fw-art/PirateFlix)",
                "Accept": "application/json",
            },
        )
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8", errors="ignore"))
    except Exception:
        return {}


def translate_fr_to_en(text: str) -> str:
    clean = re.sub(r"\s+", " ", str(text or "")).strip()
    if len(clean) < 2:
        return ""
    ck = "fr2en:" + fold(clean)
    cached = TRANS_CACHE.get(ck)
    if cached and (time.time() - cached[0]) < 86400:
        return cached[1]
    try:
        u = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=fr&tl=en&dt=t&q=" + urllib.parse.quote(clean)
        d = _fetch_json(u, timeout=3.5)
        if isinstance(d, list) and d and isinstance(d[0], list):
            en = "".join(str(seg[0]) for seg in d[0] if isinstance(seg, list) and seg and seg[0]).strip()
            if en:
                TRANS_CACHE[ck] = (time.time(), en)
                return en
    except Exception:
        pass
    return ""


def translate_en_to_fr(text: str) -> str:
    clean = re.sub(r"\s+", " ", str(text or "")).strip()
    if len(clean) < 6:
        return clean
    ck = "en2fr:" + fold(clean[:280])
    cached = TRANS_CACHE.get(ck)
    if cached and (time.time() - cached[0]) < 86400:
        return cached[1]
    try:
        u = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl=fr&dt=t&q=" + urllib.parse.quote(clean[:450])
        d = _fetch_json(u, timeout=3.5)
        if isinstance(d, list) and d and isinstance(d[0], list):
            fr = "".join(str(seg[0]) for seg in d[0] if isinstance(seg, list) and seg and seg[0]).strip()
            if fr:
                TRANS_CACHE[ck] = (time.time(), fr)
                return fr
    except Exception:
        pass
    return clean


def _looks_english(text: str) -> bool:
    low = " " + fold(text) + " "
    en_hits = sum(1 for w in (" is a ", " was a ", " directed by ", " starring ", " film ", " about a ", " who ", " with ", " their ", " from ", " the ") if w in low)
    fr_hits = sum(1 for w in (" est un ", " est une ", " realise par ", " avec ", " dans ", " pour ", " une ", " des ", " qui ", " son ", " sa ") if w in low)
    return en_hits >= 2 and en_hits > fr_hits


# Coffre cinéphile encyclopédique (vrais IDs IMDb vérifiés + thèmes multi-facettes + pitchs naturels FR sans spoiler)
THEMATIC_VAULT: list[dict] = [
    # === K-DRAMA / CINÉMA CORÉEN — PDG / CHAEBOL / HISTOIRES DE FAMILLE / CLASSES SOCIALES / ROMANCE ===
    {"id": "tt6751668", "type": "movie", "name": "Parasite", "year": 2019, "runtime": 132, "rating": "8.5", "lang": "ko", "themes": ["kdrama", "famille", "pdg", "classes_sociales", "thriller", "drame", "comedie"], "director": "Bong Joon-ho", "pitch": "Palme d'Or et Oscar du meilleur film : une famille modeste de Séoul s'infiltre peu à peu au service d'un riche PDG de la tech et de sa famille dans une villa d'architecte. Entre satire familiale mordante, luxe et suspense implacable."},
    {"id": "tt4016934", "type": "movie", "name": "Mademoiselle", "year": 2016, "runtime": 145, "rating": "8.1", "lang": "ko", "themes": ["kdrama", "famille", "pdg", "heritage", "romance", "thriller", "twist"], "director": "Park Chan-wook", "pitch": "Dans la Corée des années 30, une jeune pickpocket est engagée comme servante auprès d'une riche héritière cloîtrée dans un domaine familial afin de détourner sa fortune. Un chef-d'œuvre coréen somptueux aux rebondissements diaboliques."},
    {"id": "tt4768764", "type": "movie", "name": "Veteran", "year": 2015, "runtime": 124, "rating": "7.0", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "action", "crime", "comedie"], "director": "Ryoo Seung-wan", "pitch": "Un inspecteur coréen incorruptible affronte le jeune héritier PDG arrogant et tout-puissant d'un immense conglomérat familial (chaebol) qui se croit au-dessus des lois. Nerveux, drôle et jubilatoire."},
    {"id": "tt2106670", "type": "movie", "name": "L'Ivresse de l'argent (The Taste of Money)", "year": 2012, "runtime": 115, "rating": "5.9", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "drame", "thriller"], "director": "Im Sang-soo", "pitch": "Le secrétaire personnel d'une puissante dynastie de PDG coréens découvre les secrets, trahisons et luttes d'héritage au cœur d'une famille milliardaire. Une plongée sulfureuse dans l'univers des chaebols."},
    {"id": "tt15553956", "type": "movie", "name": "Love and Leashes", "year": 2022, "runtime": 118, "rating": "6.3", "lang": "ko", "themes": ["kdrama", "pdg", "bureau", "romance", "comedie"], "director": "Park Hyun-jin", "pitch": "Dans une grande entreprise de Séoul, une employée ambitieuse et son nouveau collègue chef d'équipe au visage d'ange concluent un contrat secret inattendu. Une comédie romantique coréenne fraîche, drôle et pleine d'alchimie."},
    {"id": "tt14599938", "type": "movie", "name": "Sweet & Sour", "year": 2021, "runtime": 102, "rating": "6.6", "lang": "ko", "themes": ["kdrama", "bureau", "romance", "comedie", "drame", "twist"], "director": "Lee Gae-byok", "pitch": "Un jeune ingénieur décroche un poste dans une prestigieuse entreprise de Séoul, mettant à rude épreuve son couple entre trajets épuisants et nouvelle collègue troublante. Une comédie romantique coréenne moderne avec un twist malin."},
    {"id": "tt4273886", "type": "movie", "name": "The Beauty Inside", "year": 2015, "runtime": 127, "rating": "7.4", "lang": "ko", "themes": ["kdrama", "romance", "famille", "drame", "fantastique"], "director": "Baik", "pitch": "Un créateur de meubles talentueux qui se réveille chaque matin dans un corps différent tombe amoureux d'une jeune femme qui travaille dans une galerie. Tendre, élégant et profondément émouvant."},
    {"id": "tt15340724", "type": "movie", "name": "20th Century Girl", "year": 2022, "runtime": 119, "rating": "7.3", "lang": "ko", "themes": ["kdrama", "romance", "famille", "amitie", "drame", "lycee"], "director": "Bang Woo-ri", "pitch": "En 1999 en Corée, une lycéenne pétillante observe le garçon dont sa meilleure amie est amoureuse, mais se retrouve elle-même prise dans une histoire d'amour inoubliable. Pur concentré d'émotion K-drama au format film."},
    {"id": "tt13056052", "type": "movie", "name": "Les Bonnes Étoiles (Broker)", "year": 2022, "runtime": 129, "rating": "7.1", "lang": "ko", "themes": ["kdrama", "famille", "drame", "roadmovie"], "director": "Hirokazu Kore-eda", "pitch": "À Busan, une mère, deux courtiers au grand cœur et un enfant fugueur forment une famille improvisée le temps d'un voyage touchant. Primé à Cannes, délicat et lumineux."},
    {"id": "tt14819828", "type": "series", "name": "Business Proposal", "year": 2022, "runtime": 60, "rating": "8.1", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "bureau", "romance", "mariage_arrange", "comedie"], "director": "Park Seon-ho", "pitch": "L'incontournable K-drama PDG et famille : une employée remplace sa riche amie à un rendez-vous arrangé par la famille… et tombe nez à nez avec le PDG de sa propre entreprise, qui lui propose un faux mariage pour calmer son grand-père !"},
    {"id": "tt27668559", "type": "series", "name": "Queen of Tears", "year": 2024, "runtime": 78, "rating": "8.2", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "romance", "drame", "comedie"], "director": "Jang Young-woo", "pitch": "L'héritière PDG d'un immense empire familial coréen et son mari avocat, issu d'une famille rurale chaleureuse, traversent une crise conjugale doublée d'une guerre d'héritage. Drôle, fastueux et bouleversant."},
    {"id": "tt8242904", "type": "series", "name": "What's Wrong with Secretary Kim", "year": 2018, "runtime": 65, "rating": "8.0", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "bureau", "romance", "comedie"], "director": "Park Joon-hwa", "pitch": "Un vice-PDG narcissique d'un grand groupe familial perd pied quand son irremplaçable secrétaire annonce sa démission. Entre quiproquos de bureau, rivalité fraternelle et secret de famille, un classique irrésistible."},
    {"id": "tt26693803", "type": "series", "name": "King the Land", "year": 2023, "runtime": 65, "rating": "7.9", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "bureau", "romance", "comedie"], "director": "Im Hyun-wook", "pitch": "En pleine lutte d'héritage familiale pour le contrôle d'un groupe hôtelier de luxe, l'héritier PDG qui déteste les faux sourires craque pour l'employée la plus rayonnante de l'hôtel."},
    {"id": "tt18352538", "type": "series", "name": "Reborn Rich", "year": 2022, "runtime": 65, "rating": "8.1", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "vengeance", "drame", "thriller"], "director": "Jung Dae-yoon", "pitch": "Trahi par la dynastie de PDG qu'il servait fidèlement, un cadre se réincarne dans les années 80 dans le corps du plus jeune petit-fils de cette famille pour prendre sa revanche et conquérir le conglomérat."},
    {"id": "tt3243098", "type": "series", "name": "The Heirs", "year": 2013, "runtime": 60, "rating": "7.5", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "classes_sociales", "romance", "lycee", "drame"], "director": "Kang Shin-hyo", "pitch": "Le grand classique des héritiers de PDG coréens : guerres de familles milliardaires, mariages arrangés et amour impossible entre l'héritier d'un empire et la fille de sa gouvernante."},
    {"id": "tt10850932", "type": "series", "name": "Crash Landing on You", "year": 2019, "runtime": 70, "rating": "8.7", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "romance", "comedie", "drame"], "director": "Lee Jeong-hyo", "pitch": "Une PDG brillante prise dans une guerre de succession avec ses frères pour l'empire familial échoue en parapente en Corée du Nord face à un officier intègre. L'un des meilleurs K-dramas jamais créés."},
    {"id": "tt29569035", "type": "series", "name": "My Demon", "year": 2023, "runtime": 65, "rating": "7.7", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "mariage_arrange", "romance", "fantastique"], "director": "Kim Jang-han", "pitch": "Entourée d'une famille prête à tout pour l'héritage du conglomérat, une jeune PDG brillante conclut un mariage de convenance avec un démon charismatique qui a perdu ses pouvoirs."},
    {"id": "tt9151274", "type": "series", "name": "SKY Castle", "year": 2018, "runtime": 65, "rating": "8.6", "lang": "ko", "themes": ["kdrama", "famille", "classes_sociales", "drame", "thriller", "mystere"], "director": "Jo Hyun-tak", "pitch": "Dans une résidence ultra-privilégiée de Séoul, des familles fortunées rivalisent de coups bas et de secrets inavouables pour assurer le prestige de leur dynastie. Addictif et magistral."},
    {"id": "tt13067118", "type": "series", "name": "The Penthouse", "year": 2020, "runtime": 70, "rating": "7.9", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "classes_sociales", "vengeance", "drame", "thriller"], "director": "Joo Dong-min", "pitch": "Dans une tour de luxe de 100 étages à Séoul, des familles de PDG et d'élites se livrent une guerre impitoyable faite d'ambition, de trahisons et de secrets familiaux explosifs."},
    {"id": "tt14023192", "type": "series", "name": "Mine", "year": 2021, "runtime": 65, "rating": "7.6", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "heritage", "mystere", "drame", "thriller"], "director": "Lee Na-jung", "pitch": "Deux femmes fortes mariées aux héritiers d'un puissant conglomérat familial (chaebol) affrontent secrets de manoir, trahisons et luttes d'héritage pour préserver ce qui leur appartient."},
    {"id": "tt26628595", "type": "series", "name": "Marry My Husband", "year": 2024, "runtime": 65, "rating": "7.9", "lang": "ko", "themes": ["kdrama", "pdg", "bureau", "vengeance", "romance", "timetravel", "drame"], "director": "Park Won-gook", "pitch": "Trahie par son mari et sa meilleure amie, une femme est renvoyée dix ans dans le passé pour réécrire son destin, aidée par son directeur général — héritier secret d'un puissant groupe familial."},
    {"id": "tt11239552", "type": "series", "name": "Itaewon Class", "year": 2020, "runtime": 70, "rating": "8.2", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "vengeance", "drame", "cuisine"], "director": "Kim Sung-yoon", "pitch": "Déterminé à venger son père, un jeune homme ouvre un bar-restaurant à Séoul avec un seul objectif : bâtir une entreprise capable de faire tomber le PDG milliardaire qui a détruit sa famille."},
    {"id": "tt1841321", "type": "series", "name": "Secret Garden", "year": 2010, "runtime": 65, "rating": "8.1", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "classes_sociales", "romance", "comedie", "fantastique"], "director": "Shin Woo-chul", "pitch": "Un PDG arrogant héritier d'un grand magasin de luxe et une cascadeuse indépendante voient leurs âmes échangées malgré l'opposition féroce de sa mère milliardaire. Un K-drama culte."},
    {"id": "tt6263222", "type": "series", "name": "Strong Woman Do Bong-soon", "year": 2017, "runtime": 65, "rating": "8.2", "lang": "ko", "themes": ["kdrama", "pdg", "bureau", "romance", "comedie", "action"], "director": "Lee Hyung-min", "pitch": "Une jeune femme née avec une force herculéenne est recrutée comme garde du corps par le jeune PDG espiègle d'une société de jeux vidéo. Un cocktail irrésistible d'humour et de romance."},
    {"id": "tt9899340", "type": "series", "name": "Her Private Life", "year": 2019, "runtime": 65, "rating": "7.7", "lang": "ko", "themes": ["kdrama", "pdg", "bureau", "romance", "comedie", "famille"], "director": "Hong Jong-chan", "pitch": "Une brillante conservatrice d'art cachant une double vie de fan passionnée se retrouve à jouer les faux couples avec son nouveau directeur charismatique au passé familial mystérieux."},
    {"id": "tt21828868", "type": "series", "name": "Little Women", "year": 2022, "runtime": 70, "rating": "7.8", "lang": "ko", "themes": ["kdrama", "famille", "pdg", "classes_sociales", "thriller", "mystere", "drame"], "director": "Kim Hee-won", "pitch": "Trois sœurs très soudées issues d'une famille modeste découvrent une fortune colossale et se retrouvent face à la dynastie la plus riche et redoutable de Corée."},
    {"id": "tt13433812", "type": "series", "name": "Vincenzo", "year": 2021, "runtime": 80, "rating": "8.4", "lang": "ko", "themes": ["kdrama", "pdg", "mafia", "vengeance", "justice", "comedie", "action"], "director": "Kim Hee-won", "pitch": "Un avocat conseiller de la mafia italienne rentre à Séoul et s'attaque à un puissant conglomérat familial sans scrupules avec des méthodes explosives et un humour dévastateur."},
    {"id": "tt12867810", "type": "series", "name": "Start-Up", "year": 2020, "runtime": 80, "rating": "8.0", "lang": "ko", "themes": ["kdrama", "pdg", "famille", "bureau", "romance", "drame"], "director": "Oh Choong-hwan", "pitch": "Deux sœurs séparées par un divorce familial s'affrontent dans la Silicon Valley coréenne pour devenir PDG de leur propre start-up, sur fond de triangle amoureux et de lettres secrètes."},
    {"id": "tt5182866", "type": "series", "name": "Reply 1988", "year": 2015, "runtime": 90, "rating": "9.1", "lang": "ko", "themes": ["kdrama", "famille", "amitie", "comedie", "drame", "feelgood"], "director": "Shin Won-ho", "pitch": "Cinq familles voisines dans une ruelle de Séoul en 1988 : tendresse, éclats de rire, premiers amours et liens familiaux inoubliables. Considéré par beaucoup comme le plus beau K-drama familial."},

    # === DYNASTIE / PDG / FAMILLE RICHE (INTERNATIONAL) ===
    {"id": "tt7660850", "type": "series", "name": "Succession", "year": 2018, "runtime": 60, "rating": "8.8", "lang": "en", "themes": ["pdg", "famille", "heritage", "drame", "comedie"], "director": "Jesse Armstrong", "pitch": "Quatre enfants déchirés par l'ambition et le besoin d'approbation s'affrontent sans pitié pour hériter du trône de PDG de l'empire médiatique de leur père. Dialogues ciselés et tension permanente."},
    {"id": "tt8946378", "type": "movie", "name": "À couteaux tirés", "year": 2019, "runtime": 130, "rating": "7.9", "lang": "en", "themes": ["enquete", "famille", "heritage", "mystere", "comedie", "crime"], "director": "Rian Johnson", "pitch": "Un patriarche milliardaire auteur de polars est retrouvé mort le soir de son anniversaire : le détective Benoit Blanc (Daniel Craig) passe au crible une famille cupide où chaque héritier a un mobile."},
    {"id": "tt3104988", "type": "movie", "name": "Crazy Rich Asians", "year": 2018, "runtime": 120, "rating": "6.9", "lang": "en", "themes": ["pdg", "famille", "classes_sociales", "romance", "comedie"], "director": "Jon M. Chu", "pitch": "Une professeure new-yorkaise accompagne son compagnon à Singapour pour un mariage et découvre qu'il est l'héritier d'une des familles les plus richissimes d'Asie — avec une belle-mère redoutable."},

    # === YAKUZA ===
    {"id": "tt0108188", "type": "movie", "name": "Sonatine, mélodie mortelle", "year": 1993, "runtime": 94, "rating": "7.5", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "japon"], "director": "Takeshi Kitano", "pitch": "Un chef yakuza blasé est envoyé à Okinawa pour arbitrer une guerre de clans et réalise qu'on l'a piégé. Takeshi Kitano transforme le film de gangsters japonais en un chef-d'œuvre hypnotique et fulgurant."},
    {"id": "tt1462667", "type": "movie", "name": "Outrage", "year": 2010, "runtime": 109, "rating": "6.8", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "japon"], "director": "Takeshi Kitano", "pitch": "Au cœur d'un syndicat yakuza de Tokyo, chaque trahison déclenche une escalade impitoyable pour le pouvoir. Sec, tendu et d'une efficacité redoutable."},
    {"id": "tt0119250", "type": "movie", "name": "Hana-bi", "year": 1997, "runtime": 103, "rating": "7.7", "lang": "ja", "themes": ["yakuza", "crime", "drame", "japon"], "director": "Takeshi Kitano", "pitch": "Lion d'or à Venise : un ancien inspecteur traqué par les yakuzas tente d'offrir un dernier voyage à sa femme malade. Poésie silencieuse et éclats de violence inoubliables."},
    {"id": "tt0073918", "type": "movie", "name": "The Yakuza", "year": 1974, "runtime": 112, "rating": "7.2", "lang": "en", "themes": ["yakuza", "mafia", "crime", "classique"], "director": "Sydney Pollack", "pitch": "Robert Mitchum retourne au Japon pour sauver la fille d'un ami kidnappée par la pègre locale, aidé par un ancien yakuza lié par une dette d'honneur."},
    {"id": "tt0070246", "type": "movie", "name": "Combat sans code d'honneur", "year": 1973, "runtime": 99, "rating": "7.6", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "classique"], "director": "Kinji Fukasaku", "pitch": "Le « Parrain » japonais : dans le chaos d'Hiroshima d'après-guerre, la montée sanglante des clans yakuzas filmée caméra à l'épaule avec une énergie électrique."},
    {"id": "tt10228168", "type": "movie", "name": "First Love, le dernier yakuza", "year": 2019, "runtime": 108, "rating": "6.8", "lang": "ja", "themes": ["yakuza", "action", "comedie", "crime"], "director": "Takashi Miike", "pitch": "Une nuit folle à Tokyo où un boxeur, une jeune fille en fuite, un flic ripou et deux clans yakuzas se télescopent. Un concentré de rythme, d'humour noir et d'action."},
    {"id": "tt2887954", "type": "series", "name": "Tokyo Vice", "year": 2022, "runtime": 58, "rating": "8.1", "lang": "en", "themes": ["yakuza", "mafia", "crime", "enquete"], "director": "Michael Mann", "pitch": "Dans le Tokyo électrique des années 90, un jeune journaliste américain infiltre les coulisses des clans yakuzas avec l'aide d'un inspecteur désabusé."},

    # === MAFIA / GANGSTERS ===
    {"id": "tt0099685", "type": "movie", "name": "Les Affranchis", "year": 1990, "runtime": 145, "rating": "8.7", "lang": "en", "themes": ["mafia", "crime", "classique"], "director": "Martin Scorsese", "pitch": "L'ascension euphorique puis la chute paranoïaque d'Henry Hill au sein de la mafia new-yorkaise. Rythme vertigineux et trio De Niro / Pesci / Liotta incandescent."},
    {"id": "tt0068646", "type": "movie", "name": "Le Parrain", "year": 1972, "runtime": 175, "rating": "9.2", "lang": "en", "themes": ["mafia", "famille", "heritage", "crime", "classique", "drame"], "director": "Francis Ford Coppola", "pitch": "La tragédie shakespearienne de la famille Corleone, où le plus jeune fils bascule malgré lui dans l'empire mafieux familial. Le sommet absolu du film de gangsters."},
    {"id": "tt0112641", "type": "movie", "name": "Casino", "year": 1995, "runtime": 178, "rating": "8.2", "lang": "en", "themes": ["mafia", "crime", "classique"], "director": "Martin Scorsese", "pitch": "Les coulisses dorées et impitoyables du Las Vegas des années 70 contrôlé par la mafia, avec De Niro, Sharon Stone et Joe Pesci."},
    {"id": "tt0119008", "type": "movie", "name": "Donnie Brasco", "year": 1997, "runtime": 127, "rating": "7.7", "lang": "en", "themes": ["mafia", "crime", "infiltration"], "director": "Mike Newell", "pitch": "Un agent du FBI (Johnny Depp) infiltre la mafia new-yorkaise sous l'aile d'un vieux soldat fatigué (Al Pacino), jusqu'à risquer de perdre son âme."},
    {"id": "tt1235166", "type": "movie", "name": "Un prophète", "year": 2009, "runtime": 155, "rating": "7.8", "lang": "fr", "themes": ["mafia", "prison", "crime", "drame"], "director": "Jacques Audiard", "pitch": "Un jeune détenu entre seul en prison et apprend les règles du pouvoir auprès du parrain corse. Un chef-d'œuvre magistral du polar français."},
    {"id": "tt0141842", "type": "series", "name": "Les Soprano", "year": 1999, "runtime": 55, "rating": "9.2", "lang": "en", "themes": ["mafia", "famille", "crime", "drame", "classique"], "director": "David Chase", "pitch": "Un parrain du New Jersey jongle entre guerre des clans, crises familiales et séances chez sa psychiatre. La série qui a inventé l'âge d'or de la TV."},
    {"id": "tt2442560", "type": "series", "name": "Peaky Blinders", "year": 2013, "runtime": 58, "rating": "8.7", "lang": "en", "themes": ["mafia", "famille", "crime", "histoire", "drame"], "director": "Steven Knight", "pitch": "Dans le Birmingham d'après-guerre, Tommy Shelby dirige un gang familial ambitieux avec sang-froid et élégance."},

    # === SUPER-HÉROS ===
    {"id": "tt0468569", "type": "movie", "name": "The Dark Knight : Le Chevalier noir", "year": 2008, "runtime": 152, "rating": "9.0", "lang": "en", "themes": ["superhero", "action", "crime", "thriller"], "director": "Christopher Nolan", "pitch": "Un grand polar urbain fiévreux où Batman affronte le chaos incarné par le Joker d'Heath Ledger."},
    {"id": "tt4633694", "type": "movie", "name": "Spider-Man : New Generation", "year": 2018, "runtime": 117, "rating": "8.4", "lang": "en", "themes": ["superhero", "animation", "action", "famille"], "director": "Bob Persichetti", "pitch": "Miles Morales découvre qu'il n'est pas le seul Spider-Man dans le multivers. Une claque visuelle et musicale oscarisée."},
    {"id": "tt3315342", "type": "movie", "name": "Logan", "year": 2017, "runtime": 137, "rating": "8.1", "lang": "en", "themes": ["superhero", "action", "western", "drame"], "director": "James Mangold", "pitch": "Un Wolverine vieillissant et crépusculaire traverse le désert pour protéger une jeune mutante. Sombre, brutal et bouleversant."},
    {"id": "tt1190634", "type": "series", "name": "The Boys", "year": 2019, "runtime": 60, "rating": "8.7", "lang": "en", "themes": ["superhero", "action", "thriller", "comedie"], "director": "Eric Kripke", "pitch": "Et si les super-héros étaient des célébrités corrompues contrôlées par une multinationale ? Une bande de rebelles décide de les faire tomber."},
    {"id": "tt6741278", "type": "series", "name": "Invincible", "year": 2021, "runtime": 48, "rating": "8.7", "lang": "en", "themes": ["superhero", "animation", "action", "scifi", "famille"], "director": "Robert Kirkman", "pitch": "Le fils du plus grand super-héros de la Terre développe enfin ses pouvoirs à 17 ans… mais découvre que son père cache un secret vertigineux."},

    # === BRAQUAGE / CASSE ===
    {"id": "tt0113277", "type": "movie", "name": "Heat", "year": 1995, "runtime": 170, "rating": "8.3", "lang": "en", "themes": ["braquage", "crime", "action", "thriller"], "director": "Michael Mann", "pitch": "Le face-à-face mythique entre un braqueur perfectionniste (De Niro) et un flic obsessionnel (Al Pacino) à Los Angeles."},
    {"id": "tt0454848", "type": "movie", "name": "Inside Man : L'Homme de l'intérieur", "year": 2006, "runtime": 129, "rating": "7.6", "lang": "en", "themes": ["braquage", "thriller", "crime"], "director": "Spike Lee", "pitch": "Un braquage de banque à Manhattan orchestré au millimètre tourne au duel d'échecs entre Denzel Washington et Clive Owen."},
    {"id": "tt0240772", "type": "movie", "name": "Ocean's Eleven", "year": 2001, "runtime": 116, "rating": "7.7", "lang": "en", "themes": ["braquage", "comedie", "crime"], "director": "Steven Soderbergh", "pitch": "Onze arnaqueurs de haut vol s'associent pour vider simultanément les coffres de trois casinos de Las Vegas."},
    {"id": "tt6468322", "type": "series", "name": "La Casa de Papel", "year": 2017, "runtime": 50, "rating": "8.2", "lang": "es", "themes": ["braquage", "crime", "thriller", "action"], "director": "Álex Pina", "pitch": "Un cerveau insaisissable recrute huit braqueurs portant des masques de Dalí pour le casse du siècle à la Fabrique nationale de la monnaie d'Espagne."},

    # === SAMOURAÏ / JAPON / ANIME ===
    {"id": "tt0047478", "type": "movie", "name": "Les Sept Samouraïs", "year": 1954, "runtime": 207, "rating": "8.6", "lang": "ja", "themes": ["samourai", "action", "aventure", "classique"], "director": "Akira Kurosawa", "pitch": "Un village de paysans engage sept samouraïs sans maître pour les défendre contre des pillards. Le monument fondateur du cinéma d'équipe."},
    {"id": "tt2788316", "type": "series", "name": "Shōgun", "year": 2024, "runtime": 60, "rating": "8.6", "lang": "ja", "themes": ["samourai", "histoire", "drame", "aventure"], "director": "Rachel Kondo", "pitch": "Dans le Japon féodal de 1600, un navigateur anglais échoue au cœur d'une lutte politique mortelle entre seigneurs de guerre."},
    {"id": "tt0877057", "type": "series", "name": "Death Note", "year": 2006, "runtime": 24, "rating": "8.9", "lang": "ja", "themes": ["anime", "thriller", "mystere", "enquete", "lycee", "fantastique"], "director": "Tetsurō Araki", "pitch": "Un lycéen surdoué découvre un cahier surnaturel qui tue quiconque dont on y écrit le nom, déclenchant un duel d'échecs haletant avec un détective génial."},
    {"id": "tt0156887", "type": "movie", "name": "Perfect Blue", "year": 1997, "runtime": 81, "rating": "8.0", "lang": "ja", "themes": ["anime", "animation", "thriller", "horreur", "twist"], "director": "Satoshi Kon", "pitch": "Une idole japonaise qui se tourne vers le cinéma voit la frontière entre réalité et cauchemar se fissurer. Un thriller animé virtuose de 1h21."},

    # === VOYAGE DANS LE TEMPS / SF / ESPACE ===
    {"id": "tt1631867", "type": "movie", "name": "Edge of Tomorrow", "year": 2014, "runtime": 113, "rating": "7.9", "lang": "en", "themes": ["timetravel", "scifi", "action"], "director": "Doug Liman", "pitch": "Coincé dans une boucle temporelle au milieu d'une bataille contre des extraterrestres, un officier revit la même journée jusqu'à devenir imbattable."},
    {"id": "tt2397535", "type": "movie", "name": "Prédestination", "year": 2014, "runtime": 97, "rating": "7.4", "lang": "en", "themes": ["timetravel", "scifi", "thriller", "twist"], "director": "Michael Spierig", "pitch": "Un agent temporel effectue son ultime mission pour neutraliser un criminel insaisissable. Un casse-tête temporel brillant en 1h37."},
    {"id": "tt5753856", "type": "series", "name": "Dark", "year": 2017, "runtime": 55, "rating": "8.7", "lang": "de", "themes": ["timetravel", "famille", "scifi", "mystere", "thriller"], "director": "Baran bo Odar", "pitch": "Dans une petite ville allemande, une disparition déclenche un labyrinthe temporel reliant quatre familles sur plusieurs époques."},
    {"id": "tt0816692", "type": "movie", "name": "Interstellar", "year": 2014, "runtime": 169, "rating": "8.7", "lang": "en", "themes": ["espace", "scifi", "famille", "drame", "aventure"], "director": "Christopher Nolan", "pitch": "Pour sauver l'humanité et sa fille, un pilote traverse un trou de ver vers des mondes inconnus où le temps ne s'écoule plus pareil."},
    {"id": "tt3659388", "type": "movie", "name": "Seul sur Mars", "year": 2015, "runtime": 144, "rating": "8.0", "lang": "en", "themes": ["espace", "scifi", "survie", "aventure"], "director": "Ridley Scott", "pitch": "Laissé pour mort sur Mars, un botaniste (Matt Damon) mobilise toute son ingéniosité et son humour pour survivre."},

    # === PRISON / SOUS-MARIN / ZOMBIES / ESPIONNAGE / BOXE / ENQUÊTE / CUISINE / TWIST / COMÉDIE FR ===
    {"id": "tt0111161", "type": "movie", "name": "Les Évadés", "year": 1994, "runtime": 142, "rating": "9.3", "lang": "en", "themes": ["prison", "drame", "classique"], "director": "Frank Darabont", "pitch": "Condamné à tort, un banquier noue une amitié indéfectible derrière les barreaux et prépare patiemment sa liberté."},
    {"id": "tt7458762", "type": "movie", "name": "Le Chant du loup", "year": 2019, "runtime": 115, "rating": "6.9", "lang": "fr", "themes": ["sousmarin", "thriller", "guerre", "action"], "director": "Antonin Baudry", "pitch": "Un analyste acoustique à l'oreille d'or à bord d'un sous-marin nucléaire français doit identifier un son inconnu au bord de la crise."},
    {"id": "tt5700672", "type": "movie", "name": "Dernier train pour Busan", "year": 2016, "runtime": 118, "rating": "7.6", "lang": "ko", "themes": ["kdrama", "zombie", "horreur", "action", "survie", "famille"], "director": "Yeon Sang-ho", "pitch": "Un virus foudroyant envahit un train à grande vitesse entre Séoul et Busan : un père et sa fille luttent pour survivre dans un huis clos survolté."},
    {"id": "tt4063800", "type": "series", "name": "Le Bureau des légendes", "year": 2015, "runtime": 52, "rating": "8.7", "lang": "fr", "themes": ["espionnage", "thriller", "drame"], "director": "Éric Rochant", "pitch": "De retour de six ans sous couverture, un agent de la DGSE peine à quitter sa fausse identité. La meilleure série d'espionnage française."},
    {"id": "tt1291584", "type": "movie", "name": "Warrior", "year": 2011, "runtime": 140, "rating": "8.1", "lang": "en", "themes": ["boxe", "sport", "famille", "drame", "action"], "director": "Gavin O'Connor", "actors": ["tom hardy", "joel edgerton", "nick nolte"], "pitch": "Deux frères brouillés montent dans la même cage d'un tournoi de MMA pour sauver leurs familles. Combats viscéraux et émotion énorme."},
    {"id": "tt0075148", "type": "movie", "name": "Rocky", "year": 1976, "runtime": 120, "rating": "8.1", "lang": "en", "themes": ["boxe", "sport", "drame", "classique", "feelgood"], "director": "John G. Avildsen", "actors": ["sylvester stallone", "talia shire", "carl weathers", "burgess meredith"], "pitch": "À Philadelphie, un boxeur inconnu de quartier, Rocky Balboa (Sylvester Stallone), obtient soudain sa chance contre le champion du monde poids lourds Apollo Creed. Oscar du meilleur film et mythe absolu du cinéma de boxe."},
    {"id": "tt0079817", "type": "movie", "name": "Rocky II : La Revanche", "year": 1979, "runtime": 119, "rating": "7.3", "lang": "en", "themes": ["boxe", "sport", "drame", "classique"], "director": "Sylvester Stallone", "actors": ["sylvester stallone", "talia shire", "carl weathers"], "pitch": "Après son combat héroïque face à Apollo Creed, Rocky Balboa tente de raccrocher les gants… jusqu'au défi de la revanche ultime sur le ring."},
    {"id": "tt0084602", "type": "movie", "name": "Rocky III : L'Œil du tigre", "year": 1982, "runtime": 99, "rating": "6.8", "lang": "en", "themes": ["boxe", "sport", "action", "drame", "classique"], "director": "Sylvester Stallone", "actors": ["sylvester stallone", "mr. t", "carl weathers"], "pitch": "Devenu champion célébré, Rocky perd son titre face au féroce Clubber Lang (Mr. T) et retrouve l'œil du tigre grâce à son ancien rival Apollo Creed."},
    {"id": "tt0089927", "type": "movie", "name": "Rocky IV", "year": 1985, "runtime": 91, "rating": "6.9", "lang": "en", "themes": ["boxe", "sport", "action", "drame", "classique"], "director": "Sylvester Stallone", "actors": ["sylvester stallone", "dolph lundgren", "carl weathers"], "pitch": "Dans les années 80, Rocky Balboa s'envole en URSS pour affronter le colosse soviétique Ivan Drago (Dolph Lundgren) après un drame sur le ring. Un classique survolté de 1h31."},
    {"id": "tt0081398", "type": "movie", "name": "Raging Bull", "original_title": "Raging Bull", "year": 1980, "runtime": 129, "rating": "8.1", "lang": "en", "themes": ["boxe", "sport", "drame", "histoire", "classique"], "director": "Martin Scorsese", "actors": ["robert de niro", "joe pesci", "cathy moriarty"], "pitch": "Chef-d'œuvre en noir et blanc de Martin Scorsese : l'ascension fulgurante et la chute autodestructrice du boxeur Jake LaMotta, incarné magistralement par Robert De Niro."},
    {"id": "tt0078950", "type": "movie", "name": "Le Champion", "original_title": "The Champ", "year": 1979, "runtime": 121, "rating": "6.9", "lang": "en", "themes": ["boxe", "sport", "drame", "famille", "classique"], "director": "Franco Zeffirelli", "actors": ["jon voight", "faye dunaway", "ricky schroder"], "pitch": "Un ancien champion de boxe déchu (Jon Voight) remonte sur le ring dans les années 70 pour offrir un avenir digne à son jeune fils. Un classique poignant du cinéma de boxe."},
    {"id": "tt0068575", "type": "movie", "name": "Fat City", "original_title": "Fat City", "year": 1972, "runtime": 100, "rating": "7.4", "lang": "en", "themes": ["boxe", "sport", "drame", "classique", "niche"], "director": "John Huston", "actors": ["stacy keach", "jeff bridges", "susan tyrrell"], "pitch": "Dans la Californie des années 70, un boxeur sur le déclin croise un jeune espoir plein d'illusions : le chef-d'œuvre réaliste de John Huston sur l'envers du ring."},
    {"id": "tt0073092", "type": "movie", "name": "Le Bagarreur", "original_title": "Hard Times", "year": 1975, "runtime": 93, "rating": "7.2", "lang": "en", "themes": ["boxe", "sport", "action", "drame", "classique"], "director": "Walter Hill", "actors": ["charles bronson", "james coburn"], "pitch": "Pendant la Grande Dépression, un vagabond taciturne (Charles Bronson) enchaîne les combats de boxe clandestins à poings nus pour survivre. Sec, nerveux et culte."},
    {"id": "tt0082090", "type": "movie", "name": "Tendre Voyou", "original_title": "Body and Soul", "year": 1981, "runtime": 109, "rating": "6.0", "lang": "en", "themes": ["boxe", "sport", "drame", "classique"], "director": "George Bowers", "actors": ["leon isaac kennedy", "jayne kennedy", "muhammad ali"], "pitch": "Un jeune boxeur prometteur monte sur le ring pour sauver sa sœur malade et fait face aux pressions du milieu dans ce classique boxe des années 80."},
    {"id": "tt0174856", "type": "movie", "name": "Hurricane Carter", "original_title": "The Hurricane", "year": 1999, "runtime": 146, "rating": "7.6", "lang": "en", "themes": ["boxe", "sport", "prison", "drame", "histoire"], "director": "Norman Jewison", "actors": ["denzel washington", "vicellous reon shannon"], "pitch": "L'histoire vraie du boxeur Rubin « Hurricane » Carter (Denzel Washington), emprisonné à tort pendant vingt ans et qui se bat pour prouver son innocence."},
    {"id": "tt0049778", "type": "movie", "name": "Marqué par la haine", "original_title": "Somebody Up There Likes Me", "year": 1956, "runtime": 113, "rating": "7.4", "lang": "en", "themes": ["boxe", "sport", "drame", "histoire", "classique"], "director": "Robert Wise", "actors": ["paul newman", "pier angeli"], "pitch": "La jeunesse rebelle puis l'ascension jusqu'au titre mondial du légendaire boxeur Rocky Graziano, incarné par un Paul Newman habité."},
    {"id": "tt0405159", "type": "movie", "name": "Million Dollar Baby", "year": 2004, "runtime": 132, "rating": "8.1", "lang": "en", "themes": ["boxe", "sport", "drame", "classique"], "director": "Clint Eastwood", "actors": ["clint eastwood", "hilary swank", "morgan freeman"], "pitch": "Un vieux entraîneur de boxe bourru (Clint Eastwood) accepte d'entraîner une serveuse déterminée de 31 ans (Hilary Swank). Quatre Oscars et une émotion bouleversante."},
    {"id": "tt0248667", "type": "movie", "name": "Ali", "year": 2001, "runtime": 157, "rating": "6.8", "lang": "en", "themes": ["boxe", "sport", "drame", "histoire"], "director": "Michael Mann", "actors": ["will smith", "jamie foxx", "jon voight"], "pitch": "Dix années décisives de la vie du légendaire champion de boxe Mohamed Ali (Will Smith), entre combats mythiques sur le ring et engagements hors norme."},
    {"id": "tt0352248", "type": "movie", "name": "De l'ombre à la lumière", "year": 2005, "runtime": 144, "rating": "8.0", "lang": "en", "themes": ["boxe", "sport", "drame", "famille", "histoire"], "director": "Ron Howard", "actors": ["russell crowe", "renee zellweger", "paul giamatti"], "pitch": "L'histoire vraie du boxeur Jim Braddock (Russell Crowe) qui, ruiné par la Grande Dépression, remonte sur le ring pour sauver sa famille."},
    {"id": "tt0964517", "type": "movie", "name": "Fighter", "year": 2010, "runtime": 116, "rating": "7.8", "lang": "en", "themes": ["boxe", "sport", "drame", "famille", "histoire"], "director": "David O. Russell", "actors": ["mark wahlberg", "christian bale", "amy adams"], "pitch": "L'ascension du boxeur Micky Ward (Mark Wahlberg) entraîné par son demi-frère brillant mais tourmenté (Christian Bale, oscarisé)."},
    {"id": "tt3076658", "type": "movie", "name": "Creed : L'Héritage de Rocky Balboa", "year": 2015, "runtime": 133, "rating": "7.6", "lang": "en", "themes": ["boxe", "sport", "drame", "action"], "director": "Ryan Coogler", "actors": ["michael b. jordan", "sylvester stallone", "tessa thompson"], "pitch": "Le fils d'Apollo Creed demande à Rocky Balboa de devenir son entraîneur pour se faire un nom sur le ring. Moderne, tendu et vibrant."},
    {"id": "tt1798684", "type": "movie", "name": "La Rage au ventre", "year": 2015, "runtime": 124, "rating": "7.4", "lang": "en", "themes": ["boxe", "sport", "drame", "famille"], "director": "Antoine Fuqua", "actors": ["jake gyllenhaal", "rachel mcadams", "forest whitaker"], "pitch": "Après un drame qui lui coûte tout, un champion de boxe (Jake Gyllenhaal) repart de zéro dans une salle modeste pour reconquérir sa fille et sa dignité."},
    {"id": "tt0083944", "type": "movie", "name": "Rambo", "year": 1982, "runtime": 93, "rating": "7.7", "lang": "en", "themes": ["action", "guerre", "survie", "classique"], "director": "Ted Kotcheff", "actors": ["sylvester stallone", "brian dennehy", "richard crenna"], "pitch": "Poussé à bout par le shérif d'une petite ville, un vétéran du Vietnam (Sylvester Stallone) se retranche en forêt et mène une guérilla implacable."},
    {"id": "tt0095016", "type": "movie", "name": "Piège de cristal", "year": 1988, "runtime": 132, "rating": "8.2", "lang": "en", "themes": ["action", "thriller", "braquage", "classique"], "director": "John McTiernan", "actors": ["bruce willis", "alan rickman"], "pitch": "Le soir de Noël, un flic new-yorkais (Bruce Willis) se retrouve seul pieds nus dans un gratte-ciel pris d'assaut par un commando redoutable. Le roi absolu du film d'action des années 80."},
    {"id": "tt0088247", "type": "movie", "name": "Terminator", "year": 1984, "runtime": 107, "rating": "8.1", "lang": "en", "themes": ["scifi", "action", "timetravel", "thriller", "classique"], "director": "James Cameron", "actors": ["arnold schwarzenegger", "linda hamilton", "michael biehn"], "pitch": "Un cyborg tueur venu du futur (Arnold Schwarzenegger) débarque dans le Los Angeles de 1984 pour éliminer Sarah Connor avant la naissance de son fils."},
    {"id": "tt0103064", "type": "movie", "name": "Terminator 2 : Le Jugement dernier", "year": 1991, "runtime": 137, "rating": "8.6", "lang": "en", "themes": ["scifi", "action", "timetravel", "classique"], "director": "James Cameron", "actors": ["arnold schwarzenegger", "linda hamilton", "edward furlong"], "pitch": "Un Terminator reprogrammé doit protéger le jeune John Connor face à un prototype en métal liquide quasi indestructible. Sommet absolu du cinéma d'action-SF."},
    {"id": "tt0086250", "type": "movie", "name": "Scarface", "year": 1983, "runtime": 170, "rating": "8.3", "lang": "en", "themes": ["mafia", "crime", "drame", "classique"], "director": "Brian De Palma", "actors": ["al pacino", "michelle pfeiffer", "steven bauer"], "pitch": "L'ascension fulgurante et mégalomane de Tony Montana (Al Pacino), immigré cubain devenu roi de la drogue dans le Miami des années 80."},
    {"id": "tt0087538", "type": "movie", "name": "Karaté Kid", "year": 1984, "runtime": 126, "rating": "7.3", "lang": "en", "themes": ["sport", "lycee", "feelgood", "classique"], "director": "John G. Avildsen", "actors": ["ralph macchio", "pat morita", "elisabeth shue"], "pitch": "Harcelé dans son nouveau lycée en Californie, Daniel apprend le karaté auprès du sage M. Miyagi à travers des exercices inattendus avant le grand tournoi."},
    {"id": "tt0092675", "type": "movie", "name": "Bloodsport : Tous les coups sont permis", "year": 1988, "runtime": 92, "rating": "6.8", "lang": "en", "themes": ["action", "sport", "classique"], "director": "Newt Arnold", "actors": ["jean-claude van damme", "bolo yeung", "forest whitaker"], "pitch": "Un combattant américain (Jean-Claude Van Damme) participe au Kumite, tournoi clandestin d'arts martiaux à Hong Kong où s'affrontent les meilleurs du monde."},
    {"id": "tt0088763", "type": "movie", "name": "Retour vers le futur", "original_title": "Back to the Future", "year": 1985, "runtime": 116, "rating": "8.5", "lang": "en", "themes": ["timetravel", "voiture_temps", "scifi", "comedie", "aventure", "classique"], "director": "Robert Zemeckis", "actors": ["michael j. fox", "christopher lloyd"], "pitch": "Propulsé en 1955 à bord de la voiture DeLorean du Doc Brown, Marty McFly doit absolument faire tomber ses parents amoureux pour ne pas disparaître."},
    {"id": "tt0096874", "type": "movie", "name": "Retour vers le futur II", "original_title": "Back to the Future Part II", "year": 1989, "runtime": 108, "rating": "7.8", "lang": "en", "themes": ["timetravel", "voiture_temps", "scifi", "comedie", "aventure", "classique"], "director": "Robert Zemeckis", "actors": ["michael j. fox", "christopher lloyd"], "pitch": "Marty et Doc embarquent dans la DeLorean volante vers 2015 puis un 1985 dystopique pour réparer la ligne temporelle."},
    {"id": "tt0099088", "type": "movie", "name": "Retour vers le futur III", "original_title": "Back to the Future Part III", "year": 1990, "runtime": 118, "rating": "7.4", "lang": "en", "themes": ["timetravel", "voiture_temps", "scifi", "western", "comedie", "classique"], "director": "Robert Zemeckis", "actors": ["michael j. fox", "christopher lloyd"], "pitch": "Marty remonte jusqu'au Far West de 1885 au volant de la DeLorean pour sauver le Doc Brown d'un duel fatal."},
    {"id": "tt0080025", "type": "movie", "name": "C'était demain", "original_title": "Time After Time", "year": 1979, "runtime": 112, "rating": "7.1", "lang": "en", "themes": ["timetravel", "scifi", "thriller", "enquete", "classique"], "director": "Nicholas Meyer", "actors": ["malcolm mcdowell", "david warner", "mary steenburgen"], "pitch": "L'écrivain H.G. Wells utilise sa machine à voyager dans le temps pour poursuivre Jack l'Éventreur dans le San Francisco moderne de 1979."},
    {"id": "tt0081633", "type": "movie", "name": "Bandits, bandits", "original_title": "Time Bandits", "year": 1981, "runtime": 116, "rating": "6.9", "lang": "en", "themes": ["timetravel", "fantastique", "aventure", "comedie", "classique"], "director": "Terry Gilliam", "actors": ["sean connery", "john cleese", "craig warnock"], "pitch": "Un garçon embarque avec une bande de voleurs voyageant d'époque en époque à travers des brèches temporelles dans ce classique fantastique de Terry Gilliam."},
    {"id": "tt0080736", "type": "movie", "name": "Nimitz, retour vers l'enfer", "original_title": "The Final Countdown", "year": 1980, "runtime": 103, "rating": "6.7", "lang": "en", "themes": ["timetravel", "scifi", "guerre", "action", "classique"], "director": "Don Taylor", "actors": ["kirk douglas", "martin sheen"], "pitch": "En 1980, le porte-avions nucléaire USS Nimitz traverse un vortex temporel et se retrouve au large de Pearl Harbor la veille de l'attaque de 1941."},
    {"id": "tt0096928", "type": "movie", "name": "L'Excellente Aventure de Bill et Ted", "original_title": "Bill & Ted's Excellent Adventure", "year": 1989, "runtime": 90, "rating": "6.9", "lang": "en", "themes": ["timetravel", "scifi", "comedie", "lycee", "classique"], "director": "Stephen Herek", "actors": ["keanu reeves", "alex winter", "george carlin"], "pitch": "Deux lycéens rockeurs (dont Keanu Reeves) voyagent à travers l'histoire dans une cabine téléphonique temporelle pour réussir leur exposé."},
    {"id": "tt0091738", "type": "movie", "name": "Peggy Sue s'est mariée", "original_title": "Peggy Sue Got Married", "year": 1986, "runtime": 103, "rating": "6.4", "lang": "en", "themes": ["timetravel", "comedie", "drame", "romance", "classique"], "director": "Francis Ford Coppola", "actors": ["kathleen turner", "nicolas cage", "jim carrey"], "pitch": "En plein bal des anciens, Peggy Sue s'évanouit et se réveille vingt-cinq ans plus tôt au lycée, avec la chance de changer sa vie."},

    # === JEUX POUR ENFANTS / JEUX DE SURVIE (K-DRAMA & ASIE) ===
    {"id": "tt10919420", "type": "series", "name": "Squid Game", "original_title": "Squid Game", "year": 2021, "runtime": 55, "rating": "8.0", "lang": "ko", "themes": ["kdrama", "jeux_survie", "survie", "thriller", "drame", "classes_sociales"], "director": "Hwang Dong-hyuk", "actors": ["lee jung-jae", "park hae-soo", "jung ho-yeon"], "pitch": "Des centaines de joueurs endettés acceptent de participer à des jeux d'enfants coréens (1, 2, 3 Soleil, billes…) où chaque élimination est mortelle pour remporter un pactole gigantesque."},
    {"id": "tt30423279", "type": "series", "name": "The 8 Show", "original_title": "The 8 Show", "year": 2024, "runtime": 52, "rating": "7.2", "lang": "ko", "themes": ["kdrama", "jeux_survie", "survie", "thriller", "classes_sociales", "drame"], "director": "Han Jae-rim", "actors": ["ryu jun-yeol", "chun woo-hee"], "pitch": "Huit inconnus enfermés dans un immeuble de huit étages participent à un jeu de survie sadique où le temps rapporte de l'argent au prix d'inégalités brutales."},
    {"id": "tt10795658", "type": "series", "name": "Alice in Borderland", "original_title": "Imawa no Kuni no Arisu", "year": 2020, "runtime": 50, "rating": "7.7", "lang": "ja", "themes": ["jeux_survie", "survie", "thriller", "scifi", "action"], "director": "Shinsuke Sato", "actors": ["kento yamazaki", "tao tsuchiya"], "pitch": "Propulsés dans un Tokyo désert, un gamer et ses amis doivent survivre à des jeux mortels classés par cartes à jouer pour prolonger leur visa."},
    {"id": "tt0978076", "type": "series", "name": "Liar Game", "original_title": "Liar Game", "year": 2007, "runtime": 45, "rating": "7.7", "lang": "ja", "themes": ["jeux_survie", "thriller", "mystere", "twist"], "director": "Hiroaki Matsuyama", "actors": ["erika toda", "shota matsuda"], "pitch": "Une étudiante trop naïve est piégée dans un tournoi de jeux psychologiques à gros enjeux et s'allie à un escroc de génie pour déjouer les pièges."},
    {"id": "tt29311421", "type": "series", "name": "Pyramid Game", "original_title": "Pyramid Game", "year": 2024, "runtime": 55, "rating": "7.4", "lang": "ko", "themes": ["kdrama", "jeux_survie", "lycee", "thriller", "drame"], "director": "Park So-yeon", "actors": ["bona", "jang da-ah"], "pitch": "Dans un lycée coréen, les élèves votent chaque mois dans un jeu cruel qui classe la classe en pyramide où les dernières subissent la loi des autres."},
    {"id": "tt29899652", "type": "series", "name": "Night Has Come", "original_title": "Night Has Come", "year": 2023, "runtime": 35, "rating": "7.0", "lang": "ko", "themes": ["kdrama", "jeux_survie", "horreur", "lycee", "thriller", "survie"], "director": "Im Dae-woong", "actors": ["lee jae-in", "kim woo-seok"], "pitch": "Lors d'une sortie scolaire, des lycéens coréens sont forcés de jouer à une partie réelle et mortelle du jeu du Loup-Garou / Mafia."},
    {"id": "tt0266308", "type": "movie", "name": "Battle Royale", "original_title": "Battle Royale", "year": 2000, "runtime": 114, "rating": "7.6", "lang": "ja", "themes": ["jeux_survie", "survie", "thriller", "action", "lycee", "classique"], "director": "Kinji Fukasaku", "actors": ["tatsuya fujiwara", "takeshi kitano"], "pitch": "Le film culte qui a inspiré tout le genre des jeux de survie : une classe japonaise est déposée sur une île où un seul survivant pourra repartir."},

    # === DESSINS ANIMÉS / ANIMÉS COMBATS LASER, DESTRUCTION DE PLANÈTES, CHEVEUX JAUNES ===
    {"id": "tt0121220", "type": "series", "name": "Dragon Ball Z", "original_title": "Dragon Ball Z", "year": 1989, "runtime": 24, "rating": "8.8", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "scifi", "fantastique", "classique"], "director": "Daisuke Nishio", "actors": ["masako nozawa", "ryo horikawa"], "pitch": "Son Goku et ses alliés défendent la Terre lors de combats titanesques aux rayons d'énergie capables de détruire des planètes, avec les transformations mythiques en Super Saiyan aux cheveux jaunes."},
    {"id": "tt1409055", "type": "series", "name": "Dragon Ball Z Kai", "original_title": "Dragon Ball Kai", "year": 2009, "runtime": 24, "rating": "8.3", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "scifi"], "director": "Yasuhiro Nowatari", "pitch": "La version remasterisée et rythmée de Dragon Ball Z fidèle au manga, concentrée sur les grands combats cosmiques et transformations en Super Saiyan."},
    {"id": "tt4644488", "type": "series", "name": "Dragon Ball Super", "original_title": "Dragon Ball Super", "year": 2015, "runtime": 24, "rating": "8.4", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "scifi"], "director": "Kimitoshi Chioka", "pitch": "La suite directe de Dragon Ball Z où Goku et Vegeta affrontent des dieux de la destruction et combattent dans un tournoi multiversel pour sauver les univers."},
    {"id": "tt0139774", "type": "series", "name": "Dragon Ball GT", "original_title": "Dragon Ball GT", "year": 1996, "runtime": 24, "rating": "6.8", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "scifi"], "director": "Osamu Kasai", "pitch": "Redevenu enfant, Goku parcourt la galaxie à la recherche des boules de cristal aux étoiles noires entre combats énergétiques et nouvelles transformations."},
    {"id": "tt0088509", "type": "series", "name": "Dragon Ball", "original_title": "Dragon Ball", "year": 1986, "runtime": 24, "rating": "8.6", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "comedie", "classique"], "director": "Minoru Okazaki", "pitch": "Les origines cultes de Son Goku, jeune garçon surdoué des arts martiaux parti avec Bulma en quête des sept Dragon Balls et de ses premiers Kaméhaméhas."},
    {"id": "tt0161952", "type": "series", "name": "Les Chevaliers du Zodiaque", "original_title": "Saint Seiya", "year": 1986, "runtime": 24, "rating": "8.4", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "fantastique", "classique"], "director": "Kōzō Morishita", "pitch": "De jeunes chevaliers en armures sacrées protègent la déesse Athéna grâce à leur cosmos et des attaques d'énergie fulgurantes."},
    {"id": "tt0185133", "type": "series", "name": "Yu Yu Hakusho", "original_title": "Yû Yû Hakusho", "year": 1992, "runtime": 24, "rating": "8.5", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "fantastique", "classique"], "director": "Noriyuki Abe", "pitch": "Devenu détective du monde spirituel, Yusuke affronte des démons lors de tournois explosifs à coups de rayons d'énergie spirituelle."},
    {"id": "tt0367413", "type": "series", "name": "Sonic X", "original_title": "Sonic X", "year": 2003, "runtime": 22, "rating": "6.5", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "scifi"], "director": "Hajime Kamegaki", "pitch": "Téléporté sur Terre, Sonic affronte le Dr Eggman et se transforme en Super Sonic doré grâce aux Émeraudes du Chaos."},
    {"id": "tt2098220", "type": "series", "name": "Hunter x Hunter", "original_title": "Hunter x Hunter", "year": 2011, "runtime": 24, "rating": "9.0", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "fantastique"], "director": "Hiroshi Kōjina", "pitch": "Gon part sur les traces de son père et découvre le Nen, un système de combats d'aura et d'énergie d'une richesse stratégique exceptionnelle."},
    {"id": "tt4508902", "type": "series", "name": "One Punch Man", "original_title": "One Punch Man", "year": 2015, "runtime": 24, "rating": "8.7", "lang": "ja", "themes": ["anime", "shonen_cosmique", "superhero", "action", "comedie"], "director": "Shingo Natsume", "pitch": "Un héros si puissant qu'il terrrasse des extraterrestres destructeurs de planètes d'un seul coup de poing cherche enfin un adversaire à sa mesure."},
    {"id": "tt0988824", "type": "series", "name": "Naruto Shippuden", "original_title": "Naruto: Shippûden", "year": 2007, "runtime": 24, "rating": "8.7", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "aventure", "fantastique"], "director": "Hayato Date", "pitch": "Combats ninjas titanesques, transformations énergétiques dorées et techniques destructrices dans l'un des plus grands shonen modernes."},
    {"id": "tt0434665", "type": "series", "name": "Bleach", "original_title": "Bleach", "year": 2004, "runtime": 24, "rating": "8.2", "lang": "ja", "themes": ["anime", "shonen_cosmique", "action", "fantastique"], "director": "Noriyuki Abe", "pitch": "Ichigo obtient les pouvoirs d'un Shinigami et libère des vagues d'énergie et transformations Bankai spectaculaires face aux Hollows."},
    {"id": "tt0075314", "type": "movie", "name": "Taxi Driver", "year": 1976, "runtime": 114, "rating": "8.2", "lang": "en", "themes": ["drame", "crime", "thriller", "classique"], "director": "Martin Scorsese", "actors": ["robert de niro", "jodie foster", "harvey keitel"], "pitch": "Insomniaque dans le New York nocturne des années 70, un chauffeur de taxi solitaire (Robert De Niro) s'enfonce dans une obsession vertigineuse."},
    {"id": "tt0102926", "type": "movie", "name": "Le Silence des agneaux", "year": 1991, "runtime": 118, "rating": "8.6", "lang": "en", "themes": ["enquete", "thriller", "crime", "horreur", "classique"], "director": "Jonathan Demme", "actors": ["jodie foster", "anthony hopkins"], "pitch": "Pour arrêter un tueur en série, une jeune recrue du FBI (Jodie Foster) doit collaborer avec le brillant et terrifiant psychiatre cannibale Hannibal Lecter (Anthony Hopkins)."},
    {"id": "tt0110912", "type": "movie", "name": "Pulp Fiction", "year": 1994, "runtime": 154, "rating": "8.9", "lang": "en", "themes": ["crime", "mafia", "boxe", "comedie", "classique"], "director": "Quentin Tarantino", "actors": ["john travolta", "samuel l. jackson", "uma thurman", "bruce willis"], "pitch": "Les destins croisés de deux tueurs à gages philosophes, d'un boxeur qui refuse de se coucher et d'un parrain de Los Angeles dans le chef-d'œuvre culte de Quentin Tarantino."},
    {"id": "tt0110413", "type": "movie", "name": "Léon", "year": 1994, "runtime": 110, "rating": "8.5", "lang": "fr", "themes": ["action", "crime", "drame", "thriller", "classique"], "director": "Luc Besson", "actors": ["jean reno", "natalie portman", "gary oldman"], "pitch": "Un tueur à gages solitaire de New York (Jean Reno) recueille sa jeune voisine (Natalie Portman) après le massacre de sa famille par un flic corrompu."},
    {"id": "tt0113247", "type": "movie", "name": "La Haine", "year": 1995, "runtime": 98, "rating": "8.1", "lang": "fr", "themes": ["drame", "crime", "classique"], "director": "Mathieu Kassovitz", "actors": ["vincent cassel", "hubert kounde", "said taghmaoui"], "pitch": "Vingt-quatre heures électriques dans la vie de trois amis de banlieue parisienne après une nuit d'émeutes. Un classique fulgurant du cinéma français."},
    {"id": "tt0119038", "type": "movie", "name": "Le Dîner de cons", "year": 1998, "runtime": 80, "rating": "7.7", "lang": "fr", "themes": ["comedie_fr", "comedie", "classique"], "director": "Francis Veber", "actors": ["jacques villeret", "thierry lhermitte", "daniel prevost"], "pitch": "Un éditeur parisien invite François Pignon à son dîner hebdomadaire pour se moquer de lui, mais un lumbago transforme la soirée en catastrophe hilarante."},
    {"id": "tt0250223", "type": "movie", "name": "Astérix et Obélix : Mission Cléopâtre", "year": 2002, "runtime": 107, "rating": "6.7", "lang": "fr", "themes": ["comedie_fr", "comedie", "aventure", "histoire", "classique"], "director": "Alain Chabat", "actors": ["christian clavier", "gerard depardieu", "jamel debbouze", "monica bellucci", "alain chabat"], "pitch": "Cléopâtre parie avec César de bâtir un palais en trois mois : l'architecte Numérobis appelle à la rescousse Astérix, Obélix et Panoramix. Culte absolu de l'humour français."},
    {"id": "tt0114369", "type": "movie", "name": "Seven", "year": 1995, "runtime": 127, "rating": "8.6", "lang": "en", "themes": ["enquete", "thriller", "crime", "classique", "twist"], "director": "David Fincher", "pitch": "Deux inspecteurs traquent un tueur méthodique qui met en scène les sept péchés capitaux. Sombre, tendu et inoubliable."},
    {"id": "tt0936501", "type": "movie", "name": "Taken", "year": 2008, "runtime": 90, "rating": "7.8", "lang": "en", "themes": ["action", "thriller", "famille", "kidnapping", "vengeance"], "director": "Pierre Morel", "pitch": "Lorsque sa fille est kidnappée lors d'un voyage à Paris, un ancien agent d'élite (Liam Neeson) dispose de 96 heures pour la retrouver. Ultra-efficace en 1h30."},
    {"id": "tt0078907", "type": "movie", "name": "Les Bronzés font du ski", "year": 1979, "runtime": 87, "rating": "7.5", "lang": "fr", "themes": ["comedie_fr", "comedie", "amitie", "ski", "classique"], "director": "Patrice Leconte", "pitch": "La bande du Splendid se retrouve aux sports d'hiver entre télésiège en panne, crêpes au sucre et répliques cultes. Un monument de la comédie française en 1h27."},
    {"id": "tt14452776", "type": "series", "name": "The Bear", "year": 2022, "runtime": 34, "rating": "8.6", "lang": "en", "themes": ["cuisine", "famille", "drame", "comedie"], "director": "Christopher Storer", "pitch": "Un prodige de la haute gastronomie revient reprendre la sandwicherie familiale en crise à Chicago. Électrique et bouleversant."},
    {"id": "tt1130884", "type": "movie", "name": "Shutter Island", "year": 2010, "runtime": 138, "rating": "8.2", "lang": "en", "themes": ["twist", "thriller", "mystere", "enquete"], "director": "Martin Scorsese", "actors": ["leonardo dicaprio", "mark ruffalo", "ben kingsley"], "pitch": "Un marshal enquête sur une disparition dans un hôpital psychiatrique isolé sur une île battue par la tempête. Twist final culte."},
    {"id": "tt1375666", "type": "movie", "name": "Inception", "year": 2010, "runtime": 148, "rating": "8.8", "lang": "en", "themes": ["scifi", "action", "thriller", "twist", "braquage", "reve"], "director": "Christopher Nolan", "actors": ["leonardo dicaprio", "marion cotillard", "joseph gordon-levitt", "tom hardy", "cillian murphy"], "pitch": "Un voleur spécialisé dans l'extraction de secrets au cœur des rêves accepte une ultime mission impossible : implanter une idée dans le subconscient d'un héritier."},
    {"id": "tt0209144", "type": "movie", "name": "Memento", "year": 2000, "runtime": 113, "rating": "8.4", "lang": "en", "themes": ["thriller", "twist", "enquete", "mystere", "vengeance"], "director": "Christopher Nolan", "actors": ["guy pearce", "carrie-anne moss", "joe pantoliano"], "pitch": "Atteint d'amnésie antérograde, un homme se tatoue des indices sur le corps et prend des polaroïds pour retrouver le meurtrier de sa femme. Un thriller à rebours génial."},
    {"id": "tt0092099", "type": "movie", "name": "Top Gun", "year": 1986, "runtime": 110, "rating": "6.9", "lang": "en", "themes": ["action", "guerre", "romance", "classique"], "director": "Tony Scott", "actors": ["tom cruise", "val kilmer", "kelly mcgillis"], "pitch": "Un jeune pilote d'avion de chasse surdoué et tête brûlée (Maverick) intègre l'école d'élite de l'aéronavale américaine. Bande-son et combats aériens mythiques des années 80."},
    {"id": "tt0137523", "type": "movie", "name": "Fight Club", "year": 1999, "runtime": 139, "rating": "8.8", "lang": "en", "themes": ["thriller", "twist", "drame", "classique"], "director": "David Fincher", "actors": ["brad pitt", "edward norton", "helena bonham carter"], "pitch": "Un employé insomniaque rencontre un vendeur de savon charismatique et fonde avec lui un club de combat clandestin qui échappe à tout contrôle."},
    {"id": "tt0133093", "type": "movie", "name": "Matrix", "year": 1999, "runtime": 136, "rating": "8.7", "lang": "en", "themes": ["scifi", "action", "hacker", "classique"], "director": "Lana Wachowski", "actors": ["keanu reeves", "laurence fishburne", "carrie-anne moss"], "pitch": "Un programmeur hacker découvre que le monde dans lequel il vit est une simulation informatique et choisit la pilule rouge pour réveiller l'humanité."},
    {"id": "tt0120382", "type": "movie", "name": "The Truman Show", "year": 1998, "runtime": 103, "rating": "8.2", "lang": "en", "themes": ["drame", "comedie", "scifi", "classique"], "director": "Peter Weir", "actors": ["jim carrey", "ed harris", "laura linney"], "pitch": "Depuis sa naissance, Truman vit sans le savoir dans un gigantesque studio télévisé filmé 24h/24 devant des millions de spectateurs."},
    {"id": "tt0109830", "type": "movie", "name": "Forrest Gump", "year": 1994, "runtime": 142, "rating": "8.8", "lang": "en", "themes": ["drame", "comedie", "feelgood", "histoire", "classique"], "director": "Robert Zemeckis", "actors": ["tom hanks", "robin wright", "gary sinise"], "pitch": "Assis sur un banc avec une boîte de chocolats, un homme au cœur pur raconte comment il a traversé malgré lui les grands moments de l'histoire américaine."},
    {"id": "tt0172495", "type": "movie", "name": "Gladiator", "year": 2000, "runtime": 155, "rating": "8.5", "lang": "en", "themes": ["action", "histoire", "vengeance", "drame", "classique"], "director": "Ridley Scott", "actors": ["russell crowe", "joaquin phoenix", "connie nielsen"], "pitch": "Trahi et réduit en esclavage, un général romain devient gladiateur dans l'arène du Colisée pour venger sa famille et défier l'empereur."},
    {"id": "tt1675434", "type": "movie", "name": "Intouchables", "year": 2011, "runtime": 112, "rating": "8.5", "lang": "fr", "themes": ["feelgood", "amitie", "comedie", "comedie_fr", "drame"], "director": "Olivier Nakache", "actors": ["omar sy", "francois cluzet"], "pitch": "La rencontre solaire entre un riche aristocrate tétraplégique et son auxiliaire de vie venu de banlieue : drôle, sincère et lumineux."},
    {"id": "tt0053459", "type": "movie", "name": "Les Yeux sans visage", "year": 1960, "runtime": 88, "rating": "7.6", "lang": "fr", "themes": ["horreur", "classique", "niche", "mystere"], "director": "Georges Franju", "pitch": "Chef-d'œuvre poétique et glaçant du fantastique français : en 1h28, grâce onirique et effroi chirurgical."},
]

# Règles de détection multi-facettes : concept -> (regex FR, mots-clés EN pour TMDB/Wikipedia)
CONCEPT_RULES: list[tuple[str, str, list[str]]] = [
    ("kdrama", r"\b(k[\s-]?dramas?|coreen\w*|coree|seoul|chaebols?)\b", ["south korean", "korean", "chaebol"]),
    ("pdg", r"\b(pdg|patron\w*|boss|milliardair\w*|millionnair\w*|chaebols?|conglomerat\w*|entrepris\w*|dirigeant\w*|directeur\w*|business|homme d.?affaires|femme d.?affaires|empire financier|societe familiale|riche\w*|fortune\w*)\b", ["ceo", "chaebol", "billionaire", "rich man", "business", "corporate"]),
    ("famille", r"\b(famill\w*|histoire de famille|secret\w* de famille|parents?|pere|mere|frere\w*|soeur\w*|belle[- ]famille|belle[- ]mere|dynasti\w*|foyer|fils|fille|clan familial)\b", ["family", "family drama", "rich family", "family conflict", "dynasty"]),
    ("heritage", r"\b(heritag\w*|heritier\w*|succession|testament|dynasti\w*)\b", ["inheritance", "heir", "heiress", "succession"]),
    ("bureau", r"\b(bureau|secretaire|collegue\w*|employe\w*|travail|open space|office|entreprise)\b", ["office romance", "secretary", "workplace", "boss"]),
    ("mariage_arrange", r"\b(mariage arrange|faux mariage|faux couple|contrat de mariage|fiancaille\w* arrange\w*|rendez[- ]vous arrange)\b", ["contract marriage", "arranged marriage", "fake relationship"]),
    ("classes_sociales", r"\b(pauvre\w*|riche\w*|classe\w* sociale\w*|inegalit\w*|infiltr\w*|modeste\w*|bourgeois\w*)\b", ["social class", "class divide", "rich and poor"]),
    ("romance", r"\b(romanc\w*|romantique\w*|amour\w*|histoire d.?amour|couple\w*|romcom|triangle amoureux|coup de foudre|ennemis a amants|passion)\b", ["romance", "romantic comedy", "love"]),
    ("vengeance", r"\b(vengeanc\w*|venger|revanch\w*|trahison\w*|trahi\w*|complot\w*)\b", ["revenge", "betrayal", "conspiracy"]),
    ("yakuza", r"\b(yakuzas?|pegr\w* japonais\w*)\b", ["yakuza", "japanese mafia"]),
    ("mafia", r"\b(mafia\w*|mafieux|mafieuse\w*|gangster\w*|parrain\w*|camorra|cosa nostra|pegr\w*|truand\w*|bandit\w*)\b", ["mafia", "gangster", "organized crime"]),
    ("superhero", r"\b(super[\s-]?heros?|superhero\w*|marvel|dc comics|batman|spider[\s-]?man|avengers|mutants?|justicier\w*)\b", ["superhero", "vigilante"]),
    ("braquage", r"\b(braquag\w*|braqueur\w*|casse\b|cambriolag\w*|hold[\s-]?up|heist|banque|masques?)\b", ["heist", "bank robbery"]),
    ("samourai", r"\b(samourai\w*|samurai\w*|shogun|ronin|katana|ninja\w*)\b", ["samurai", "feudal japan"]),
    ("timetravel", r"\b(voyag\w* dans le temps|boucle temporell\w*|temporel\w*|retour dans le passe|reincarne\w*)\b", ["time travel", "time loop"]),
    ("prison", r"\b(prison\w*|evasion\w*|detenu\w*|carceral\w*|penitencier)\b", ["prison", "prison escape"]),
    ("sousmarin", r"\b(sous[\s-]?marin\w*|submarin\w*)\b", ["submarine"]),
    ("requin", r"\b(requin\w*|shark\w*)\b", ["shark"]),
    ("pirate", r"\b(pirat\w*|corsair\w*|flibustier\w*|galion\w*)\b", ["pirate"]),
    ("espace", r"\b(espac\w*|spatial\w*|astronaut\w*|planete\w*|galaxi\w*|cosmos|mars|lune|vaisseau\w*)\b", ["space", "astronaut"]),
    ("zombie", r"\b(zombi\w*|mort[\s-]?vivant\w*|infecte\w*)\b", ["zombie", "zombie apocalypse"]),
    ("postapo", r"\b(post[\s-]?apo\w*|apocalyp\w*|fin du monde|epidemie|pandemie|dystopi\w*)\b", ["post-apocalyptic", "dystopia"]),
    ("espionnage", r"\b(espion\w*|agent\w* secret\w*|cia|mi6|dgse|infiltrat\w*)\b", ["spy", "espionage"]),
    ("boxe", r"\b(boxe\w*|mma|ufc|arts? martiaux|kung[\s-]?fu|karate|combattant\w*)\b", ["boxing", "martial arts", "mma"]),
    ("enquete", r"\b(enquet\w*|tueur\w* en serie|serial killer\w*|policier\w*|polar\w*|detective\w*|meurtr\w*|inspecteur\w*|criminel\w*)\b", ["detective", "murder investigation", "serial killer"]),
    ("cuisine", r"\b(cuisin\w*|chef\w*|restauran\w*|gastronomi\w*|patisseri\w*|boulang\w*)\b", ["chef", "cooking", "restaurant"]),
    ("echecs", r"\b(echec\w*|chess)\b", ["chess"]),
    ("hacker", r"\b(hacker\w*|piratage informatique|cyber\w*)\b", ["hacker", "cyberpunk"]),
    ("vampire", r"\b(vampir\w*|dracula|loup[\s-]?garou\w*)\b", ["vampire"]),
    ("horreur", r"\b(horreur|epouvant\w*|flippant\w*|terrifiant\w*|fantome\w*|demon\w*|exorcis\w*|hante\w*|slasher|gore)\b", ["horror", "supernatural"]),
    ("twist", r"\b(twist\w*|rebondissement\w*|retournement\w*|psychologique\w*|mindfuck|casse[\s-]?tete)\b", ["plot twist", "psychological thriller"]),
    ("kidnapping", r"\b(kidnapp\w*|enlevement\w*|enleve\w*|otage\w*|disparition\w*|disparu\w*)\b", ["kidnapping", "abduction"]),
    ("ski", r"\b(ski\w*|montagne\w*|neige|sports? d.?hiver)\b", ["skiing", "ski resort", "snow"]),
    ("lycee", r"\b(lycee\w*|lyceen\w*|ecole|college|universite|etudiant\w*|ado\w*)\b", ["high school", "student"]),
    ("jeux_survie", r"\b(jeux? pour enfants?|jeux? d.?enfants?|jeux? de survie|jeu mortel|jeux? mortels?|un deux trois soleil|battle royale|squid game|epreuves? mortelles?)\b", ["survival game", "death game", "children's games"]),
    ("voiture_temps", r"\b(voiture\w*|delorean|bagnole\w*)\b", ["time travel car", "delorean"]),
    ("shonen_cosmique", r"\b(rayons? laser\w*|destruction de planete\w*|detrui\w* des? planete\w*|cheveux jaunes?|cheveux dores?|super saiyan\w*|kamehameha|transformation\w* cheveux|energie cosmique)\b", ["dragon ball", "super saiyan", "energy beam", "planet destruction", "shonen"]),
    ("anime", r"\b(dessins? animes?|animes?|mangas?|ghibli|shonen|seinen|animation japonaise|cartoon\w*)\b", ["anime", "japanese animation"]),
    ("justice", r"\b(avocat\w*|proces|tribunal|juge\w*|juridique\w*|procureur\w*)\b", ["lawyer", "courtroom", "legal drama"]),
    ("medical", r"\b(hopital|medecin\w*|chirurgien\w*|medical\w*|urgences)\b", ["hospital", "doctor", "medical drama"]),
    ("sport", r"\b(sport\w*|foot\w*|basket\w*|formule 1|course auto|tennis|olympique)\b", ["sports", "racing"]),
    ("guerre", r"\b(guerr\w*|soldat\w*|militaire\w*|bataill\w*|armee)\b", ["war", "soldier"]),
    ("western", r"\b(western\w*|cow[\s-]?boy\w*|far west)\b", ["western"]),
    ("feelgood", r"\b(feel[\s-]?good|optimist\w*|rechauffe le coeur|chaleureux|amitie\w*|potes|amis)\b", ["friendship", "feel-good", "heartwarming"]),
    ("comedie_fr", r"\b(comedie\w* francais\w*|film\w* drole\w* francais\w*|splendid|de funes)\b", ["french comedy"]),
    ("comedie", r"\b(comedi\w*|drole\w*|marrant\w*|humour|rire|rigolo)\b", ["comedy"]),
    ("drame", r"\b(dram\w*|emouvant\w*|poignant\w*|triste|bouleversant\w*)\b", ["drama"]),
    ("thriller", r"\b(thriller\w*|suspens\w*|angoiss\w*|haletant\w*|tension)\b", ["thriller", "suspense"]),
    ("action", r"\b(action|explosif|baston|adrenaline|course[\s-]?poursuite)\b", ["action"]),
    ("scifi", r"\b(science[\s-]?fiction|\bsf\b|futur\w*|extraterrestre\w*|alien\w*|robot\w*|ia\b)\b", ["science fiction"]),
    ("fantastique", r"\b(fantastique|fantasy|magi\w*|sorcier\w*|dragon\w*|surnaturel\w*)\b", ["fantasy", "supernatural"]),
    ("histoire", r"\b(historique\w*|epoque|biopic|histoire vraie|moyen age|medieval|vikings?)\b", ["historical", "period drama"]),
    ("roadmovie", r"\b(road[\s-]?movie|road[\s-]?trip|voyage en voiture)\b", ["road trip"]),
    ("survie", r"\b(survi\w*|ile deserte|perdu dans la jungle|naufrag\w*)\b", ["survival"]),
]

ORIGIN_RULES: list[tuple[str, str, str]] = [
    ("ko", r"\b(k[\s-]?dramas?|coreen\w*|coree|chaebols?)\b", "South Korean"),
    ("ja", r"\b(japonais\w*|japon|animes?|mangas?|yakuzas?|samourais?|ghibli)\b", "Japanese"),
    ("en", r"\b(americain\w*|etats[\s-]?unis|hollywood|britannique\w*|anglais\w*)\b", "American"),
    ("fr", r"\b(francais\w*|france|hexagone)\b", "French"),
    ("es", r"\b(espagnol\w*|espagne|mexicain\w*|argentin\w*|colombien\w*)\b", "Spanish"),
    ("it", r"\b(italien\w*|italie)\b", "Italian"),
    ("de", r"\b(allemand\w*|allemagne)\b", "German"),
    ("tr", r"\b(turc\w*|turquie)\b", "Turkish"),
    ("hi", r"\b(indien\w*|inde|bollywood)\b", "Indian"),
    ("zh", r"\b(chinois\w*|chine|hong[\s-]?kong\w*|taiwan\w*|c[\s-]?dramas?)\b", "Chinese"),
    # Villes en second recours uniquement si aucune nationalité explicite n'a été mentionnée
    ("ko", r"\bseoul\b", "South Korean"),
    ("ja", r"\b(tokyo|osaka)\b", "Japanese"),
    ("fr", r"\bparis\b", "French"),
    ("en", r"\b(londres|new york|los angeles)\b", "American"),
    ("es", r"\bmadrid\b", "Spanish"),
    ("it", r"\b(naples|rome)\b", "Italian"),
]

GENRE_TMDB_MOVIE = {
    "horreur": 27, "action": 28, "thriller": 53, "scifi": 878, "comedie": 35, "drame": 18,
    "enquete": 80, "mafia": 80, "braquage": 80, "western": 37, "fantastique": 14,
    "anime": 16, "romance": 10749, "guerre": 10752, "histoire": 36, "famille": 18,
}
GENRE_TMDB_TV = {
    "horreur": 9648, "action": 10759, "thriller": 9648, "scifi": 10765, "comedie": 35, "drame": 18,
    "enquete": 80, "mafia": 80, "braquage": 80, "western": 37, "fantastique": 10765,
    "anime": 16, "romance": 18, "guerre": 10768, "famille": 18,
}

STOPWORDS_FR = {
    "je", "j", "ai", "envie", "de", "d", "du", "des", "un", "une", "le", "la", "les", "l",
    "regarder", "voir", "cherche", "veux", "voudrais", "aimerais", "propose", "moi", "me",
    "conseille", "trouve", "retrouve", "retrouver", "donne", "film", "films", "serie", "series", "mini", "qui", "que",
    "quoi", "parle", "parlant", "avec", "sans", "dans", "sur", "pour", "par", "en", "au", "aux",
    "et", "ou", "mais", "donc", "car", "ni", "etc", "genre", "style", "type", "sorte", "espece",
    "histoire", "histoires", "truc", "chose", "bon", "bonne", "super", "bien", "tres", "trop",
    "peu", "plus", "moins", "vraiment", "plutot", "autre", "autres", "quelque", "ce", "cet",
    "cette", "ces", "mon", "ma", "mes", "soir", "soiree", "est", "sont", "etre", "fait",
    "fais", "comme", "passe", "raconte", "autour", "sujet", "theme", "base", "heures", "heure",
    "minutes", "min", "court", "long", "classique", "recent", "nouveau", "vieux", "ancien", "niche",
    "rappelle", "rappelles", "souviens", "souvenir", "certains", "certain", "certaine", "acteur",
    "acteurs", "actrice", "actrices", "tourne", "tournait", "joue", "jouait", "dedans", "vers",
    "environ", "alentours", "annee", "annees", "precise", "approximative", "sorti", "sortie",
    "debut", "fin", "milieu", "il", "elle", "ils", "elles", "lui", "leur", "y", "a", "ont",
    "etait", "avaient", "avait", "gars", "mec", "homme", "femme", "personnage", "gens", "monde",
    "s", "se", "son", "sa", "ses", "entre", "ans", "an", "quand", "alors", "tout", "tous", "toute",
    "nom", "noms", "titre", "sais", "sait", "savoir", "connais", "connait", "oublie", "oubliee",
    "appelle", "appelait", "comment", "pas", "suis", "bref", "voila", "vraiment", "juste", "peut",
}

NON_PERSON_LEAD_WORDS = {
    "un", "une", "des", "le", "la", "les", "du", "de", "d", "au", "aux", "mon", "ma", "mes",
    "son", "sa", "ses", "ce", "cet", "cette", "ces", "plein", "beaucoup", "quelques", "plusieurs",
    "tout", "tous", "toutes", "rien", "pas", "peu", "trop", "tres", "super", "gros", "grand",
    "petit", "bon", "bonne", "vrai", "vraie", "action", "horreur", "comedie", "drame", "romance",
    "suspense", "thriller", "twist", "reves", "reve", "avions", "avion", "zombies", "zombie",
    "aliens", "requins", "pirates", "humour", "musique", "emotion", "amour", "famille", "pdg",
    "guerre", "espace", "prison", "mafia", "yakuza", "samourai", "braquage", "enquete", "cuisine",
    "acteurs", "acteur", "actrice", "actrices", "certains", "certain", "certaine", "quelqu",
}

PERSON_STOP_WORDS = {
    "vers", "autour", "environ", "aux", "alentours", "en", "de", "du", "des", "dans", "sur",
    "qui", "que", "ou", "et", "mais", "dont", "sorti", "sortie", "tourne", "tournait", "joue",
    "jouait", "il", "elle", "ils", "elles", "pour", "sans", "avec", "annees", "annee", "film",
    "films", "serie", "series", "dedans", "quand", "alors", "comme", "contre", "chez", "sous",
    "entre", "apres", "avant", "pendant", "afin", "etc", "par", "se", "s", "est", "etait", "a",
}


def extract_year_window(qf: str) -> tuple[int | None, int | None, int | None]:
    """Extrait (min_year, max_year, target_year) depuis une année exacte, approximative, relative ou décennie."""
    cur_yr = datetime.date.today().year

    # 1) Plage explicite : « entre 2010 et 2015 » / « 2008-2012 »
    m = re.search(r"\bentre\s+(19\d{2}|20[0-2]\d)\s+et\s+(19\d{2}|20[0-2]\d)\b", qf)
    if m:
        y1, y2 = sorted((int(m.group(1)), int(m.group(2))))
        return y1, y2, None

    # 2) Année approximative : « vers 2010 », « autour de 2012 », « environ 2000 », « aux alentours de 2005 »
    m = re.search(
        r"\b(?:vers|autour\s+de|autour\s+d|environ|aux\s+alentours\s+de|dans\s+les\s+environs\s+de|a\s+peu\s+pres|plutot\s+vers)\s*(?:en\s*)?(19\d{2}|20[0-2]\d)\b",
        qf,
    )
    if m:
        y = int(m.group(1))
        return y - 3, y + 3, y

    # 3) Durée relative : « il y a 10 ans », « il y a environ 15 ans »
    m = re.search(r"\bil\s+y\s+a\s+(?:environ\s+|a\s+peu\s+pres\s+|presque\s+|un\s+peu\s+(?:plus|moins)\s+de\s+)?(\d{1,2})\s+ans?\b", qf)
    if m:
        n = int(m.group(1))
        if 1 <= n <= 90:
            y = cur_yr - n
            return y - 3, y + 3, y

    # 4) Deux décennies combinées : « années 80 ou 70 », « années 70 ou 80 », « années 70-80 »
    m = re.search(
        r"\bannees?\s*(40|50|60|70|80|90|2000|2010|2020|1940|1950|1960|1970|1980|1990)\s*(?:ou|et|a|-)\s*(?:les\s+)?(?:annees?\s*)?(40|50|60|70|80|90|2000|2010|2020|1940|1950|1960|1970|1980|1990)\b",
        qf,
    )
    if m:
        d1 = int(m.group(1))
        d2 = int(m.group(2))
        dec1 = (1900 + d1) if d1 < 100 else d1
        dec2 = (1900 + d2) if d2 < 100 else d2
        return min(dec1, dec2), max(dec1, dec2) + 9, None

    # 4b) Décennie simple : « années 80 », « début des années 2000 », « fin des années 90 », « 80s », « 90s »
    m = re.search(r"\b(?:(debut|fin|milieu)\s+(?:des\s+)?)?annees?\s*(40|50|60|70|80|90|2000|2010|2020|1940|1950|1960|1970|1980|1990)\b", qf)
    if m:
        part = (m.group(1) or "").strip()
        raw_d = int(m.group(2))
        dec = (1900 + raw_d) if raw_d < 100 else raw_d
        if part == "debut":
            return dec, dec + 4, None
        if part == "fin":
            return dec + 6, dec + 9, None
        if part == "milieu":
            return dec + 3, dec + 7, None
        return dec, dec + 9, None

    m = re.search(r"\b(50|60|70|80|90|2000)s\b", qf)
    if m:
        raw_d = int(m.group(1))
        dec = (1900 + raw_d) if raw_d < 100 else raw_d
        return dec, dec + 9, None

    # 5) Année exacte : « de 2014 », « en 2010 », « sorti en 1999 », « 2014 »
    m = re.search(r"\b(19[2-9]\d|20[0-2]\d)\b", qf)
    if m:
        y = int(m.group(1))
        if 1920 <= y <= cur_yr + 2:
            return y - 1, y + 1, y

    return None, None, None


def extract_person_names(raw: str) -> list[str]:
    """Extrait 1 ou 2 noms d'acteurs/réalisateurs même en minuscules ou dictée vocale (sans majuscules)."""
    qf = fold(raw)
    found: list[str] = []

    def _clean_candidate(span: str) -> str:
        toks = [t for t in re.split(r"[\s,]+", span.strip()) if t]
        kept: list[str] = []
        for idx, t in enumerate(toks):
            t_clean = re.sub(r"^[^a-z]+|[^a-z'-]+$", "", t)
            if not t_clean:
                break
            if re.match(r"^(19|20)\d{2}$", t):
                break
            if idx == 0 and (t_clean in NON_PERSON_LEAD_WORDS or t_clean in PERSON_STOP_WORDS):
                return ""
            if idx > 0 and t_clean in PERSON_STOP_WORDS:
                break
            # Prénom composé / particule (« de niro », « di caprio », « van damme », « del toro », « mc... »)
            if len(t_clean) < 2 and t_clean not in ("d",):
                break
            kept.append(t_clean)
            if len(kept) >= 3:
                break
        if len(kept) < 2:
            return ""
        # Vérifier qu'au moins 2 mots ne sont pas des noms communs/genres
        if all(w in NON_PERSON_LEAD_WORDS or w in STOPWORDS_FR for w in kept):
            return ""
        return " ".join(kept)

    # 1) Patterns insensibles à la casse (fonctionne parfaitement en dictée vocale toute en minuscules !)
    cue_pat = re.compile(
        r"\b(?:avec\s+l.?acteur|avec\s+l.?actrice|avec\s+le\s+comedien|avec\s+la\s+comedienne|"
        r"joue\s+par|interprete\s+par|realise\s+par|tourne\s+par|du\s+realisateur|de\s+la\s+realisatrice|"
        r"ou\s+joue|qui\s+joue|mettant\s+en\s+scene|dans\s+lequel\s+joue|acteur|actrice|realisateur|avec)\s+"
        r"([a-z'-]+(?:\s+[a-z'-]+){1,5})",
        re.I,
    )
    for m in cue_pat.finditer(qf):
        chunk = m.group(1)
        # Supporter « avec brad pitt et edward norton » -> 2 acteurs !
        parts = re.split(r"\s+et\s+", chunk, maxsplit=1)
        for p in parts:
            cand = _clean_candidate(p)
            if cand and cand not in found:
                found.append(cand)
        if len(found) >= 2:
            break

    # 2) Secours par majuscules si aucun indice lexical (« Leonardo DiCaprio reves 2010 »)
    if not found:
        for m in re.finditer(r"\b([A-ZÀ-Ý][a-zà-ÿ'-]+(?:\s+(?:de|di|da|del|van|von|le|la|du|mc|mac)?\s*[A-ZÀ-Ý][a-zà-ÿ'-]+){1,2})\b", raw):
            cand = fold(m.group(1))
            if cand and cand.split()[0] not in NON_PERSON_LEAD_WORDS and cand not in found:
                found.append(cand)
                if len(found) >= 2:
                    break

    return found[:2]


def extract_person_name(raw: str) -> str:
    names = extract_person_names(raw)
    return names[0] if names else ""

SPECIFIC_CONCEPTS = {
    "pdg", "famille", "heritage", "bureau", "mariage_arrange", "classes_sociales", "vengeance",
    "yakuza", "mafia", "superhero", "braquage", "samourai", "timetravel", "voiture_temps",
    "jeux_survie", "shonen_cosmique", "prison", "sousmarin", "requin", "pirate", "espace",
    "zombie", "postapo", "espionnage", "boxe", "enquete", "cuisine", "echecs", "hacker",
    "vampire", "twist", "kidnapping", "ski", "lycee", "justice", "medical", "sport", "guerre",
    "western", "roadmovie", "survie",
}


def detect_concepts(qf: str) -> list[str]:
    found = []
    for tag, pat, _ in CONCEPT_RULES:
        if re.search(pat, qf, re.I):
            found.append(tag)
    return found


def detect_origin(qf: str) -> tuple[str, str]:
    for lang, pat, en_label in ORIGIN_RULES:
        if re.search(pat, qf, re.I):
            return lang, en_label
    return "", ""


def extract_reference_title(raw: str) -> str:
    m = re.search(
        r"(?:comme|dans le style de|dans le genre de|similaire a|proche de|facon|a la)\s+[\"«']?([^\"»'.,!?]{2,48})",
        fold(raw),
    )
    if not m:
        return ""
    cand = re.sub(r"\b(en moins de.*|de moins de.*|mais.*|avec.*|sans.*)$", "", m.group(1)).strip()
    if len(cand) < 2 or re.match(r"^(un|une|le|la|les|du|des|film|serie)\b", cand):
        return ""
    return cand


def extract_free_terms(raw: str, exclude_persons: list[str] | None = None) -> list[str]:
    qf = fold(raw)
    for pn in (exclude_persons or []):
        qf = qf.replace(fold(pn), " ")
    qf = re.sub(r"\b(19|20)\d{2}\b", " ", qf)
    qf = re.sub(r"[^a-z0-9\s-]", " ", qf)
    tokens = [t.strip("-") for t in qf.split() if len(t.strip("-")) >= 3 and t.strip("-") not in STOPWORDS_FR]
    seen, out = set(), []
    for t in tokens:
        if t not in seen:
            seen.add(t)
            out.append(t)
    return out[:12]


def _resolve_wiki_titles_to_imdb(titles: list[str], wiki_lang: str, forced_type: str) -> list[dict]:
    if not titles:
        return []
    clean_titles = [t for t in titles if not re.match(r"^(List of|Catégorie:|Liste de|Economy of|Filmographie)", t, re.I)][:10]
    if not clean_titles:
        return []
    rank_map = {fold(t): idx for idx, t in enumerate(clean_titles)}
    joined = "|".join(clean_titles)
    u = f"https://{wiki_lang}.wikipedia.org/w/api.php?action=query&prop=pageprops|extracts&exintro=1&explaintext=1&exsentences=4&ppprop=wikibase_item&redirects=1&format=json&titles={urllib.parse.quote(joined)}"
    d = _fetch_json(u, timeout=4.5)
    pages = (d.get("query") or {}).get("pages") or {} if isinstance(d, dict) else {}
    qids: dict[str, tuple[str, str]] = {}
    for _, pg in pages.items():
        qid = (pg.get("pageprops") or {}).get("wikibase_item")
        t = str(pg.get("title") or "")
        ext = str(pg.get("extract") or "")
        if qid:
            qids[qid] = (t, ext)
    if not qids:
        return []

    wd = _fetch_json(
        "https://www.wikidata.org/w/api.php?action=wbgetentities&props=claims|labels|sitelinks&languages=fr|en&format=json&ids="
        + urllib.parse.quote("|".join(list(qids.keys())[:10])),
        timeout=5.0,
    )
    ents = (wd.get("entities") or {}) if isinstance(wd, dict) else {}
    out = []
    for qid, (wt, ext) in qids.items():
        ent = ents.get(qid) or {}
        claims = ent.get("claims") or {}
        sitelinks = ent.get("sitelinks") or {}
        sitelinks_count = len(sitelinks) if isinstance(sitelinks, dict) else 0
        has_fr_wiki = "frwiki" in sitelinks if isinstance(sitelinks, dict) else False
        imdb = ""
        for cl in (claims.get("P345") or []):
            val = ((cl.get("mainsnak") or {}).get("datavalue") or {}).get("value")
            if isinstance(val, str) and val.startswith("tt"):
                imdb = val
                break
        if not imdb:
            continue
        # Detect series vs movie from P31 (instance of) or title/extract
        p31_ids = {
            (((cl.get("mainsnak") or {}).get("datavalue") or {}).get("value") or {}).get("id")
            for cl in (claims.get("P31") or [])
        }
        is_series = bool(p31_ids & {"Q5398426", "Q15416", "Q581714", "Q1259759", "Q63952888"}) or bool(
            re.search(r"\b(tv series|television series|série télévisée|série sud-coréenne|miniseries|mini-série|drama)\b", f"{wt} {ext}", re.I)
        )
        mtype = "series" if is_series else ("movie" if forced_type != "series" else "series")
        labels = ent.get("labels") or {}
        lbl_fr = (labels.get("fr") or {}).get("value") or ""
        lbl_en = (labels.get("en") or {}).get("value") or ""
        wt_clean = re.sub(r"\s*\([^)]*\)$", "", wt)
        # Éviter d'afficher un titre brut en idéogrammes CJK si un titre français ou anglais existe !
        has_cjk = lambda s: bool(re.search(r"[\u3000-\u9fff\uac00-\ud7af\u0600-\u06ff\u0900-\u097f]", s or ""))
        if lbl_fr and not has_cjk(lbl_fr):
            fr_name = lbl_fr
        elif lbl_en and not has_cjk(lbl_en):
            fr_name = lbl_en
        elif not has_cjk(wt_clean):
            fr_name = wt_clean
        else:
            fr_name = lbl_fr or lbl_en or wt_clean
        # Année précise depuis Wikidata P577 (date de publication) en priorité, sinon intro Wikipedia
        yr_str = ""
        years_p577: list[int] = []
        for cl in (claims.get("P577") or []):
            tval = (((cl.get("mainsnak") or {}).get("datavalue") or {}).get("value") or {}).get("time") or ""
            ym = re.search(r"\b(19\d{2}|20\d{2})\b", str(tval))
            if ym:
                years_p577.append(int(ym.group(1)))
        if years_p577:
            yr_str = str(min(years_p577))
        else:
            yr_m = re.search(r"\b(19\d{2}|20\d{2})\b", ext)
            yr_str = yr_m.group(1) if yr_m else ""
        # Détecter origine régionale (Hong Kong / Chine / Corée / Japon / Inde) pour éviter tout biais non demandé
        ext_low = fold(f"{wt} {ext}")
        inferred_lang = ""
        if re.search(r"\b(hong kong|chinese|mandarin|cantonese|taiwan|martial arts film)\b", ext_low):
            inferred_lang = "zh"
        elif re.search(r"\b(south korean|korean|seoul)\b", ext_low):
            inferred_lang = "ko"
        elif re.search(r"\b(japanese|japan|tokyo)\b", ext_low):
            inferred_lang = "ja"
        elif re.search(r"\b(indian|hindi|bollywood|tamil|telugu)\b", ext_low):
            inferred_lang = "hi"
        elif re.search(r"\b(french|francais|france)\b", ext_low):
            inferred_lang = "fr"
        elif re.search(r"\b(american|united states|british|english)\b", ext_low):
            inferred_lang = "en"
        out.append({
            "id": imdb,
            "type": mtype,
            "name": fr_name,
            "releaseInfo": yr_str,
            "imdbRating": "",
            "description": ext[:380],
            "lang": inferred_lang,
            "sitelinksCount": sitelinks_count,
            "hasFrWiki": has_fr_wiki,
            "isNonLatinTitle": has_cjk(fr_name),
            "poster": f"https://images.metahub.space/poster/medium/{imdb}/img",
            "background": f"https://images.metahub.space/background/medium/{imdb}/img",
            "wikiRank": rank_map.get(fold(wt), 6),
            "source": f"wiki_{wiki_lang}",
        })
    return out


def search_bilingual_wikipedia(
    en_terms: list[str],
    fr_terms: list[str],
    origin_en: str,
    media_type: str,
    hybrid_both: bool = False,
    person_names: list[str] | None = None,
    year_window: tuple[int | None, int | None, int | None] = (None, None, None),
) -> list[dict]:
    p_list = person_names or []
    min_yr, max_yr, target_yr = year_window
    yr_tok = str(target_yr) if target_yr else (f"{min_yr}s" if (min_yr and max_yr and (max_yr - min_yr) == 9) else "")
    ck = fold(f"{origin_en}|{media_type}|{hybrid_both}|{'|'.join(p_list)}|{min_yr}-{max_yr}|{' '.join(en_terms[:6])}|{' '.join(fr_terms[:5])}")
    cached = WIKI_CACHE.get(ck)
    if cached and (time.time() - cached[0]) < 21600:
        return list(cached[1])

    queries: list[tuple[str, str, str]] = []
    en_core = " ".join(en_terms[:6]).strip()
    fr_core = " ".join(fr_terms[:6]).strip()
    person_q = " ".join(f'"{p}"' for p in p_list[:2]).strip()

    # Mode souvenir acteur + année + intrigue (fonctionne même sans clé TMDB !)
    if p_list:
        m_en = "television series" if (media_type == "series" and not hybrid_both) else "film"
        m_fr = "série" if (media_type == "series" and not hybrid_both) else "film"
        p_plain = " ".join(p_list[:2]).strip()
        if len(p_list) >= 2:
            # Intersection de 2 acteurs (+ année) sur Wikipedia EN & FR (sans guillemets stricts pour matcher infobox + cast !)
            queries.append(("en", f"{p_plain} {yr_tok} {m_en} {en_core}".strip(), media_type))
            queries.append(("en", f"{p_plain} {yr_tok} {m_en}".strip(), media_type))
            queries.append(("fr", f"{p_plain} {yr_tok} {m_fr}".strip(), media_type))
            queries.append(("en", f"{p_plain} {m_en}".strip(), media_type))
        else:
            if yr_tok:
                queries.append(("en", f"{p_plain} {yr_tok} {m_en} {en_core}".strip(), media_type))
                queries.append(("fr", f"{p_plain} {yr_tok} {m_fr} {fr_core}".strip(), media_type))
                queries.append(("en", f"{p_plain} {m_en} {en_core}".strip(), media_type))
            else:
                queries.append(("en", f"{p_plain} {m_en} {en_core}".strip(), media_type))
                queries.append(("fr", f"{p_plain} {m_fr} {fr_core}".strip(), media_type))
            if yr_tok:
                queries.append(("en", f"{p_plain} {yr_tok} {m_en}".strip(), media_type))
    else:
        if en_core:
            if hybrid_both or media_type == "movie":
                q_en_m = f"{origin_en} {yr_tok} film {en_core}".strip() if yr_tok else f"{origin_en} film {en_core}".strip()
                queries.append(("en", q_en_m, "movie"))
                if yr_tok:
                    queries.append(("en", f"{origin_en} film {en_core}".strip(), "movie"))
            if hybrid_both or media_type == "series":
                queries.append(("en", f"{origin_en} {yr_tok} television series {en_core}".strip(), "series"))
        if fr_core:
            if hybrid_both or media_type == "movie":
                queries.append(("fr", f"film {yr_tok} {fr_core}".strip(), "movie"))
            if hybrid_both or media_type == "series":
                queries.append(("fr", f"série {yr_tok} {fr_core}".strip(), "series"))

    def _run_one(wlang: str, qstr: str, mtype: str, has_plot: bool) -> list[dict]:
        u = f"https://{wlang}.wikipedia.org/w/api.php?action=query&list=search&srlimit=8&format=json&srsearch={urllib.parse.quote(qstr)}"
        d = _fetch_json(u, timeout=4.5)
        hits = [x["title"] for x in ((d.get("query") or {}).get("search") or [])] if isinstance(d, dict) else []
        res = _resolve_wiki_titles_to_imdb(hits, wlang, mtype)
        if has_plot:
            for item in res:
                item["wikiPlotQuery"] = True
        return res

    out: list[dict] = []
    # Dédupliquer les requêtes identiques
    uniq_q: list[tuple[str, str, str, bool]] = []
    seen_q = set()
    for item_q in queries:
        k = (item_q[0], fold(item_q[1]))
        if k not in seen_q:
            seen_q.add(k)
            has_pl = bool((en_core and en_core.lower() in item_q[1].lower()) or (fr_core and fr_core.lower() in item_q[1].lower()))
            uniq_q.append((item_q[0], item_q[1], item_q[2], has_pl))

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        futs = [ex.submit(_run_one, wl, qs, mt, hp) for wl, qs, mt, hp in uniq_q[:4]]
        for fut in futs:
            try:
                out.extend(fut.result(timeout=6.0))
            except Exception:
                pass
    if out:
        WIKI_CACHE[ck] = (time.time(), out)
    return out


def _tmdb_keyword_ids(term: str, enc_k: str) -> list[str]:
    ck = fold(term)
    cached = KW_CACHE.get(ck)
    if cached and (time.time() - cached[0]) < 86400:
        return cached[1]
    d = _fetch_json(f"https://api.themoviedb.org/3/search/keyword?api_key={enc_k}&query={urllib.parse.quote(term)}", 4.0)
    ids = [str(k["id"]) for k in ((d.get("results") or [])[:3] if isinstance(d, dict) else []) if k.get("id")]
    KW_CACHE[ck] = (time.time(), ids)
    return ids


def search_tmdb_multifacet(
    en_concepts: list[str],
    media_type: str,
    hybrid_both: bool,
    origin_lang: str,
    concepts: list[str],
    tmdb_key: str,
    ref_title: str = "",
    person_names: list[str] | None = None,
    fr_terms: list[str] | None = None,
    year_window: tuple[int | None, int | None, int | None] = (None, None, None),
    max_runtime: int | None = None,
    classic: bool = False,
    recent: bool = False,
) -> list[dict]:
    if not tmdb_key:
        return []
    enc_k = urllib.parse.quote(tmdb_key)
    results: list[dict] = []
    p_list = person_names or []
    min_yr, max_yr, target_yr = year_window

    def _to_item(r: dict, forced_type: str) -> dict | None:
        tid = r.get("id")
        nm = r.get("title") or r.get("name") or ""
        if not tid or not nm:
            return None
        pp = r.get("poster_path") or ""
        bp = r.get("backdrop_path") or ""
        yr = str(r.get("release_date") or r.get("first_air_date") or "")[:4]
        va = r.get("vote_average")
        return {
            "id": f"tmdb:{tid}",
            "type": forced_type,
            "name": nm,
            "releaseInfo": yr,
            "imdbRating": f"{float(va):.1f}" if va else "",
            "description": r.get("overview") or "",
            "poster": f"https://image.tmdb.org/t/p/w500{pp}" if pp else "",
            "background": f"https://image.tmdb.org/t/p/w1280{bp}" if bp else "",
            "lang": r.get("original_language") or "",
            "voteCount": int(r.get("vote_count") or 0),
            "source": "tmdb",
        }

    if ref_title:
        sr = _fetch_json(f"https://api.themoviedb.org/3/search/multi?api_key={enc_k}&language=fr-FR&query={urllib.parse.quote(ref_title)}", 4.5)
        hit = next((x for x in (sr.get("results") or []) if x.get("media_type") in ("movie", "tv")), None) if isinstance(sr, dict) else None
        if hit:
            hep = "tv" if hit.get("media_type") == "tv" else "movie"
            htype = "series" if hep == "tv" else "movie"
            recs = _fetch_json(f"https://api.themoviedb.org/3/{hep}/{hit['id']}/recommendations?api_key={enc_k}&language=fr-FR&page=1", 4.5)
            for r in (recs.get("results") or [])[:15]:
                it = _to_item(r, htype)
                if it:
                    results.append(it)
            if results:
                return results

    if p_list:
        by_key: dict[str, tuple[float, dict]] = {}
        clue_words = set(fr_terms or []) | set(en_concepts or [])
        for p_name in p_list[:2]:
            ps = _fetch_json(f"https://api.themoviedb.org/3/search/person?api_key={enc_k}&language=fr-FR&query={urllib.parse.quote(p_name)}", 4.5)
            p0 = (ps.get("results") or [None])[0] if isinstance(ps, dict) else None
            if not (p0 and p0.get("id")):
                continue
            cred = _fetch_json(f"https://api.themoviedb.org/3/person/{p0['id']}/combined_credits?api_key={enc_k}&language=fr-FR", 4.5)
            pool = (cred.get("cast") or []) + [x for x in (cred.get("crew") or []) if x.get("job") == "Director"]
            seen_for_p = set()
            for r in pool:
                mt = "series" if r.get("media_type") == "tv" else "movie"
                if not hybrid_both and media_type and mt != media_type:
                    continue
                it = _to_item(r, mt)
                if not it:
                    continue
                ck = f"{mt}:{it['id']}"
                if ck in seen_for_p:
                    continue
                seen_for_p.add(ck)
                # Score combiné : proximité d'année + chevauchement synopsis + notoriété
                sc = float(r.get("popularity") or 0) * 0.6 + float(r.get("vote_average") or 0) * 3.0
                if int(r.get("vote_count") or 0) >= 300:
                    sc += 18.0
                yr_i = int(it["releaseInfo"]) if it["releaseInfo"].isdigit() else 0
                if yr_i and (target_yr or min_yr):
                    if target_yr and yr_i == target_yr:
                        sc += 190.0
                    elif target_yr and abs(yr_i - target_yr) == 1:
                        sc += 145.0
                    elif min_yr and max_yr and min_yr <= yr_i <= max_yr:
                        sc += 115.0
                    elif target_yr and abs(yr_i - target_yr) <= 4:
                        sc += 60.0
                    else:
                        sc -= 95.0
                blob = fold(f"{it['name']} {r.get('original_title') or r.get('original_name') or ''} {it['description']}")
                sc += sum(85.0 for w in clue_words if len(w) >= 3 and w in blob)
                if ck in by_key:
                    # Bonus massif si les 2 acteurs demandés jouent ENSEMBLE dans ce titre !
                    prev_sc, prev_it = by_key[ck]
                    prev_it["multiActorHit"] = True
                    by_key[ck] = (prev_sc + sc + 260.0, prev_it)
                else:
                    it["personHit"] = True
                    by_key[ck] = (sc, it)
        if by_key:
            ranked = sorted(by_key.values(), key=lambda x: x[0], reverse=True)
            return [it for _, it in ranked[:20]]

    # Resolve EACH English concept into TMDB keyword IDs in parallel
    kw_groups: list[list[str]] = []
    unique_terms = list(dict.fromkeys([t for t in en_concepts if len(t) >= 3]))[:6]
    if unique_terms:
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
            futs = [ex.submit(_tmdb_keyword_ids, t, enc_k) for t in unique_terms]
            for fut in futs:
                try:
                    ids = fut.result(timeout=4.5)
                    if ids:
                        kw_groups.append(ids)
                except Exception:
                    pass

    types_to_query = ["movie", "series"] if hybrid_both else [media_type]
    for mtype in types_to_query:
        ep = "tv" if mtype == "series" else "movie"
        dkey = "primary_release_date" if mtype == "movie" else "first_air_date"
        base = f"https://api.themoviedb.org/3/discover/{ep}?api_key={enc_k}&language=fr-FR&include_adult=false&sort_by=vote_count.desc&vote_average.gte=6.0"
        if origin_lang:
            base += f"&with_original_language={origin_lang}"
        if max_runtime and mtype == "movie":
            base += f"&with_runtime.lte={max_runtime}"
        if min_yr and max_yr:
            base += f"&{dkey}.gte={min_yr}-01-01&{dkey}.lte={max_yr}-12-31"
        elif classic:
            base += f"&{dkey}.lte=2002-12-31"
        elif recent:
            base += f"&{dkey}.gte=2017-01-01"

        gmap = GENRE_TMDB_TV if mtype == "series" else GENRE_TMDB_MOVIE
        gids = list(dict.fromkeys(str(gmap[c]) for c in concepts if c in gmap))[:2]

        # Pass 1: strict AND intersection of top 2 distinct concept keyword groups
        if len(kw_groups) >= 2:
            and_expr = ",".join(grp[0] for grp in kw_groups[:2])
            d = _fetch_json(f"{base}&with_keywords={urllib.parse.quote(and_expr)}&page=1", 4.5)
            for r in (d.get("results") or [])[:12] if isinstance(d, dict) else []:
                it = _to_item(r, mtype)
                if it:
                    it["tmdbAndHit"] = True
                    results.append(it)

        # Pass 2: weighted OR union of all concept keywords + origin language
        flat_kws = list(dict.fromkeys(kid for grp in kw_groups for kid in grp[:2]))[:8]
        if flat_kws:
            or_expr = "|".join(flat_kws)
            g_part = f"&with_genres={','.join(gids)}" if gids else ""
            d = _fetch_json(f"{base}{g_part}&with_keywords={urllib.parse.quote(or_expr)}&page=1", 4.5)
            for r in (d.get("results") or [])[:14] if isinstance(d, dict) else []:
                it = _to_item(r, mtype)
                if it:
                    results.append(it)
            if not results and g_part:
                d2 = _fetch_json(f"{base}&with_keywords={urllib.parse.quote(or_expr)}&page=1", 4.5)
                for r in (d2.get("results") or [])[:14] if isinstance(d2, dict) else []:
                    it = _to_item(r, mtype)
                    if it:
                        results.append(it)

    return results


def search_cinemeta_topic(topic: str, media_type: str = "movie") -> list[dict]:
    if len(topic.strip()) < 2:
        return []
    d = _fetch_json(f"https://v3-cinemeta.strem.io/catalog/{media_type}/top/search={urllib.parse.quote(topic.strip())}.json", timeout=4.5)
    out = []
    for m in ((d.get("metas") or [])[:10] if isinstance(d, dict) else []):
        mid = str(m.get("id") or "")
        if not mid.startswith("tt"):
            continue
        out.append({
            "id": mid,
            "type": media_type,
            "name": m.get("name") or "",
            "releaseInfo": str(m.get("releaseInfo") or ""),
            "imdbRating": str(m.get("imdbRating") or ""),
            "genres": m.get("genres") or [],
            "description": m.get("description") or "",
            "poster": m.get("poster") or f"https://images.metahub.space/poster/medium/{mid}/img",
            "background": m.get("background") or f"https://images.metahub.space/background/medium/{mid}/img",
            "source": "cinemeta",
        })
    return out


def build_natural_pitch(item: dict, query: str, ref_title: str = "", person_name: str = "", concepts: list[str] | None = None) -> str:
    if item.get("pitch"):
        return item["pitch"]
    name = item.get("name") or "Ce titre"
    yr = str(item.get("releaseInfo") or item.get("year") or "")[:4]
    rating = str(item.get("imdbRating") or item.get("rating") or "").strip()
    kind_lbl = "K-Drama" if (item.get("lang") == "ko" and item.get("type") == "series") else (
        "Film coréen" if (item.get("lang") == "ko" and item.get("type") == "movie") else (
            "Série" if item.get("type") == "series" else "Film"
        )
    )
    desc = re.sub(r"\s+", " ", str(item.get("description") or "")).strip()
    if len(desc) > 235:
        cut = desc[:230]
        sp = cut.rfind(" ")
        desc = (cut[:sp] if sp > 120 else cut) + "…"
    focus = ref_title or person_name or (query[:55].strip() if query else "votre demande")
    intro = f"Pour « {focus} », je vous recommande {name} ({kind_lbl}"
    if yr:
        intro += f", {yr}"
    intro += ")"
    if rating and rating != "0.0":
        intro += f", noté {rating}/10"
    intro += "."
    if desc:
        return f"{intro} {desc}"
    return f"{intro} Un choix parfaitement aligné avec vos critères, à découvrir dès ce soir."


def _call_llm_cinechat(raw_query: str, ai_api_key: str = "") -> dict | None:
    """Appelle un LLM réel avec le prompt système officiel CinéChat (Gemini / Groq / OpenRouter / OpenAI / Ollama / Pollinations)."""
    global _POLLINATIONS_COOLDOWN_UNTIL
    ck = fold(raw_query)
    cached = LLM_CACHE.get(ck)
    if cached and (time.time() - cached[0]) < 21600:
        return cached[1]

    def _parse_json_reply(txt: str) -> dict | None:
        s = (txt or "").strip()
        if s.startswith("```"):
            s = re.sub(r"^```(?:json)?\s*", "", s)
            s = re.sub(r"\s*```$", "", s).strip()
        i0 = s.find("{")
        i1 = s.rfind("}")
        if i0 >= 0 and i1 > i0:
            s = s[i0:i1 + 1]
        try:
            obj = json.loads(s)
            if isinstance(obj, dict) and isinstance(obj.get("results"), list) and obj["results"]:
                return obj
        except Exception:
            pass
        return None

    gemini_key = (ai_api_key if ai_api_key.startswith("AIza") else "") or os.environ.get("GEMINI_API_KEY", "").strip()
    groq_key = (ai_api_key if ai_api_key.startswith("gsk_") else "") or os.environ.get("GROQ_API_KEY", "").strip()
    openrouter_key = (ai_api_key if ai_api_key.startswith("sk-or-") else "") or os.environ.get("OPENROUTER_API_KEY", "").strip()
    openai_key = (ai_api_key if (ai_api_key.startswith("sk-") and not ai_api_key.startswith("sk-or-")) else "") or os.environ.get("OPENAI_API_KEY", "").strip()
    ollama_url = os.environ.get("OLLAMA_URL", "").strip()

    # 1) Google Gemini (gratuit AI Studio / Gemini Flash)
    if gemini_key:
        try:
            u = f"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key={urllib.parse.quote(gemini_key)}"
            body = json.dumps({
                "systemInstruction": {"parts": [{"text": CINECHAT_SYSTEM_PROMPT}]},
                "contents": [{"role": "user", "parts": [{"text": raw_query}]}],
                "generationConfig": {"temperature": 0.2, "responseMimeType": "application/json"},
            }).encode("utf-8")
            req = urllib.request.Request(u, data=body, headers={"Content-Type": "application/json"}, method="POST")
            with urllib.request.urlopen(req, timeout=12) as r:
                d = json.loads(r.read().decode("utf-8", errors="ignore"))
            txt = (((d.get("candidates") or [{}])[0].get("content") or {}).get("parts") or [{}])[0].get("text") or ""
            parsed = _parse_json_reply(txt)
            if parsed:
                LLM_CACHE[ck] = (time.time(), parsed)
                return parsed
        except Exception:
            pass

    # 2) Groq / OpenRouter / OpenAI / Ollama (OpenAI-compatible)
    oai_targets: list[tuple[str, str, str]] = []
    if groq_key:
        oai_targets.append(("https://api.groq.com/openai/v1/chat/completions", f"Bearer {groq_key}", "llama-3.3-70b-versatile"))
    if openrouter_key:
        oai_targets.append(("https://openrouter.ai/api/v1/chat/completions", f"Bearer {openrouter_key}", "meta-llama/llama-3.3-70b-instruct:free"))
    if openai_key:
        oai_targets.append(("https://api.openai.com/v1/chat/completions", f"Bearer {openai_key}", "gpt-4o-mini"))
    if ollama_url:
        oai_targets.append((ollama_url.rstrip("/") + "/v1/chat/completions", "", os.environ.get("OLLAMA_MODEL", "llama3.1")))

    for url, auth, model in oai_targets:
        try:
            hdrs = {"Content-Type": "application/json", "User-Agent": "PirateFlix/6.5"}
            if auth:
                hdrs["Authorization"] = auth
            body = json.dumps({
                "model": model,
                "temperature": 0.2,
                "response_format": {"type": "json_object"},
                "messages": [
                    {"role": "system", "content": CINECHAT_SYSTEM_PROMPT},
                    {"role": "user", "content": raw_query},
                ],
            }).encode("utf-8")
            req = urllib.request.Request(url, data=body, headers=hdrs, method="POST")
            with urllib.request.urlopen(req, timeout=12) as r:
                d = json.loads(r.read().decode("utf-8", errors="ignore"))
            txt = ((d.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
            parsed = _parse_json_reply(txt)
            if parsed:
                LLM_CACHE[ck] = (time.time(), parsed)
                return parsed
        except Exception:
            pass

    # 3) Secours gratuit sans clé Pollinations (avec cooldown automatique 5 min si 402/429 pour ne jamais ralentir!)
    if time.time() >= _POLLINATIONS_COOLDOWN_UNTIL:
        try:
            body = json.dumps({
                "model": "openai",
                "temperature": 0.2,
                "messages": [
                    {"role": "system", "content": CINECHAT_SYSTEM_PROMPT},
                    {"role": "user", "content": raw_query},
                ],
            }).encode("utf-8")
            req = urllib.request.Request(
                "https://text.pollinations.ai/openai",
                data=body,
                headers={"Content-Type": "application/json", "User-Agent": "PirateFlix/6.5"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=7) as r:
                d = json.loads(r.read().decode("utf-8", errors="ignore"))
            txt = ((d.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
            parsed = _parse_json_reply(txt)
            if parsed:
                LLM_CACHE[ck] = (time.time(), parsed)
                return parsed
        except urllib.error.HTTPError as e:
            if e.code in (401, 402, 429):
                _POLLINATIONS_COOLDOWN_UNTIL = time.time() + 300
        except Exception:
            _POLLINATIONS_COOLDOWN_UNTIL = time.time() + 120
    return None


def _resolve_single_llm_entry(entry: dict, tmdb_key: str) -> dict | None:
    """Résout une entrée LLM (title_fr, original_title, year, media_type) vers un vrai ID IMDb/TMDB vérifié (zéro hallucination)."""
    title_fr = str(entry.get("title_fr") or entry.get("original_title") or "").strip()
    orig_title = str(entry.get("original_title") or title_fr).strip()
    if not title_fr and not orig_title:
        return None
    raw_mt = str(entry.get("media_type") or "movie").strip().lower()
    mtype = "series" if raw_mt in ("tv", "series", "show", "anime", "drama") else "movie"
    yr_raw = entry.get("year")
    target_y = int(yr_raw) if str(yr_raw or "").isdigit() else 0
    reason = str(entry.get("reason") or "").strip()
    conf = int(entry.get("confidence") or 85)
    rank = int(entry.get("rank") or 99)

    # 1) Vérifier d'abord dans notre coffre local instantané (0 ms)
    nt_orig, nt_fr = norm_title(orig_title), norm_title(title_fr)
    for v in THEMATIC_VAULT:
        if norm_title(v.get("name", "")) in (nt_orig, nt_fr) or norm_title(v.get("original_title", "")) in (nt_orig, nt_fr):
            if not target_y or abs(int(v.get("year") or 0) - target_y) <= 2:
                return {
                    "id": v["id"],
                    "type": v["type"],
                    "name": title_fr or v["name"],
                    "originalTitle": orig_title or v.get("original_title") or v["name"],
                    "releaseInfo": str(v["year"]),
                    "imdbRating": v.get("rating", ""),
                    "runtimeMinutes": v.get("runtime", 0),
                    "description": reason or v.get("pitch", ""),
                    "pitch": reason or v.get("pitch", ""),
                    "reason": reason,
                    "confidence": conf,
                    "rank": rank,
                    "poster": f"https://images.metahub.space/poster/medium/{v['id']}/img",
                    "background": f"https://images.metahub.space/background/medium/{v['id']}/img",
                    "source": "llm_verified_vault",
                }

    # 2) Résolution TMDB directe si clé présente
    if tmdb_key:
        ep = "tv" if mtype == "series" else "movie"
        q_try = orig_title or title_fr
        u = f"https://api.themoviedb.org/3/search/{ep}?api_key={urllib.parse.quote(tmdb_key)}&language=fr-FR&query={urllib.parse.quote(q_try)}"
        if target_y:
            u += f"&{'first_air_date_year' if ep == 'tv' else 'year'}={target_y}"
        d = _fetch_json(u, timeout=4.0)
        hits = (d.get("results") or []) if isinstance(d, dict) else []
        if hits:
            h = hits[0]
            tid = h.get("id")
            pp = h.get("poster_path") or ""
            bp = h.get("backdrop_path") or ""
            va = h.get("vote_average")
            return {
                "id": f"tmdb:{tid}",
                "type": mtype,
                "name": h.get("title") or h.get("name") or title_fr,
                "originalTitle": h.get("original_title") or h.get("original_name") or orig_title,
                "releaseInfo": str(h.get("release_date") or h.get("first_air_date") or target_y or "")[:4],
                "imdbRating": f"{float(va):.1f}" if va else "",
                "description": reason or (h.get("overview") or ""),
                "pitch": reason or (h.get("overview") or ""),
                "reason": reason,
                "confidence": conf,
                "rank": rank,
                "poster": f"https://image.tmdb.org/t/p/w500{pp}" if pp else "",
                "background": f"https://image.tmdb.org/t/p/w1280{bp}" if bp else "",
                "source": "llm_verified_tmdb",
            }

    # 3) Résolution Cinemeta (gratuit, sans clé -> vrai ID IMDb tt...)
    for q_try in list(dict.fromkeys([orig_title, title_fr])):
        if not q_try:
            continue
        d = _fetch_json(f"https://v3-cinemeta.strem.io/catalog/{mtype}/top/search={urllib.parse.quote(q_try)}.json", timeout=4.5)
        metas = (d.get("metas") or [])[:8] if isinstance(d, dict) else []
        best = None
        for m in metas:
            mid = str(m.get("id") or "")
            if not mid.startswith("tt"):
                continue
            rel = str(m.get("releaseInfo") or "")[:4]
            y_ok = (not target_y) or (rel.isdigit() and abs(int(rel) - target_y) <= 2)
            name_m = norm_title(m.get("name") or "")
            if y_ok and (name_m in (nt_orig, nt_fr) or best is None):
                best = m
                if name_m in (nt_orig, nt_fr):
                    break
        if best:
            mid = str(best["id"])
            return {
                "id": mid,
                "type": mtype,
                "name": title_fr or best.get("name") or orig_title,
                "originalTitle": orig_title or best.get("name") or title_fr,
                "releaseInfo": str(best.get("releaseInfo") or target_y or "")[:4],
                "imdbRating": str(best.get("imdbRating") or ""),
                "description": reason or str(best.get("description") or ""),
                "pitch": reason or str(best.get("description") or ""),
                "reason": reason,
                "confidence": conf,
                "rank": rank,
                "poster": best.get("poster") or f"https://images.metahub.space/poster/medium/{mid}/img",
                "background": best.get("background") or f"https://images.metahub.space/background/medium/{mid}/img",
                "source": "llm_verified_cinemeta",
            }
    return None


def _build_interpretation(raw_query: str, concepts: list[str], origin_lang: str, year_window: tuple, person_names: list[str], media_type: str, hybrid_both: bool) -> str:
    min_yr, max_yr, target_yr = year_window
    fmt = "Œuvres (films, séries ou animés)" if hybrid_both else ("Séries / Animés" if media_type == "series" else "Films")
    origin_lbl = {"ko": "coréens", "ja": "japonais", "fr": "français", "en": "anglo-saxons", "es": "espagnols", "it": "italiens"}.get(origin_lang, "")
    concept_lbls = {
        "boxe": "sur la boxe", "timetravel": "de voyage dans le temps", "voiture_temps": "avec une voiture temporelle",
        "jeux_survie": "autour de jeux de survie / jeux d'enfants", "shonen_cosmique": "de combats d'énergie / transformations",
        "anime": "d'animation / animé", "pdg": "avec un PDG / chaebol", "famille": "sur une histoire de famille",
        "yakuza": "sur les yakuzas", "mafia": "sur la mafia", "superhero": "de super-héros",
        "braquage": "de braquage", "horreur": "d'horreur", "espace": "dans l'espace",
        "enquete": "d'enquête policière", "prison": "d'évasion / prison", "comedie": "comiques",
    }
    c_txt = ", ".join(concept_lbls[c] for c in concepts if c in concept_lbls)[:90]
    parts = [fmt]
    if origin_lbl:
        parts.append(origin_lbl)
    if c_txt:
        parts.append(c_txt)
    if person_names:
        parts.append("avec " + " et ".join(p.title() for p in person_names))
    if target_yr:
        parts.append(f"vers {target_yr}")
    elif min_yr and max_yr:
        parts.append(f"des années {min_yr}–{max_yr}")
    if len(parts) <= 1:
        return f"Recherche cinéphile ciblée pour « {raw_query[:75]} »."
    return " ".join(parts) + "."


def _to_official_result_schema(items: list[dict]) -> list[dict]:
    out = []
    for idx, it in enumerate(items[:20], start=1):
        yr_s = str(it.get("releaseInfo") or it.get("year") or "")[:4]
        yr_i = int(yr_s) if yr_s.isdigit() else 0
        out.append({
            "rank": idx,
            "title_fr": it.get("name") or "",
            "original_title": it.get("originalTitle") or it.get("name") or "",
            "year": yr_i,
            "media_type": "tv" if it.get("type") == "series" else "movie",
            "confidence": int(it.get("confidence") or max(58, 99 - (idx - 1) * 3)),
            "reason": it.get("reason") or it.get("pitch") or "",
            "id": it.get("id") or "",
            "poster": it.get("poster") or "",
            "background": it.get("background") or "",
            "imdbRating": it.get("imdbRating") or "",
        })
    return out


def recommend_universal(payload: dict) -> dict:
    raw_query = str(payload.get("query") or "").strip()
    qf = fold(raw_query)

    # Détection fine du type demandé : respecter le format explicite, sinon inclure tous les formats pertinents !
    req_type = str(payload.get("type") or "").strip().lower()
    wants_movie_word = bool(re.search(r"\b(film|films|long[- ]metrage)\b", qf))
    wants_series_word = bool(re.search(r"\b(serie|series|mini[- ]serie|episodes?|saisons?|dramas?|dessins? animes?|animes?|shonen)\b", qf))
    mentions_kdrama = bool(re.search(r"\b(k[\s-]?dramas?|drama\w* coreen\w*)\b", qf))

    # « un film de kdrama » -> hybride films coréens + K-dramas ; si aucun format précisé -> tous les formats pertinents !
    hybrid_both = (wants_movie_word and mentions_kdrama) or (not wants_movie_word and not wants_series_word and req_type not in ("movie", "series"))
    if wants_series_word and not wants_movie_word:
        media_type = "series"
    elif wants_movie_word and not wants_series_word and not mentions_kdrama:
        media_type = "movie"
    elif req_type in ("movie", "series") and not (wants_movie_word and mentions_kdrama):
        media_type = req_type
    else:
        media_type = "series" if mentions_kdrama else "movie"

    tmdb_key = str(payload.get("tmdbKey") or "").strip()
    ai_api_key = str(payload.get("aiApiKey") or "").strip()
    excluded_ids = set(str(x) for x in (payload.get("excludedIds") or []))
    excluded_titles = set(norm_title(x) for x in (payload.get("excludedTitles") or []) if x)

    def _is_excl(it: dict) -> bool:
        iid = str(it.get("id") or "")
        nt = norm_title(it.get("name") or "")
        return (
            iid in excluded_ids
            or f"{it.get('type', media_type)}:{iid}" in excluded_ids
            or (nt and nt in excluded_titles)
        )

    # 0) MOTEUR LLM OFFICIEL PIRATEFLIX (Prompt système exact + résolution IMDb/TMDB parallèle vérifiée zéro hallucination)
    llm_raw = _call_llm_cinechat(raw_query, ai_api_key=ai_api_key) if len(raw_query) >= 4 else None
    if llm_raw and isinstance(llm_raw.get("results"), list):
        resolved_llm: list[dict] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as lex:
            futs = [lex.submit(_resolve_single_llm_entry, r, tmdb_key) for r in llm_raw["results"][:20] if isinstance(r, dict)]
            for fut in futs:
                try:
                    c = fut.result(timeout=6.0)
                    if c and not _is_excl(c):
                        resolved_llm.append(c)
                except Exception:
                    pass
        resolved_llm.sort(key=lambda x: (int(x.get("rank") or 99), -int(x.get("confidence") or 0)))
        seen_l, seen_nt_l, clean_llm = set(), set(), []
        for c in resolved_llm:
            cid, nt = str(c.get("id") or ""), norm_title(c.get("name") or "")
            if not cid or cid in seen_l or (nt and nt in seen_nt_l):
                continue
            seen_l.add(cid)
            if nt:
                seen_nt_l.add(nt)
            clean_llm.append(c)
            if len(clean_llm) >= 20:
                break
        if clean_llm:
            interp = str(llm_raw.get("interpretation") or f"Résultats CinéChat pour « {raw_query[:70]} ».").strip()
            return {
                "ok": True,
                "engine": "llm_official",
                "interpretation": interp,
                "results": _to_official_result_schema(clean_llm),
                "pick": clean_llm[0],
                "alternatives": clean_llm[1:20],
            }
    max_runtime = int(payload.get("maxRuntime") or 0) or None
    if not max_runtime:
        m_rt = re.search(r"(?:moins de|max(?:imum)?|sous)\s*(\d+)\s*h(?:\s*(\d{1,2}))?", qf)
        if m_rt:
            max_runtime = int(m_rt.group(1)) * 60 + (int(m_rt.group(2)) if m_rt.group(2) else 0)
        else:
            m_min = re.search(r"(?:moins de|max(?:imum)?)\s*(\d{2,3})\s*min", qf)
            if m_min:
                max_runtime = int(m_min.group(1))
    classic = bool(payload.get("classic")) or bool(re.search(r"\b(classique\w*|ancien\w*|vieux|culte\w*|retro)\b", qf))
    recent = bool(payload.get("recent")) or bool(re.search(r"\b(recent\w*|nouveau\w*|nouvell\w*|moderne\w*|202[0-7])\b", qf))
    wants_niche = bool(payload.get("niche")) or bool(re.search(r"\b(niche|meconnu\w*|confidentiel\w*|pepite\w*|cache\w*|obscur\w*)\b", qf))

    concepts = detect_concepts(qf)
    origin_lang, origin_en = detect_origin(qf)
    ref_title = extract_reference_title(raw_query)
    person_names = extract_person_names(raw_query)
    person_name = person_names[0] if person_names else ""
    year_window = extract_year_window(qf)
    min_yr, max_yr, target_yr = year_window
    is_memory_query = bool(
        re.search(r"\b(je me rappelle|je me souviens|un film ou|une serie ou|dans lequel|ou un|ou une|retrouver|retrouve)\b", qf)
        or person_names
        or target_yr is not None
        or min_yr is not None
    )
    free_terms = extract_free_terms(raw_query, exclude_persons=person_names)

    # Traduction FR -> EN des termes descriptifs pour la recherche universelle (0 clé, ~150 ms)
    en_from_rules: list[str] = []
    for tag, _, en_list in CONCEPT_RULES:
        if tag in concepts and tag != "kdrama":
            en_from_rules.extend(en_list[:2])
    translated_en = translate_fr_to_en(" ".join(free_terms)) if free_terms else ""
    en_free_tokens = [w for w in re.findall(r"[a-z]{3,}", fold(translated_en)) if w not in {"the", "and", "with", "about", "that", "from", "movie", "film", "series", "show", "story", "korean", "kdrama", "remember", "recall", "actor", "actress", "around", "years", "year", "into", "where", "who", "his", "her", "takes", "care"}]
    # Si requête souvenir/description précise, mettre les mots descriptifs libres EN AVANT des concepts génériques !
    all_en_terms = list(dict.fromkeys((en_free_tokens + en_from_rules) if is_memory_query else (en_from_rules + en_free_tokens)))

    def _year_bonus(yr_val: int, strong_theme: bool = False) -> float:
        """Priorité absolue au thème : une erreur de 5-10 ans sur la date ne doit JAMAIS éliminer le vrai thème !"""
        if not yr_val or (target_yr is None and min_yr is None):
            return 0.0
        if target_yr is not None and yr_val == target_yr:
            return 135.0
        if target_yr is not None and abs(yr_val - target_yr) == 1:
            return 100.0
        if min_yr is not None and max_yr is not None and min_yr <= yr_val <= max_yr:
            return 85.0
        if min_yr is not None and max_yr is not None and (min_yr - 6) <= yr_val <= (max_yr + 6):
            return 25.0 if strong_theme else -20.0
        if target_yr is not None and abs(yr_val - target_yr) <= 6:
            return 35.0 if strong_theme else 10.0
        return -25.0 if strong_theme else -95.0

    scored_candidates: list[tuple[float, dict]] = []

    # Identifier les mots descriptifs spécifiques NON couverts par les règles fixes (ex. « everest », « tatoue », « amnesique », « reves »)
    rule_patterns = [pat for _, pat, _ in CONCEPT_RULES] + [pat for _, pat, _ in ORIGIN_RULES]
    unmatched_fr = [w for w in free_terms if len(w) >= 4 and not any(re.search(p, w, re.I) for p in rule_patterns)]
    unmatched_en = [w for w in en_free_tokens if len(w) >= 4 and w not in set(w2 for r in en_from_rules for w2 in r.split())]
    unmatched_all = set(unmatched_fr) | set(unmatched_en)

    # 1) Évaluation multi-facettes du coffre encyclopédique (combinatoire stricte + acteurs + années + souvenirs)
    specific_req = [c for c in concepts if c in SPECIFIC_CONCEPTS]
    wants_anime = "anime" in concepts
    if (concepts or origin_lang or person_names or target_yr or unmatched_all) and not ref_title:
        for v in THEMATIC_VAULT:
            if _is_excl(v):
                continue
            v_themes = set(v.get("themes") or [])
            v_actors = fold(" ".join(v.get("actors") or []) + " " + str(v.get("director") or ""))
            v_blob = fold(f"{v.get('name', '')} {v.get('pitch', '')} {v_actors}")
            actor_hits = sum(1 for pn in person_names if pn in v_actors) if person_names else 0
            if person_names and actor_hits < len(person_names):
                continue  # Si l'utilisateur cite 1 ou 2 acteurs précis, exiger TOUS les acteurs demandés dans le coffre !

            origin_ok = (not origin_lang) or (v.get("lang") == origin_lang)
            # Pour les jeux de survie asiatiques (Squid Game -> Alice in Borderland / Liar Game), autoriser le Japon en complément juste après la Corée !
            allow_related_asia = (origin_lang == "ko" and "jeux_survie" in specific_req and "jeux_survie" in v_themes)
            if origin_lang in ("ko", "ja", "fr") and not origin_ok and not allow_related_asia:
                continue
            if wants_anime and "anime" not in v_themes:
                continue

            overlap_all = sum(1 for c in concepts if c in v_themes)
            overlap_spec = sum(1 for c in specific_req if c in v_themes)
            unmatched_hits = sum(1 for w in unmatched_all if w in v_blob)
            yr_b = _year_bonus(int(v.get("year") or 0), strong_theme=(overlap_spec > 0 or unmatched_hits > 0))

            if not person_names:
                if specific_req and overlap_spec == 0:
                    continue  # Règle anti-remplissage stricte : si un thème concret (boxe, jeux_survie, timetravel...) est demandé, exiger un vrai match !
                if not specific_req and overlap_all == 0 and unmatched_hits == 0 and not (origin_lang and origin_ok):
                    continue

            sc = 75.0 + actor_hits * 190.0 + overlap_spec * 95.0 + overlap_all * 35.0 + unmatched_hits * 115.0 + yr_b
            if specific_req and overlap_spec == len(specific_req):
                sc += 120.0
            if origin_lang and origin_ok:
                sc += 65.0
            elif not origin_lang and ("kdrama" in v_themes or v.get("lang") in ("ko", "zh")) and "jeux_survie" not in v_themes:
                # Zéro biais asiatique non sollicité (sauf thèmes mondiaux comme Squid Game si jeux de survie demandés)
                sc -= 70.0
            if unmatched_all and unmatched_hits == 0 and actor_hits == 0 and overlap_spec == 0:
                sc -= 85.0

            if hybrid_both:
                if wants_movie_word and v["type"] == "movie" and overlap_spec >= len(specific_req):
                    sc += 28.0
                elif v["type"] == "series" and mentions_kdrama and overlap_spec >= len(specific_req):
                    sc += 24.0
            else:
                sc += 45.0 if v["type"] == media_type else -35.0

            if max_runtime and v.get("runtime", 0) > 0:
                sc += 20.0 if v["runtime"] <= max_runtime else -40.0
            if classic and v.get("year", 2020) <= 2002:
                sc += 18.0
            if recent and v.get("year", 1990) >= 2016:
                sc += 14.0
            try:
                sc += float(v.get("rating") or 7.0) * 2.5
            except Exception:
                pass
            sc += random.uniform(0, 3.0)

            scored_candidates.append((sc, {
                "id": v["id"],
                "type": v["type"],
                "name": v["name"],
                "originalTitle": v.get("original_title") or v["name"],
                "releaseInfo": str(v["year"]),
                "imdbRating": v["rating"],
                "runtimeMinutes": v["runtime"],
                "lang": v.get("lang", ""),
                "description": v["pitch"],
                "pitch": v["pitch"],
                "reason": v["pitch"].split(".")[0].strip() + ".",
                "director": v["director"],
                "poster": f"https://images.metahub.space/poster/medium/{v['id']}/img",
                "background": f"https://images.metahub.space/background/medium/{v['id']}/img",
                "source": "vault",
                "themeVerified": True,
            }))

    # 2) Recherche universelle multi-sources en parallèle (TMDB + Wikipedia EN/FR + Wikidata + Cinemeta)
    strong_vault_count = sum(1 for sc, _ in scored_candidates if sc >= 210.0)
    if strong_vault_count < 12 or ref_title or person_names or is_memory_query or len(unmatched_all) >= 1:
        live_pool: list[dict] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
            f_tmdb = ex.submit(
                search_tmdb_multifacet,
                all_en_terms,
                media_type,
                hybrid_both,
                origin_lang,
                concepts,
                tmdb_key,
                ref_title,
                person_names,
                free_terms,
                year_window,
                max_runtime,
                classic,
                recent,
            )
            f_wiki = ex.submit(
                search_bilingual_wikipedia,
                all_en_terms,
                free_terms,
                origin_en,
                media_type,
                hybrid_both,
                person_names,
                year_window,
            )
            # Ne jamais chercher un nom d'acteur sur Cinemeta (Cinemeta ne cherche que les TITRES -> renvoie des documentaires hommages !)
            cm_q = ref_title or ("" if person_names else (" ".join(free_terms[:3]) if free_terms else ""))
            f_cm = ex.submit(search_cinemeta_topic, cm_q, media_type) if cm_q else None

            for fut in (f_tmdb, f_wiki, f_cm):
                if fut is None:
                    continue
                try:
                    live_pool.extend(fut.result(timeout=7.0))
                except Exception:
                    pass

        # Re-ranking + AUTO-VÉRIFICATION STRICTE ANTI-REMPLISSAGE :
        # Tout candidat live sans lien réel avec le thème principal demandé est SUPPRIMÉ (jamais de hors-sujet pour gonfler la liste !)
        spec_patterns_req = [
            (tag, pat, en_l) for tag, pat, en_l in CONCEPT_RULES if tag in specific_req
        ]
        check_words = set(free_terms) | set(all_en_terms)
        for it in live_pool:
            if _is_excl(it):
                continue
            nm_low = fold(it.get("name") or "")
            if re.search(r"\b(untitled|mtv movie awards|tribute|salutes|in his own words|in her own words|biography|making of)\b", nm_low):
                continue
            blob = fold(f"{it.get('name', '')} {it.get('description', '')} {' '.join(it.get('genres') or [])}")

            # Auto-vérification stricte : si un thème concret (boxe, voyage temporel, jeux survie, shonen cosmique...) est demandé,
            # exiger un vrai lien thématique dans le titre ou le résumé (ou un hit TMDB AND / multi-acteur) !
            theme_live_hits = 0
            for _, pat, en_l in spec_patterns_req:
                if re.search(pat, blob, re.I) or any(ew in blob for ew in en_l if len(ew) >= 3):
                    theme_live_hits += 1
            unmatched_hits = sum(1 for w in unmatched_all if w in blob)
            if specific_req and not person_names and not ref_title:
                if theme_live_hits == 0 and unmatched_hits == 0 and not it.get("tmdbAndHit"):
                    continue  # SUPPRIMÉ par la règle anti-remplissage (zéro hors-sujet !)

            sc = 65.0 + theme_live_hits * 85.0
            if it.get("multiActorHit"):
                sc += 240.0
            elif it.get("personHit"):
                sc += 110.0
            if it.get("tmdbAndHit"):
                sc += 65.0
            if person_names:
                for pn in person_names:
                    parts_p = [w for w in pn.split() if len(w) >= 3]
                    if pn in blob:
                        sc += 145.0
                    elif parts_p and all(w in blob for w in parts_p):
                        sc += 110.0
            yr_str = str(it.get("releaseInfo") or "")[:4]
            if yr_str.isdigit():
                sc += _year_bonus(int(yr_str), strong_theme=(theme_live_hits > 0 or unmatched_hits > 0))
            if origin_lang:
                if it.get("lang") == origin_lang:
                    sc += 55.0
                elif origin_lang == "ko" and re.search(r"coree|corée|seoul|séoul|korean|chaebol", blob):
                    sc += 45.0
                elif it.get("lang") and it.get("lang") != origin_lang:
                    sc -= 60.0
            sc += unmatched_hits * 95.0
            word_hits = sum(1 for w in check_words if len(w) >= 3 and w in blob)
            sc += min(word_hits, 6) * 26.0
            if not hybrid_both:
                sc += 35.0 if it.get("type") == media_type else -40.0
            try:
                r_val = float(it.get("imdbRating") or 0)
                if r_val >= 7.0:
                    sc += 18.0
                elif r_val >= 6.0:
                    sc += 8.0
            except Exception:
                pass
            if it.get("source") in ("wiki_en", "wiki_fr"):
                wr = int(it.get("wikiRank", 6))
                sc += (40.0 if it.get("wikiPlotQuery") else 12.0) + max(0.0, 60.0 - wr * 12.0)
                sl = int(it.get("sitelinksCount") or 0)
                has_fr_w = bool(it.get("hasFrWiki"))
                if not wants_niche:
                    if sl >= 55:
                        sc += 70.0
                    elif sl >= 30:
                        sc += 45.0
                    elif sl >= 15:
                        sc += 20.0
                    elif sl < 8 and not has_fr_w:
                        sc -= 115.0
                if has_fr_w:
                    sc += 20.0
            if not origin_lang:
                if it.get("isNonLatinTitle"):
                    sc -= 160.0
                elif it.get("lang") in ("ko", "zh", "ja", "hi") and int(it.get("sitelinksCount") or 0) < 45 and "jeux_survie" not in specific_req and "shonen_cosmique" not in specific_req:
                    sc -= 115.0
            scored_candidates.append((sc, it))

    # Tri par score décroissant + déduplication stricte + seuil anti-remplissage (12 à 20 max, jamais de hors-sujet !)
    scored_candidates.sort(key=lambda x: x[0], reverse=True)
    top_sc = scored_candidates[0][0] if scored_candidates else 0.0
    min_keep_sc = max(70.0, top_sc * 0.42)
    seen_ids, seen_nt, unique = set(), set(), []
    for sc_val, c in scored_candidates:
        if len(unique) >= 6 and sc_val < min_keep_sc:
            break  # Règle anti-remplissage : on s'arrête aux vrais résultats pertinents !
        cid = str(c.get("id") or "")
        nt = norm_title(c.get("name") or "")
        if not cid or cid in seen_ids or (nt and nt in seen_nt):
            continue
        seen_ids.add(cid)
        if nt:
            seen_nt.add(nt)
        conf_est = int(min(99, max(58, round(58 + 41 * (sc_val / max(top_sc, 1.0))))))
        c["confidence"] = conf_est
        unique.append(c)
        if len(unique) >= 20:
            break
    # Traduction FR en parallèle uniquement pour le top 6 en anglais (rapide < 0.9s, 0 anglais parlé à l'écran !)
    to_tr = [c for c in unique[:6] if not c.get("pitch") and c.get("description") and _looks_english(c["description"])]
    if to_tr:
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as tr_ex:
            fmap = {tr_ex.submit(translate_en_to_fr, c["description"]): c for c in to_tr}
            for fut, cand in fmap.items():
                try:
                    fr_d = fut.result(timeout=2.5)
                    if fr_d:
                        cand["description"] = fr_d
                except Exception:
                    pass
    for c in unique:
        c["pitch"] = build_natural_pitch(c, raw_query, ref_title=ref_title, person_name=person_name, concepts=concepts)
        if not c.get("reason"):
            c["reason"] = c["pitch"].split(".")[0].strip() + "."

    interp = _build_interpretation(raw_query, concepts, origin_lang, year_window, person_names, media_type, hybrid_both)
    return {
        "ok": len(unique) > 0,
        "engine": "semantic_encyclopedic_verified",
        "interpretation": interp,
        "results": _to_official_result_schema(unique),
        "detectedThemes": concepts,
        "originLang": origin_lang,
        "hybrid": hybrid_both,
        "translatedEn": translated_en,
        "topic": " ".join(free_terms),
        "referenceTitle": ref_title,
        "personName": person_name,
        "personNames": person_names,
        "yearWindow": {"min": min_yr, "max": max_yr, "target": target_yr} if (target_yr or min_yr) else None,
        "pick": unique[0] if unique else None,
        "alternatives": unique[1:20],
    }
