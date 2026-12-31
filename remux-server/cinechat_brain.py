"""
Cerveau IA CinéChat Universel (v5.5.0) — Niveau ChatGPT/Claude pour films & séries en français.
Comprend N'IMPORTE QUELLE demande libre :
- 30+ thèmes cinéphiles complets (yakuza, mafia/mafieux, super-héros, braquage, samouraï,
  voyage dans le temps, prison, espace, zombies/post-apo, espionnage, boxe/arts martiaux,
  sous-marin/requin/pirates, serial killer/enquête, vampires/exorcisme, cuisine/chef,
  échecs/génie/hacker, cyberpunk/IA, médiéval/vikings, twist/psychologique, cartel/narcos,
  dinosaures/kaiju, médical/justice/politique, feel-good/amitié, comédie française culte...)
- « comme [Titre] » / « dans le style de [Titre] » (recherche + recommandations TMDB/Cinemeta)
- « avec [Acteur] » / « de [Réalisateur] » (filmographie TMDB/Wikidata)
- N'importe quel sujet libre (ex. « escalade », « formule 1 », « cirque », « boulanger ») via
  TMDB Keywords + Wikipedia FR + Wikidata P345 (IMDb ID) + Cinemeta Search avec cache 6h.
Ne renvoie JAMAIS un titre hors-sujet (fini « yakuza -> Le Seigneur des Anneaux »).
"""

import concurrent.futures
import json
import random
import re
import time
import unicodedata
import urllib.parse
import urllib.request

WIKI_CACHE: dict[str, tuple[float, list[dict]]] = {}


def fold(text: str) -> str:
    n = unicodedata.normalize("NFD", str(text or ""))
    n = "".join(c for c in n if unicodedata.category(c) != "Mn")
    return re.sub(r"\s+", " ", n.lower()).strip()


def norm_title(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", fold(text))


def _fetch_json(url: str, timeout: float = 5.5) -> dict:
    try:
        req = urllib.request.Request(
            url,
            headers={"User-Agent": "PirateFlix/5.5 (cinechat@pinceflix.app)", "Accept": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8", errors="ignore"))
    except Exception:
        return {}


# Encyclopédie cinéphile thématique (vrais IDs IMDb + pitchs naturels sans spoiler)
THEMATIC_VAULT: list[dict] = [
    # === YAKUZA ===
    {"id": "tt0108188", "type": "movie", "name": "Sonatine, mélodie mortelle", "year": 1993, "runtime": 94, "rating": "7.5", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "japon"], "director": "Takeshi Kitano", "pitch": "Un chef yakuza blasé est envoyé à Okinawa pour arbitrer une guerre de clans et réalise qu'on l'a piégé. Takeshi Kitano transforme le film de gangsters japonais en un chef-d'œuvre hypnotique, mélancolique et fulgurant."},
    {"id": "tt1462667", "type": "movie", "name": "Outrage", "year": 2010, "runtime": 109, "rating": "6.8", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "japon"], "director": "Takeshi Kitano", "pitch": "Au cœur d'un syndicat yakuza de Tokyo, chaque trahison déclenche une escalade impitoyable pour le pouvoir. Sec, tendu et d'une efficacité redoutable, le pur polar yakuza moderne."},
    {"id": "tt0119250", "type": "movie", "name": "Hana-bi", "year": 1997, "runtime": 103, "rating": "7.7", "lang": "ja", "themes": ["yakuza", "crime", "drame", "japon"], "director": "Takeshi Kitano", "pitch": "Lion d'or à Venise : un ancien inspecteur traqué par les yakuzas tente d'offrir un dernier voyage à sa femme malade. Poésie silencieuse et éclats de violence inoubliables."},
    {"id": "tt0073918", "type": "movie", "name": "The Yakuza", "year": 1974, "runtime": 112, "rating": "7.2", "lang": "en", "themes": ["yakuza", "mafia", "crime", "classique"], "director": "Sydney Pollack", "pitch": "Robert Mitchum retourne au Japon pour sauver la fille d'un ami kidnappée par la pègre locale, aidé par un ancien yakuza lié par une dette d'honneur. Un polar crépusculaire écrit par Paul Schrader."},
    {"id": "tt0070246", "type": "movie", "name": "Combat sans code d'honneur", "year": 1973, "runtime": 99, "rating": "7.6", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "classique"], "director": "Kinji Fukasaku", "pitch": "Considéré comme le « Parrain » japonais : dans le chaos d'Hiroshima d'après-guerre, la montée sanglante des clans yakuzas filmée caméra à l'épaule avec une énergie électrique."},
    {"id": "tt0222851", "type": "movie", "name": "Aniki, mon frère", "year": 2000, "runtime": 114, "rating": "7.1", "lang": "ja", "themes": ["yakuza", "mafia", "crime", "action"], "director": "Takeshi Kitano", "pitch": "Exilé à Los Angeles après la chute de son clan, un lieutenant yakuza bâtit un nouvel empire criminel à sa façon. Chocs de cultures, loyauté absolue et mise en scène tranchante."},
    {"id": "tt10228168", "type": "movie", "name": "First Love, le dernier yakuza", "year": 2019, "runtime": 108, "rating": "6.8", "lang": "ja", "themes": ["yakuza", "action", "comedie", "crime"], "director": "Takashi Miike", "pitch": "Une nuit folle à Tokyo où un boxeur, une jeune fille en fuite, un flic ripou et deux clans yakuzas se télescopent. Un concentré de rythme, d'humour noir et d'action signé Takashi Miike."},
    {"id": "tt2011311", "type": "movie", "name": "The Outsider", "year": 2018, "runtime": 120, "rating": "6.3", "lang": "en", "themes": ["yakuza", "mafia", "crime"], "director": "Martin Zandvliet", "pitch": "Dans l'Osaka de 1954, un ancien soldat américain (Jared Leto) gagne la confiance d'une famille yakuza et gravit les échelons entre rituels ancestraux et guerre des rues."},
    {"id": "tt0096933", "type": "movie", "name": "Black Rain", "year": 1989, "runtime": 125, "rating": "6.7", "lang": "en", "themes": ["yakuza", "action", "crime", "classique"], "director": "Ridley Scott", "pitch": "Deux flics new-yorkais escortent un tueur yakuza jusqu'à Osaka et se retrouvent plongés dans les nuits néon de la pègre japonaise. Visuellement somptueux et nerveux."},
    {"id": "tt2887954", "type": "series", "name": "Tokyo Vice", "year": 2022, "runtime": 58, "rating": "8.1", "lang": "en", "themes": ["yakuza", "mafia", "crime", "enquete"], "director": "Michael Mann", "pitch": "Dans le Tokyo électrique des années 90, un jeune journaliste américain infiltre les coulisses des clans yakuzas avec l'aide d'un inspecteur désabusé. Immersion bluffante produite par Michael Mann."},
    {"id": "tt8001106", "type": "series", "name": "Giri/Haji", "year": 2019, "runtime": 58, "rating": "7.9", "lang": "en", "themes": ["yakuza", "crime", "enquete", "thriller"], "director": "Julian Farino", "pitch": "Un inspecteur de Tokyo part à Londres retrouver son frère disparu accusé d'avoir assassiné le neveu d'un parrain yakuza. Une mini-série stylisée, haletante et pleine d'humanité."},

    # === MAFIA / MAFIEUX / GANGSTERS ===
    {"id": "tt0099685", "type": "movie", "name": "Les Affranchis", "year": 1990, "runtime": 145, "rating": "8.7", "lang": "en", "themes": ["mafia", "crime", "classique"], "director": "Martin Scorsese", "pitch": "L'ascension euphorique puis la chute paranoïaque d'Henry Hill au sein de la mafia new-yorkaise. Un rythme vertigineux, une bande-son légendaire et un trio De Niro / Pesci / Liotta incandescent."},
    {"id": "tt0068646", "type": "movie", "name": "Le Parrain", "year": 1972, "runtime": 175, "rating": "9.2", "lang": "en", "themes": ["mafia", "crime", "classique", "drame"], "director": "Francis Ford Coppola", "pitch": "La tragédie shakespearienne de la famille Corleone, où le plus jeune fils bascule malgré lui dans l'empire mafieux. Le sommet absolu du film de gangsters."},
    {"id": "tt0112641", "type": "movie", "name": "Casino", "year": 1995, "runtime": 178, "rating": "8.2", "lang": "en", "themes": ["mafia", "crime", "classique"], "director": "Martin Scorsese", "pitch": "Les coulisses dorées et impitoyables du Las Vegas des années 70 contrôlé par la mafia, avec Robert De Niro, Sharon Stone et Joe Pesci au sommet de leur art."},
    {"id": "tt0119008", "type": "movie", "name": "Donnie Brasco", "year": 1997, "runtime": 127, "rating": "7.7", "lang": "en", "themes": ["mafia", "crime", "infiltration"], "director": "Mike Newell", "pitch": "Un agent du FBI (Johnny Depp) infiltre la mafia new-yorkaise sous l'aile d'un vieux soldat fatigué (Al Pacino), jusqu'à risquer de perdre son âme. Tendu, humain et tiré d'une histoire vraie."},
    {"id": "tt0086250", "type": "movie", "name": "Scarface", "year": 1983, "runtime": 170, "rating": "8.3", "lang": "en", "themes": ["mafia", "cartel", "crime", "classique"], "director": "Brian De Palma", "pitch": "De réfugié cubain à baron tout-puissant de Miami : la fresque opératique et brûlante de Tony Montana, portée par un Al Pacino monumental."},
    {"id": "tt0929425", "type": "movie", "name": "Gomorra", "year": 2008, "runtime": 137, "rating": "7.0", "lang": "it", "themes": ["mafia", "crime", "drame"], "director": "Matteo Garrone", "pitch": "Plongée sans fard ni romantisme dans le quotidien de la Camorra napolitaine à travers cinq destins croisés. Un choc réaliste couronné à Cannes."},
    {"id": "tt1235166", "type": "movie", "name": "Un prophète", "year": 2009, "runtime": 155, "rating": "7.8", "lang": "fr", "themes": ["mafia", "prison", "crime", "drame"], "director": "Jacques Audiard", "pitch": "Un jeune détenu illettré entre en prison seul et apprend les règles du pouvoir auprès du parrain corse. Un chef-d'œuvre du polar français, magistral de bout en bout."},
    {"id": "tt0141842", "type": "series", "name": "Les Soprano", "year": 1999, "runtime": 55, "rating": "9.2", "lang": "en", "themes": ["mafia", "crime", "drame", "classique"], "director": "David Chase", "pitch": "Un parrain du New Jersey jongle entre guerre des clans, crises familiales et séances chez sa psychiatre. La série qui a inventé l'âge d'or de la télévision moderne."},
    {"id": "tt2049116", "type": "series", "name": "Gomorra", "year": 2014, "runtime": 52, "rating": "8.6", "lang": "it", "themes": ["mafia", "crime", "thriller"], "director": "Stefano Sollima", "pitch": "Guerre fratricide pour le contrôle de Naples entre les clans de la Camorra : tendue, réaliste, portée par une bande originale électrisante."},
    {"id": "tt2442560", "type": "series", "name": "Peaky Blinders", "year": 2013, "runtime": 58, "rating": "8.7", "lang": "en", "themes": ["mafia", "crime", "histoire", "drame"], "director": "Steven Knight", "pitch": "Dans le Birmingham d'après-guerre, Tommy Shelby dirige un gang familial ambitieux avec sang-froid et élégance. Mise en scène rock et charisme magnétique de Cillian Murphy."},

    # === SUPER-HÉROS ===
    {"id": "tt0468569", "type": "movie", "name": "The Dark Knight : Le Chevalier noir", "year": 2008, "runtime": 152, "rating": "9.0", "lang": "en", "themes": ["superhero", "action", "crime", "thriller"], "director": "Christopher Nolan", "pitch": "Plus qu'un film de super-héros, un grand polar urbain fiévreux où Batman affronte le chaos incarné par le Joker d'Heath Ledger."},
    {"id": "tt4633694", "type": "movie", "name": "Spider-Man : New Generation", "year": 2018, "runtime": 117, "rating": "8.4", "lang": "en", "themes": ["superhero", "animation", "action"], "director": "Bob Persichetti", "pitch": "Miles Morales découvre qu'il n'est pas le seul Spider-Man dans le multivers. Une claque visuelle et musicale récompensée par l'Oscar du meilleur film d'animation."},
    {"id": "tt3315342", "type": "movie", "name": "Logan", "year": 2017, "runtime": 137, "rating": "8.1", "lang": "en", "themes": ["superhero", "action", "western", "drame"], "director": "James Mangold", "pitch": "Un Wolverine vieillissant et crépusculaire traverse le désert pour protéger une jeune mutante. Un road-movie sombre, brutal et profondément émouvant."},
    {"id": "tt0409459", "type": "movie", "name": "Watchmen : Les Gardiens", "year": 2009, "runtime": 162, "rating": "7.6", "lang": "en", "themes": ["superhero", "mystere", "thriller", "scifi"], "director": "Zack Snyder", "pitch": "Dans une Amérique alternative de 1985 au bord de la guerre nucléaire, d'anciens justiciers masqués enquêtent sur le meurtre d'un des leurs. Sombre, adulte et vertigineux."},
    {"id": "tt0217869", "type": "movie", "name": "Incassable", "year": 2000, "runtime": 106, "rating": "7.3", "lang": "en", "themes": ["superhero", "thriller", "mystere"], "director": "M. Night Shyamalan", "pitch": "Seul survivant indemne d'un accident ferroviaire, un vigile ordinaire (Bruce Willis) est approché par un collectionneur de comics convaincu qu'il possède des pouvoirs. Une origin story réaliste et fascinante."},
    {"id": "tt1877830", "type": "movie", "name": "The Batman", "year": 2022, "runtime": 176, "rating": "7.8", "lang": "en", "themes": ["superhero", "enquete", "crime", "thriller"], "director": "Matt Reeves", "pitch": "Un Batman détective plongé dans une Gotham pluvieuse et corrompue sur les traces d'un tueur à énigmes. Ambiance polar noir à la Seven."},
    {"id": "tt1250777", "type": "movie", "name": "Kick-Ass", "year": 2010, "runtime": 117, "rating": "7.6", "lang": "en", "themes": ["superhero", "action", "comedie"], "director": "Matthew Vaughn", "pitch": "Un ado sans aucun pouvoir décide d'enfiler un costume de super-héros dans la vraie vie et tombe sur de vrais justiciers surentraînés. Jouissif, rythmé et irrévérencieux."},
    {"id": "tt1190634", "type": "series", "name": "The Boys", "year": 2019, "runtime": 60, "rating": "8.7", "lang": "en", "themes": ["superhero", "action", "thriller", "comedie"], "director": "Eric Kripke", "pitch": "Et si les super-héros étaient des célébrités corrompues contrôlées par une multinationale ? Une bande de rebelles sans pouvoirs décide de les faire tomber. Satirique, explosif et imprévisible."},
    {"id": "tt6741278", "type": "series", "name": "Invincible", "year": 2021, "runtime": 48, "rating": "8.7", "lang": "en", "themes": ["superhero", "animation", "action", "scifi"], "director": "Robert Kirkman", "pitch": "Le fils du plus grand super-héros de la Terre développe enfin ses pouvoirs à 17 ans… mais découvre que l'héritage de son père cache un secret vertigineux."},
    {"id": "tt3322312", "type": "series", "name": "Daredevil", "year": 2015, "runtime": 54, "rating": "8.6", "lang": "en", "themes": ["superhero", "action", "crime", "drame"], "director": "Drew Goddard", "pitch": "Avocat aveugle le jour, justicier implacable la nuit dans les rues sombres de Hell's Kitchen : combats chorégraphiés en plan-séquence et duel psychologique mémorable."},

    # === BRAQUAGE / CASSE ===
    {"id": "tt0113277", "type": "movie", "name": "Heat", "year": 1995, "runtime": 170, "rating": "8.3", "lang": "en", "themes": ["braquage", "crime", "action", "thriller"], "director": "Michael Mann", "pitch": "Le face-à-face mythique entre un braqueur perfectionniste (Robert De Niro) et un flic obsessionnel (Al Pacino) dans les rues de Los Angeles. La référence absolue du film de casse."},
    {"id": "tt0454848", "type": "movie", "name": "Inside Man : L'Homme de l'intérieur", "year": 2006, "runtime": 129, "rating": "7.6", "lang": "en", "themes": ["braquage", "thriller", "crime"], "director": "Spike Lee", "pitch": "Un braquage de banque à Manhattan orchestré au millimètre tourne au duel d'échecs entre un négociateur malin (Denzel Washington) et un cerveau insaisissable (Clive Owen)."},
    {"id": "tt0840361", "type": "movie", "name": "The Town", "year": 2010, "runtime": 125, "rating": "7.5", "lang": "en", "themes": ["braquage", "crime", "action", "thriller"], "director": "Ben Affleck", "pitch": "À Boston, un braqueur chevronné tombe amoureux de l'otage de son dernier casse pendant que le FBI resserre l'étau. Nerveux, réaliste et sans temps mort."},
    {"id": "tt3890160", "type": "movie", "name": "Baby Driver", "year": 2017, "runtime": 113, "rating": "7.5", "lang": "en", "themes": ["braquage", "action", "musique", "crime"], "director": "Edgar Wright", "pitch": "Un jeune pilote prodige enchaîne les fuites de braquages calées à la note près sur sa playlist. Un pur shoot d'adrénaline et de cinéma."},
    {"id": "tt0240772", "type": "movie", "name": "Ocean's Eleven", "year": 2001, "runtime": 116, "rating": "7.7", "lang": "en", "themes": ["braquage", "comedie", "crime"], "director": "Steven Soderbergh", "pitch": "Onze arnaqueurs de haut vol s'associent pour vider simultanément les coffres de trois casinos de Las Vegas. Élégant, drôle et redoutablement malin."},

    # === SAMOURAÏ / JAPON FÉODAL ===
    {"id": "tt0047478", "type": "movie", "name": "Les Sept Samouraïs", "year": 1954, "runtime": 207, "rating": "8.6", "lang": "ja", "themes": ["samourai", "action", "aventure", "classique"], "director": "Akira Kurosawa", "pitch": "Un village de paysans engage sept samouraïs sans maître pour les défendre contre des pillards. Le monument qui a inventé le film d'équipe moderne."},
    {"id": "tt0056058", "type": "movie", "name": "Harakiri", "year": 1962, "runtime": 133, "rating": "8.6", "lang": "ja", "themes": ["samourai", "drame", "classique"], "director": "Masaki Kobayashi", "pitch": "Un rônin ruiné demande à accomplir le seppuku dans la cour d'un clan puissant et dévoile peu à peu une vérité implacable. Une leçon de mise en scène et de tension pure."},
    {"id": "tt1436045", "type": "movie", "name": "13 Assassins", "year": 2010, "runtime": 141, "rating": "7.5", "lang": "ja", "themes": ["samourai", "action", "aventure"], "director": "Takashi Miike", "pitch": "Treize samouraïs acceptent une mission suicide pour arrêter un seigneur tyrannique dans une embuscade dantesque. Épique, intense et spectaculaire."},
    {"id": "tt2788316", "type": "series", "name": "Shōgun", "year": 2024, "runtime": 60, "rating": "8.6", "lang": "ja", "themes": ["samourai", "histoire", "drame", "aventure"], "director": "Rachel Kondo", "pitch": "Dans le Japon féodal de 1600, un navigateur anglais échoue au cœur d'une lutte politique mortelle entre seigneurs de guerre. Somptueux, stratégique et primé aux Emmys."},
    {"id": "tt13309742", "type": "series", "name": "Blue Eye Samurai", "year": 2023, "runtime": 48, "rating": "8.7", "lang": "en", "themes": ["samourai", "animation", "action", "aventure"], "director": "Amber Noizumi", "pitch": "Dans le Japon de l'ère Edo, une guerrière métisse solitaire traque ceux qui ont fait d'elle une paria. Une série animée d'une beauté visuelle et d'une intensité rares."},

    # === VOYAGE DANS LE TEMPS ===
    {"id": "tt0114746", "type": "movie", "name": "L'Armée des douze singes", "year": 1995, "runtime": 129, "rating": "8.0", "lang": "en", "themes": ["timetravel", "scifi", "thriller", "mystere"], "director": "Terry Gilliam", "pitch": "Envoyé dans le passé pour empêcher un virus de décimer l'humanité, un prisonnier (Bruce Willis) perd peu à peu ses repères entre raison et folie."},
    {"id": "tt1631867", "type": "movie", "name": "Edge of Tomorrow", "year": 2014, "runtime": 113, "rating": "7.9", "lang": "en", "themes": ["timetravel", "scifi", "action"], "director": "Doug Liman", "pitch": "Coincé dans une boucle temporelle au milieu d'une bataille contre des extraterrestres, un officier sans expérience (Tom Cruise) revit la même journée jusqu'à devenir imbattable."},
    {"id": "tt2397535", "type": "movie", "name": "Prédestination", "year": 2014, "runtime": 97, "rating": "7.4", "lang": "en", "themes": ["timetravel", "scifi", "thriller", "twist"], "director": "Michael Spierig", "pitch": "Un agent temporel effectue son ultime mission pour neutraliser un criminel insaisissable. En 1h37, l'un des casse-têtes temporels les plus malins jamais tournés."},
    {"id": "tt1276104", "type": "movie", "name": "Looper", "year": 2012, "runtime": 119, "rating": "7.4", "lang": "en", "themes": ["timetravel", "scifi", "action", "thriller"], "director": "Rian Johnson", "pitch": "En 2044, des tueurs à gages éliminent des cibles renvoyées du futur… jusqu'au jour où Joe se retrouve face à sa propre version âgée (Bruce Willis)."},
    {"id": "tt5753856", "type": "series", "name": "Dark", "year": 2017, "runtime": 55, "rating": "8.7", "lang": "de", "themes": ["timetravel", "scifi", "mystere", "thriller"], "director": "Baran bo Odar", "pitch": "Dans une petite ville allemande, une disparition déclenche un labyrinthe temporel reliant quatre familles sur plusieurs époques. Une écriture d'une précision horlogère."},

    # === PRISON / ÉVASION ===
    {"id": "tt0111161", "type": "movie", "name": "Les Évadés", "year": 1994, "runtime": 142, "rating": "9.3", "lang": "en", "themes": ["prison", "drame", "classique"], "director": "Frank Darabont", "pitch": "Condamné à tort à perpétuité, un banquier noue une amitié indéfectible derrière les barreaux et prépare patiemment sa liberté. Lumineux, poignant et intemporel."},
    {"id": "tt0054407", "type": "movie", "name": "Le Trou", "year": 1960, "runtime": 131, "rating": "8.5", "lang": "fr", "themes": ["prison", "thriller", "classique"], "director": "Jacques Becker", "pitch": "Cinq détenus de la prison de la Santé creusent un tunnel nuit après nuit avec des moyens de fortune. Un sommet de suspense pur du cinéma français."},
    {"id": "tt0455275", "type": "series", "name": "Prison Break", "year": 2005, "runtime": 44, "rating": "8.3", "lang": "en", "themes": ["prison", "thriller", "action"], "director": "Paul Scheuring", "pitch": "Un ingénieur brillant se fait volontairement incarcérer avec les plans de la prison tatoués sur le corps pour faire évader son frère condamné à mort."},

    # === SOUS-MARIN / MER / REQUIN / PIRATES ===
    {"id": "tt7458762", "type": "movie", "name": "Le Chant du loup", "year": 2019, "runtime": 115, "rating": "6.9", "lang": "fr", "themes": ["sousmarin", "thriller", "guerre", "action"], "director": "Antonin Baudry", "pitch": "Un analyste acoustique à l'oreille d'or embarqué à bord d'un sous-marin nucléaire français doit identifier un son inconnu alors que le monde frôle la crise. Suspense électrique en 1h55."},
    {"id": "tt0099810", "type": "movie", "name": "À la poursuite d'Octobre rouge", "year": 1990, "runtime": 135, "rating": "7.5", "lang": "en", "themes": ["sousmarin", "thriller", "espionnage", "classique"], "director": "John McTiernan", "pitch": "Le commandant du sous-marin soviétique le plus furtif jamais construit (Sean Connery) met le cap sur les États-Unis. Un jeu du chat et de la souris haletant."},
    {"id": "tt0082096", "type": "movie", "name": "Das Boot", "year": 1981, "runtime": 149, "rating": "8.4", "lang": "de", "themes": ["sousmarin", "guerre", "drame", "classique"], "director": "Wolfgang Petersen", "pitch": "La claustrophobie, la peur et la camaraderie d'un équipage de sous-marin pendant la bataille de l'Atlantique. D'un réalisme saisissant."},
    {"id": "tt0073195", "type": "movie", "name": "Les Dents de la mer", "year": 1975, "runtime": 124, "rating": "8.1", "lang": "en", "themes": ["requin", "thriller", "horreur", "classique"], "director": "Steven Spielberg", "pitch": "Un grand requin blanc sème la terreur sur une station balnéaire et trois hommes partent le traquer en haute mer. Une leçon de suspense intemporelle."},
    {"id": "tt2375692", "type": "series", "name": "Black Sails", "year": 2014, "runtime": 56, "rating": "8.2", "lang": "en", "themes": ["pirate", "aventure", "action", "histoire"], "director": "Jonathan E. Steinberg", "pitch": "L'âge d'or de la piraterie à Nassau, prélude sombre et ambitieux à L'Île au trésor : batailles navales spectaculaires, alliances fragiles et chasse au galion espagnol."},

    # === ESPACE / ASTRONAUTE ===
    {"id": "tt0816692", "type": "movie", "name": "Interstellar", "year": 2014, "runtime": 169, "rating": "8.7", "lang": "en", "themes": ["espace", "scifi", "drame", "aventure"], "director": "Christopher Nolan", "pitch": "Pour sauver l'humanité, un ancien pilote traverse un trou de ver vers des mondes inconnus où le temps ne s'écoule plus pareil. Grandiose et bouleversant."},
    {"id": "tt3659388", "type": "movie", "name": "Seul sur Mars", "year": 2015, "runtime": 144, "rating": "8.0", "lang": "en", "themes": ["espace", "scifi", "survie", "aventure"], "director": "Ridley Scott", "pitch": "Laissé pour mort sur la planète rouge, un botaniste (Matt Damon) mobilise toute son ingéniosité et son humour pour survivre en attendant les secours."},
    {"id": "tt0078748", "type": "movie", "name": "Alien, le huitième passager", "year": 1979, "runtime": 117, "rating": "8.5", "lang": "en", "themes": ["espace", "horreur", "scifi", "classique"], "director": "Ridley Scott", "pitch": "Dans l'espace, personne ne vous entend crier : un équipage de cargo spatial embarque malgré lui le prédateur le plus terrifiant du cinéma."},
    {"id": "tt3230854", "type": "series", "name": "The Expanse", "year": 2015, "runtime": 46, "rating": "8.5", "lang": "en", "themes": ["espace", "scifi", "mystere", "thriller"], "director": "Mark Fergus", "pitch": "Entre la Terre, Mars et la Ceinture d'astéroïdes, la disparition d'une jeune femme révèle un complot qui menace tout le système solaire. La meilleure série de hard SF moderne."},

    # === ZOMBIES / POST-APO / SURVIE ===
    {"id": "tt5700672", "type": "movie", "name": "Dernier train pour Busan", "year": 2016, "runtime": 118, "rating": "7.6", "lang": "ko", "themes": ["zombie", "horreur", "action", "survie"], "director": "Yeon Sang-ho", "pitch": "Un virus foudroyant envahit un train à grande vitesse entre Séoul et Busan : un huis clos survolté qui mêle adrénaline non-stop et vraie émotion."},
    {"id": "tt0289043", "type": "movie", "name": "28 jours plus tard", "year": 2002, "runtime": 113, "rating": "7.5", "lang": "en", "themes": ["zombie", "horreur", "survie"], "director": "Danny Boyle", "pitch": "Un homme se réveille dans un hôpital désert de Londres, quatre semaines après qu'un virus de fureur a vidé la ville. Brut, nerveux et inoubliable."},
    {"id": "tt1392190", "type": "movie", "name": "Mad Max : Fury Road", "year": 2015, "runtime": 120, "rating": "8.1", "lang": "en", "themes": ["postapo", "action", "survie", "scifi"], "director": "George Miller", "pitch": "Une course-poursuite opératique de deux heures à travers le désert post-apocalyptique, portée par Furiosa et Max. Un prodige de cascades réelles et d'énergie pure."},
    {"id": "tt3581920", "type": "series", "name": "The Last of Us", "year": 2023, "runtime": 58, "rating": "8.7", "lang": "en", "themes": ["zombie", "postapo", "survie", "drame"], "director": "Craig Mazin", "pitch": "Vingt ans après une pandémie fongique, un contrebandier endurci escorte une adolescente à travers une Amérique en ruines. Intensité dramatique et réalisation d'exception."},
    {"id": "tt12637874", "type": "series", "name": "Fallout", "year": 2024, "runtime": 58, "rating": "8.3", "lang": "en", "themes": ["postapo", "scifi", "action", "comedie"], "director": "Jonathan Nolan", "pitch": "Une habitante naïve d'un abri souterrain remonte à la surface d'une Californie irradiée rétro-futuriste. Drôle, inventif, sanglant et fidèle à l'esprit du jeu."},

    # === ESPIONNAGE ===
    {"id": "tt0258463", "type": "movie", "name": "La Mémoire dans la peau", "year": 2002, "runtime": 119, "rating": "7.8", "lang": "en", "themes": ["espionnage", "action", "thriller"], "director": "Doug Liman", "pitch": "Repêché amnésique en Méditerranée, Jason Bourne découvre qu'il est un agent d'élite traqué par sa propre agence. Efficace, sec et rythmé."},
    {"id": "tt1340800", "type": "movie", "name": "La Taupe", "year": 2011, "runtime": 127, "rating": "7.0", "lang": "en", "themes": ["espionnage", "thriller", "mystere"], "director": "Tomas Alfredson", "pitch": "En pleine guerre froide, un vétéran du MI6 (Gary Oldman) traque un agent double caché au sommet des services secrets britanniques. Un thriller d'espionnage d'une finesse absolue."},
    {"id": "tt4063800", "type": "series", "name": "Le Bureau des légendes", "year": 2015, "runtime": 52, "rating": "8.7", "lang": "fr", "themes": ["espionnage", "thriller", "drame"], "director": "Éric Rochant", "pitch": "De retour de six ans sous couverture en Syrie, un agent de la DGSE peine à laisser derrière lui sa fausse identité. La meilleure série d'espionnage réaliste française."},
    {"id": "tt5875444", "type": "series", "name": "Slow Horses", "year": 2022, "runtime": 48, "rating": "8.3", "lang": "en", "themes": ["espionnage", "thriller", "comedie"], "director": "Will Smith", "pitch": "Les espions mis au placard du MI5, menés par un Gary Oldman caustique et brillant, se retrouvent au cœur des vraies crises nationales. Mordant et addictif."},

    # === BOXE / ARTS MARTIAUX / SPORT ===
    {"id": "tt1291584", "type": "movie", "name": "Warrior", "year": 2011, "runtime": 140, "rating": "8.1", "lang": "en", "themes": ["boxe", "sport", "drame", "action"], "director": "Gavin O'Connor", "pitch": "Deux frères brouillés (Tom Hardy et Joel Edgerton) montent dans la même cage d'un tournoi de MMA pour sauver leurs familles. Combats viscéraux et charge émotionnelle énorme."},
    {"id": "tt1899353", "type": "movie", "name": "The Raid", "year": 2011, "runtime": 101, "rating": "7.6", "lang": "id", "themes": ["boxe", "action", "crime"], "director": "Gareth Evans", "pitch": "Une unité d'élite se retrouve piégée dans un immeuble de 30 étages tenu par un baron de la drogue. La plus grande démonstration d'arts martiaux au cinéma en 1h41."},
    {"id": "tt1220719", "type": "movie", "name": "Ip Man", "year": 2008, "runtime": 106, "rating": "8.0", "lang": "zh", "themes": ["boxe", "action", "histoire"], "director": "Wilson Yip", "pitch": "La vie du maître de Wing Chun qui forma Bruce Lee, porté par un Donnie Yen prodigieux. Chorégraphies d'une élégance rare."},
    {"id": "tt1950186", "type": "movie", "name": "Le Mans 66", "year": 2019, "runtime": 152, "rating": "8.1", "lang": "en", "themes": ["sport", "course", "drame", "histoire"], "director": "James Mangold", "pitch": "Carroll Shelby (Matt Damon) et le pilote intrépide Ken Miles (Christian Bale) relèvent le défi fou de battre Ferrari aux 24 Heures du Mans. Exaltant et sonore."},
    {"id": "tt1979320", "type": "movie", "name": "Rush", "year": 2013, "runtime": 123, "rating": "8.1", "lang": "en", "themes": ["sport", "course", "drame", "histoire"], "director": "Ron Howard", "pitch": "La rivalité mythique en Formule 1 entre le rigoureux Niki Lauda et le flamboyant James Hunt pendant la saison 1976. Vibrant et captivant."},

    # === ENQUÊTE / SERIAL KILLER / POLAR ===
    {"id": "tt0114369", "type": "movie", "name": "Seven", "year": 1995, "runtime": 127, "rating": "8.6", "lang": "en", "themes": ["enquete", "thriller", "crime", "classique"], "director": "David Fincher", "pitch": "Deux inspecteurs (Brad Pitt et Morgan Freeman) traquent un tueur méthodique qui met en scène les sept péchés capitaux. Sombre, tendu et inoubliable."},
    {"id": "tt1392214", "type": "movie", "name": "Prisoners", "year": 2013, "runtime": 153, "rating": "8.2", "lang": "en", "themes": ["enquete", "thriller", "crime", "drame"], "director": "Denis Villeneuve", "pitch": "Après la disparition de deux fillettes, un père prêt à tout (Hugh Jackman) et un inspecteur acharné (Jake Gyllenhaal) mènent deux enquêtes parallèles sous haute tension."},
    {"id": "tt8946378", "type": "movie", "name": "À couteaux tirés", "year": 2019, "runtime": 130, "rating": "7.9", "lang": "en", "themes": ["enquete", "mystere", "comedie", "crime"], "director": "Rian Johnson", "pitch": "Un célèbre auteur de polars est retrouvé mort le soir de son anniversaire et le détective Benoit Blanc (Daniel Craig) passe au crible une famille où tout le monde a un mobile. Malicieux et jubilatoire."},
    {"id": "tt2356777", "type": "series", "name": "True Detective", "year": 2014, "runtime": 58, "rating": "8.9", "lang": "en", "themes": ["enquete", "thriller", "crime", "mystere"], "director": "Cary Joji Fukunaga", "pitch": "En Louisiane, deux inspecteurs aux antipodes (Matthew McConaughey et Woody Harrelson) traquent un tueur rituel sur dix-sept ans. Une atmosphère envoûtante."},
    {"id": "tt5290382", "type": "series", "name": "Mindhunter", "year": 2017, "runtime": 55, "rating": "8.6", "lang": "en", "themes": ["enquete", "crime", "thriller", "drame"], "director": "David Fincher", "pitch": "À la fin des années 70, deux agents du FBI interrogent les premiers tueurs en série pour comprendre leur psychologie et inventer le profilage criminel."},

    # === CUISINE / CHEF ===
    {"id": "tt9764362", "type": "movie", "name": "Le Menu", "year": 2022, "runtime": 107, "rating": "7.2", "lang": "en", "themes": ["cuisine", "thriller", "comedie", "horreur"], "director": "Mark Mylod", "pitch": "Un couple se rend sur une île isolée pour dîner dans le restaurant ultra-exclusif d'un chef génial (Ralph Fiennes) dont le menu dégustation réserve des surprises glaçantes."},
    {"id": "tt2883512", "type": "movie", "name": "Chef", "year": 2014, "runtime": 114, "rating": "7.3", "lang": "en", "themes": ["cuisine", "comedie", "feelgood"], "director": "Jon Favreau", "pitch": "Un grand chef quitte son restaurant étoilé pour lancer un food-truck cubain avec son fils à travers l'Amérique. Chaleureux, savoureux et irrésistible."},
    {"id": "tt14452776", "type": "series", "name": "The Bear", "year": 2022, "runtime": 34, "rating": "8.6", "lang": "en", "themes": ["cuisine", "drame", "comedie"], "director": "Christopher Storer", "pitch": "Un jeune prodige de la haute gastronomie revient reprendre la sandwicherie familiale en crise à Chicago. Électrique, humain et couronné aux Emmys."},

    # === ÉCHECS / GÉNIE / HACKER ===
    {"id": "tt1596345", "type": "movie", "name": "Le Prodige", "year": 2014, "runtime": 115, "rating": "7.0", "lang": "en", "themes": ["echecs", "drame", "histoire"], "director": "Edward Zwick", "pitch": "Le duel légendaire du siècle aux échecs entre l'Américain Bobby Fischer (Tobey Maguire) et le champion soviétique Boris Spassky en 1972. Tendu comme un thriller."},
    {"id": "tt0108065", "type": "movie", "name": "À la recherche de Bobby Fischer", "year": 1993, "runtime": 109, "rating": "7.4", "lang": "en", "themes": ["echecs", "drame", "feelgood"], "director": "Steven Zaillian", "pitch": "Un petit garçon de sept ans révèle un talent fulgurant aux échecs dans les parcs de New York. Inspirant, tendre et captivant."},
    {"id": "tt2084970", "type": "movie", "name": "Imitation Game", "year": 2014, "runtime": 114, "rating": "8.0", "lang": "en", "themes": ["genie", "guerre", "drame", "histoire"], "director": "Morten Tyldum", "pitch": "Le mathématicien Alan Turing (Benedict Cumberbatch) mène une course contre la montre secrète pour casser le code Enigma pendant la Seconde Guerre mondiale."},
    {"id": "tt10048342", "type": "series", "name": "Le Jeu de la dame", "year": 2020, "runtime": 58, "rating": "8.5", "lang": "en", "themes": ["echecs", "drame", "histoire"], "director": "Scott Frank", "pitch": "Dans les années 60, une orpheline prodige des échecs défie les plus grands maîtres mondiaux tout en luttant contre ses propres démons. Captivant même si on ne connaît pas les règles."},
    {"id": "tt4158110", "type": "series", "name": "Mr. Robot", "year": 2015, "runtime": 49, "rating": "8.5", "lang": "en", "themes": ["hacker", "thriller", "scifi", "twist"], "director": "Sam Esmail", "pitch": "Un ingénieur en cybersécurité solitaire et brillant est recruté par un mystérieux anarchiste pour effacer la dette mondiale. Paranoïaque, réaliste et vertigineux."},

    # === CYBERPUNK / IA / DYSTOPIE ===
    {"id": "tt1856101", "type": "movie", "name": "Blade Runner 2049", "year": 2017, "runtime": 164, "rating": "8.0", "lang": "en", "themes": ["cyberpunk", "scifi", "mystere", "enquete"], "director": "Denis Villeneuve", "pitch": "Un blade runner (Ryan Gosling) met au jour un secret enfoui capable de bouleverser ce qui reste de la société. Une fresque cyberpunk d'une beauté visuelle absolue."},
    {"id": "tt0470752", "type": "movie", "name": "Ex Machina", "year": 2014, "runtime": 108, "rating": "7.7", "lang": "en", "themes": ["cyberpunk", "scifi", "thriller", "twist"], "director": "Alex Garland", "pitch": "Un jeune programmeur passe une semaine dans la villa isolée de son patron pour tester une intelligence artificielle troublante d'humanité. Huis clos cérébral de 1h48."},
    {"id": "tt0133093", "type": "movie", "name": "Matrix", "year": 1999, "runtime": 136, "rating": "8.7", "lang": "en", "themes": ["cyberpunk", "scifi", "action", "classique"], "director": "Lana Wachowski", "pitch": "Un pirate informatique découvre que la réalité n'est qu'une simulation et rejoint la résistance. Le film culte qui a révolutionné la science-fiction et l'action."},
    {"id": "tt11280740", "type": "series", "name": "Severance", "year": 2022, "runtime": 50, "rating": "8.7", "lang": "en", "themes": ["cyberpunk", "mystere", "thriller", "scifi", "twist"], "director": "Ben Stiller", "pitch": "Des employés subissent une opération séparant totalement leurs souvenirs professionnels et personnels… jusqu'à ce que l'un d'eux découvre ce qui se cache vraiment dans les couloirs."},

    # === MÉDIÉVAL / VIKINGS / ANTIQUITÉ ===
    {"id": "tt0172495", "type": "movie", "name": "Gladiator", "year": 2000, "runtime": 155, "rating": "8.5", "lang": "en", "themes": ["medieval", "action", "drame", "histoire"], "director": "Ridley Scott", "pitch": "Trahi par l'empereur et réduit en esclavage, le général romain Maximus revient dans l'arène du Colisée pour obtenir justice. Épique, puissant et sublimé par Hans Zimmer."},
    {"id": "tt11138512", "type": "movie", "name": "The Northman", "year": 2022, "runtime": 137, "rating": "7.0", "lang": "en", "themes": ["medieval", "action", "aventure", "histoire"], "director": "Robert Eggers", "pitch": "Une saga de vengeance viking viscérale et mythologique dans l'Islande du Xe siècle, d'une richesse visuelle impressionnante."},
    {"id": "tt2306299", "type": "series", "name": "Vikings", "year": 2013, "runtime": 45, "rating": "8.5", "lang": "en", "themes": ["medieval", "action", "aventure", "histoire"], "director": "Michael Hirst", "pitch": "L'épopée légendaire de Ragnar Lothbrok, fermier ambitieux devenu roi des guerriers nordiques à la conquête des mers de l'Ouest."},

    # === PSYCHOLOGIQUE / TWIST ===
    {"id": "tt1130884", "type": "movie", "name": "Shutter Island", "year": 2010, "runtime": 138, "rating": "8.2", "lang": "en", "themes": ["twist", "thriller", "mystere", "enquete"], "director": "Martin Scorsese", "pitch": "Un marshal (Leonardo DiCaprio) enquête sur la disparition d'une patiente dans un hôpital psychiatrique isolé sur une île battue par la tempête. Paranoïa et rebondissement magistral."},
    {"id": "tt0209144", "type": "movie", "name": "Memento", "year": 2000, "runtime": 113, "rating": "8.4", "lang": "en", "themes": ["twist", "thriller", "mystere"], "director": "Christopher Nolan", "pitch": "Atteint d'amnésie à court terme, un homme traque l'assassin de sa femme à l'aide de Polaroids et de tatouages, raconté à rebours dans un puzzle génial."},
    {"id": "tt0482571", "type": "movie", "name": "Le Prestige", "year": 2006, "runtime": 130, "rating": "8.5", "lang": "en", "themes": ["twist", "mystere", "thriller", "drame"], "director": "Christopher Nolan", "pitch": "Dans le Londres victorien, deux magiciens rivaux (Hugh Jackman et Christian Bale) sacrifient tout pour créer l'illusion ultime. Un tour de force de scénario."},
    {"id": "tt0364569", "type": "movie", "name": "Oldboy", "year": 2003, "runtime": 120, "rating": "8.3", "lang": "ko", "themes": ["twist", "thriller", "action", "mystere"], "director": "Park Chan-wook", "pitch": "Séquestré sans explication pendant quinze ans puis relâché soudainement, un homme n'a que cinq jours pour découvrir qui l'a enfermé et pourquoi. Choc absolu du cinéma coréen."},

    # === CARTEL / NARCOS ===
    {"id": "tt3397884", "type": "movie", "name": "Sicario", "year": 2015, "runtime": 121, "rating": "7.7", "lang": "en", "themes": ["cartel", "thriller", "crime", "action"], "director": "Denis Villeneuve", "pitch": "Une agente idéaliste du FBI rejoint une opération secrète contre un cartel mexicain où la frontière entre loi et vengeance s'efface. Une tension suffocante."},
    {"id": "tt2707408", "type": "series", "name": "Narcos", "year": 2015, "runtime": 50, "rating": "8.8", "lang": "en", "themes": ["cartel", "crime", "drame", "histoire"], "director": "Chris Brancato", "pitch": "L'ascension fulgurante de Pablo Escobar et du cartel de Medellín face aux agents de la DEA. Nerveux, documenté et ultra-addictif."},
    {"id": "tt0903747", "type": "series", "name": "Breaking Bad", "year": 2008, "runtime": 49, "rating": "9.5", "lang": "en", "themes": ["cartel", "crime", "drame", "thriller"], "director": "Vince Gilligan", "pitch": "Un professeur de chimie ordinaire bascule dans la fabrication de méthamphétamine pour assurer l'avenir de sa famille et devient un baron redouté. Un chef-d'œuvre absolu."},

    # === DINOSAURES / KAIJU / MONSTRES ===
    {"id": "tt23289160", "type": "movie", "name": "Godzilla Minus One", "year": 2023, "runtime": 124, "rating": "7.7", "lang": "ja", "themes": ["monstre", "action", "drame", "scifi"], "director": "Takashi Yamazaki", "pitch": "Dans un Japon dévasté de 1947, un ancien pilote traumatisé affronte l'apparition terrifiante de Godzilla. Oscar des meilleurs effets visuels et souffle dramatique incroyable."},
    {"id": "tt0107290", "type": "movie", "name": "Jurassic Park", "year": 1993, "runtime": 127, "rating": "8.2", "lang": "en", "themes": ["monstre", "aventure", "scifi", "classique"], "director": "Steven Spielberg", "pitch": "Un parc peuplé de vrais dinosaures clonés tourne au cauchemar lors d'une panne de sécurité. L'émerveillement et le frisson à l'état pur."},

    # === VAMPIRES / EXORCISME / PARANORMAL ===
    {"id": "tt1139797", "type": "movie", "name": "Morse", "year": 2008, "runtime": 114, "rating": "7.9", "lang": "sv", "themes": ["vampire", "horreur", "drame", "niche"], "director": "Tomas Alfredson", "pitch": "Dans une banlieue enneigée de Stockholm, un garçon solitaire se lie d'amitié avec sa mystérieuse nouvelle voisine qui ne sort que la nuit. Poétique, glaçant et culte."},
    {"id": "tt1457767", "type": "movie", "name": "Conjuring : Les Dossiers Warren", "year": 2013, "runtime": 112, "rating": "7.5", "lang": "en", "themes": ["vampire", "horreur", "mystere"], "director": "James Wan", "pitch": "Deux enquêteurs du paranormal viennent en aide à une famille terrifiée par une présence dans leur ferme isolée. Un modèle d'horreur classique et redoutablement efficace."},
    {"id": "tt6763664", "type": "series", "name": "The Haunting of Hill House", "year": 2018, "runtime": 56, "rating": "8.6", "lang": "en", "themes": ["vampire", "horreur", "drame", "mystere"], "director": "Mike Flanagan", "pitch": "Une fratrie hantée par son enfance dans le plus célèbre manoir maudit d'Amérique doit affronter ses fantômes. Aussi effrayant que bouleversant."},

    # === JUSTICE / MÉDICAL / POLITIQUE ===
    {"id": "tt0050083", "type": "movie", "name": "Douze Hommes en colère", "year": 1957, "runtime": 96, "rating": "9.0", "lang": "en", "themes": ["justice", "drame", "classique"], "director": "Sidney Lumet", "pitch": "Dans une salle de délibération étouffante, un seul juré ose douter de la culpabilité d'un jeune accusé. En 1h36, un huis clos électrisant qui tient en haleine jusqu'à la dernière minute."},
    {"id": "tt17009710", "type": "movie", "name": "Anatomie d'une chute", "year": 2023, "runtime": 151, "rating": "7.7", "lang": "fr", "themes": ["justice", "enquete", "drame", "thriller"], "director": "Justine Triet", "pitch": "Palme d'or à Cannes : après la mort mystérieuse de son mari au chalet, une écrivaine se retrouve accusée lors d'un procès chirurgical qui dissèque toute l'intimité du couple."},
    {"id": "tt3032476", "type": "series", "name": "Better Call Saul", "year": 2015, "runtime": 48, "rating": "9.0", "lang": "en", "themes": ["justice", "crime", "drame"], "director": "Vince Gilligan", "pitch": "Comment un petit avocat débrouillard et attachant se transforme peu à peu en l'incontournable Saul Goodman. Une écriture virtuose et passionnante."},
    {"id": "tt0412142", "type": "series", "name": "Dr House", "year": 2004, "runtime": 44, "rating": "8.7", "lang": "en", "themes": ["medical", "enquete", "drame"], "director": "David Shore", "pitch": "Un médecin génial, misanthrope et sarcastique résout les cas médicaux les plus insolubles comme un Sherlock Holmes en blouse blanche."},

    # === FEEL-GOOD / COMÉDIE CULTE ===
    {"id": "tt1675434", "type": "movie", "name": "Intouchables", "year": 2011, "runtime": 112, "rating": "8.5", "lang": "fr", "themes": ["feelgood", "comedie", "drame"], "director": "Olivier Nakache", "pitch": "La rencontre improbable et joyeuse entre un aristocrate tétraplégique et un aide-soignant de banlieue plein de vie. Drôle, sincère et lumineux."},
    {"id": "tt0250223", "type": "movie", "name": "Astérix et Obélix : Mission Cléopâtre", "year": 2002, "runtime": 107, "rating": "6.7", "lang": "fr", "themes": ["comediefr", "comedie", "aventure"], "director": "Alain Chabat", "pitch": "Répliques cultes à la seconde, humour absurde génial et casting quatre étoiles : la comédie française la plus réjouissante des années 2000."},
    {"id": "tt0464913", "type": "movie", "name": "OSS 117 : Le Caire, nid d'espions", "year": 2006, "runtime": 99, "rating": "7.1", "lang": "fr", "themes": ["comediefr", "comedie", "espionnage"], "director": "Michel Hazanavicius", "pitch": "Jean Dujardin en espion français suffisant et délicieusement décalé dans l'Égypte de 1955. Une parodie rétro d'une drôlerie imparable en 1h39."},
    {"id": "tt10986410", "type": "series", "name": "Ted Lasso", "year": 2020, "runtime": 34, "rating": "8.8", "lang": "en", "themes": ["feelgood", "sport", "comedie"], "director": "Bill Lawrence", "pitch": "Un coach américain de football universitaire ultra-optimiste est recruté pour diriger un club de foot anglais alors qu'il n'y connaît rien. Un concentré de bonne humeur et d'humanité."},
]

THEME_KEYWORDS: dict[str, list[str]] = {
    "yakuza": ["yakuza", "yakusa", "yakuzas", "pegre japonaise", "mafia japonaise", "gangster japonais", "kitano"],
    "mafia": ["mafia", "mafieux", "mafieuse", "parrain", "gangster", "gangsters", "pegre", "camorra", "cosa nostra", "mob", "padrino", "truand", "milieu"],
    "superhero": ["super-heros", "super heros", "superheros", "superhero", "marvel", "dc comics", "batman", "spider-man", "spiderman", "avengers", "justicier", "mutants", "comics"],
    "braquage": ["braquage", "braqueur", "casse", "heist", "cambriolage", "vol de banque", "hold-up", "hold up", "arnaque", "arnaqueur"],
    "samourai": ["samourai", "samourais", "samurai", "ninja", "ronin", "shogun", "katana", "sabre", "japon feodal"],
    "timetravel": ["voyage dans le temps", "voyage temporel", "boucle temporelle", "remonter le temps", "paradoxe temporel", "machine a remonter"],
    "prison": ["prison", "evasion", "evader", "carceral", "detenu", "penitencier", "taulard"],
    "sousmarin": ["sous-marin", "sous marin", "submarine", "abysse", "abysses", "u-boat"],
    "requin": ["requin", "requins", "shark", "squale"],
    "pirate": ["pirate", "pirates", "corsaire", "galion", "flibustier", "caraibes"],
    "espace": ["espace", "spatial", "astronaute", "cosmonaute", "planete", "planetes", "mars", "lune", "galaxie", "trou noir", "vaisseau"],
    "zombie": ["zombie", "zombies", "mort-vivant", "morts-vivants", "infecte", "infectes", "epidemie", "pandemie"],
    "postapo": ["post-apo", "post apo", "post-apocalyptique", "apocalypse", "fin du monde", "effondrement", "survie"],
    "espionnage": ["espionnage", "espion", "espions", "agent secret", "cia", "dgse", "mi6", "infiltration", "james bond", "taupe"],
    "boxe": ["boxe", "boxeur", "mma", "ufc", "arts martiaux", "kung fu", "kung-fu", "karate", "combat", "baston", "ring"],
    "sport": ["sport", "sportif", "foot", "football", "basket", "tennis"],
    "course": ["formule 1", "f1", "course auto", "voiture de course", "rallye", "lemans", "le mans", "pilote", "circuit"],
    "enquete": ["enquete", "detective", "serial killer", "tueur en serie", "meurtre", "investigation", "whodunit", "cluedo", "inspecteur", "polar", "flic"],
    "cuisine": ["cuisine", "cuisinier", "chef", "restaurant", "gastronomie", "bouffe", "nourriture", "patisserie", "food"],
    "echecs": ["echecs", "echec", "chess"],
    "genie": ["mathematiques", "mathematicien", "genie", "calcul", "enigma", "physicien"],
    "hacker": ["hacker", "hackers", "piratage informatique", "cybersecurite", "informatique", "codeur"],
    "cyberpunk": ["cyberpunk", "intelligence artificielle", " ia ", "robot", "robots", "androide", "dystopie", "dystopique", "futuriste", "simulation", "matrice"],
    "medieval": ["medieval", "moyen age", "moyen-age", "chevalier", "chevaliers", "viking", "vikings", "gladiateur", "gladiator", "rome", "romain", "antiquite", "epee"],
    "twist": ["twist", "rebondissement", "mindfuck", "retournement", "psychologique", "paranoia", "manipulateur", "labyrinthe mental"],
    "cartel": ["cartel", "cartels", "narco", "narcos", "drogue", "cocaine", "trafiquant", "trafic", "escobar", "mexique"],
    "monstre": ["dinosaure", "dinosaures", "godzilla", "kaiju", "monstre", "monstres", "creature", "king kong"],
    "vampire": ["vampire", "vampires", "loup-garou", "exorcisme", "exorciste", "demon", "demons", "maison hantee", "fantome", "fantomes", "paranormal", "possession"],
    "justice": ["proces", "avocat", "avocats", "tribunal", "justice", "juge", "jure", "judiciaire", "politique"],
    "medical": ["medical", "medicale", "hopital", "medecin", "medecins", "chirurgien", "urgences", "docteur"],
    "feelgood": ["feel-good", "feel good", "reconfortant", "bonne humeur", "positif", "solaire", "amitie", "touchant", "emouvant"],
    "comediefr": ["comedie francaise", "humour francais", "parodie", "nanar", "rigoler", "mourir de rire"],
}


def detect_themes(q_folded: str) -> list[str]:
    padded = f" {q_folded} "
    hits = []
    for tkey, kws in THEME_KEYWORDS.items():
        if any((kw in padded if kw.startswith(" ") else kw in q_folded) for kw in kws):
            hits.append(tkey)
    return hits


def extract_reference_title(raw: str) -> str:
    m = re.search(
        r"(?i)(?:comme|dans le style de|dans le genre de|similaire [àa]|ressemble [àa]|proche de|fa[cç]on|type)\s+[\"«']?([^\"»'?!.,;]{2,48})",
        raw or "",
    )
    if not m:
        return ""
    cand = re.sub(r"(?i)\b(mais|en|avec|sans|moins de|plus|s'il te plait|svp).*$", "", m.group(1)).strip()
    if len(cand) < 2 or fold(cand) in ("ca", "ça", "celui la", "celui-la", "un film", "une serie"):
        return ""
    return cand


def extract_person_name(raw: str) -> str:
    m = re.search(
        r"(?i)(?:avec|r[eé]alis[eé] par|de l'acteur|de l'actrice|du r[eé]alisateur|avec l'acteur|avec l'actrice)\s+([A-ZÀ-ÿ][a-zà-ÿ'-]+(?:\s+[A-ZÀ-ÿ][a-zà-ÿ'-]+){0,2})",
        raw or "",
    )
    if m:
        cand = m.group(1).strip()
        if fold(cand) not in ("un", "une", "des", "les", "le", "la", "du", "de", "moins", "plus"):
            return cand
    return ""


def extract_topic_phrase(raw: str) -> str:
    s = fold(raw)
    s = re.sub(
        r"\b(je veux|je voudrais|je cherche|donne moi|donne-moi|propose moi|propose-moi|conseille moi|conseille-moi|recommande moi|j'aimerais|j aimerais|trouve moi|trouve-moi|montre moi|un bon|une bonne|un super|une super|un excellent|une excellente|un truc|quelque chose|un autre|une autre|autre chose|plutot|qui parle de|qui parle d|a propos de|sur le theme|sur les|sur la|sur le|sur un|sur une|dans un|dans une|qui se passe|avec des|avec un|avec une|du genre|genre|style|s'il te plait|s il te plait|svp|merci|pour ce soir|ce soir|a regarder|de moins de|moins de|plus de|max|maximum|heures?|min|minutes?|film|films|serie|series|mini-serie|court|long|classique|culte|recent|nouveau|niche|pepite|sombre|drole|triste|un|une|des|de|du|d|le|la|les|en|et|ou|mais|pas|trop)\b",
        " ",
        s,
    )
    s = re.sub(r"\b\d+\s*h?\s*\d*\b", " ", s)
    s = re.sub(r"[^a-z0-9\s-]", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def search_wikipedia_wikidata(topic: str, media_type: str = "movie") -> list[dict]:
    clean = topic.strip()
    if len(clean) < 2:
        return []
    ckey = f"{media_type}:{clean}"
    cached = WIKI_CACHE.get(ckey)
    if cached and (time.time() - cached[0] < 21600):
        return cached[1]
    suffix = "série télévisée" if media_type == "series" else "film"
    sr = f"{clean} {suffix}"
    u = "https://fr.wikipedia.org/w/api.php?action=query&list=search&srnamespace=0&srlimit=16&format=json&srsearch=" + urllib.parse.quote(sr)
    d = _fetch_json(u, timeout=5.5)
    titles = [
        x["title"]
        for x in (d.get("query", {}).get("search") or [])
        if not any(b in x["title"].lower() for b in ("catégorie:", "liste de", "liste des", "portail:", "jeu vidéo", "(chanson)", "(album)"))
    ]
    if not titles:
        return []
    u2 = "https://fr.wikipedia.org/w/api.php?action=query&prop=pageprops|extracts&exintro=1&explaintext=1&exsentences=2&ppprop=wikibase_item&format=json&titles=" + urllib.parse.quote("|".join(titles[:14]))
    d2 = _fetch_json(u2, timeout=5.5)
    qids = {}
    for pg in (d2.get("query", {}).get("pages") or {}).values():
        qid = (pg.get("pageprops") or {}).get("wikibase_item")
        if qid:
            t_clean = re.sub(r"\s*\([^)]*\)\s*$", "", str(pg.get("title") or "")).strip()
            qids[qid] = {"title": t_clean, "extract": (pg.get("extract") or "").strip()[:260]}
    if not qids:
        return []
    u3 = "https://www.wikidata.org/w/api.php?action=wbgetentities&props=claims&format=json&ids=" + urllib.parse.quote("|".join(list(qids.keys())[:14]))
    d3 = _fetch_json(u3, timeout=5.5)
    out = []
    for qid, ent in (d3.get("entities") or {}).items():
        claims = ent.get("claims") or {}
        imdb = None
        for c in (claims.get("P345") or []):
            v = ((c.get("mainsnak") or {}).get("datavalue") or {}).get("value")
            if isinstance(v, str) and v.startswith("tt"):
                imdb = v
                break
        if not imdb:
            continue
        p31 = [((c.get("mainsnak") or {}).get("datavalue") or {}).get("value", {}).get("id") for c in (claims.get("P31") or [])]
        is_ser = any(x in ("Q5398426", "Q1259759", "Q581714", "Q21191270", "Q1107") for x in p31)
        is_flm = any(x in ("Q11424", "Q24869", "Q202866", "Q506240") for x in p31)
        if media_type == "series" and is_flm and not is_ser:
            continue
        if media_type == "movie" and is_ser and not is_flm:
            continue
        info = qids[qid]
        out.append({
            "id": imdb,
            "type": "series" if (is_ser and not is_flm) else media_type,
            "name": info["title"],
            "description": info["extract"],
            "poster": f"https://images.metahub.space/poster/medium/{imdb}/img",
            "background": f"https://images.metahub.space/background/medium/{imdb}/img",
        })
    if out:
        WIKI_CACHE[ckey] = (time.time(), out)
    return out


def search_cinemeta_topic(topic: str, media_type: str = "movie") -> list[dict]:
    if len(topic.strip()) < 2:
        return []
    d = _fetch_json(f"https://v3-cinemeta.strem.io/catalog/{media_type}/top/search={urllib.parse.quote(topic.strip())}.json", timeout=5.0)
    out = []
    for m in (d.get("metas") or [])[:14]:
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
        })
    return out


def search_tmdb_universal(query: str, media_type: str, tmdb_key: str, ref_title: str = "", person_name: str = "") -> list[dict]:
    if not tmdb_key:
        return []
    ep = "tv" if media_type == "series" else "movie"
    enc_k = urllib.parse.quote(tmdb_key)
    results = []

    def _to_item(r: dict, forced_type: str = media_type) -> dict | None:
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
            "originalLanguage": r.get("original_language") or "",
        }

    if ref_title:
        sr = _fetch_json(f"https://api.themoviedb.org/3/search/multi?api_key={enc_k}&language=fr-FR&query={urllib.parse.quote(ref_title)}", 4.5)
        hit = next((x for x in (sr.get("results") or []) if x.get("media_type") in ("movie", "tv")), None)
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

    if person_name:
        ps = _fetch_json(f"https://api.themoviedb.org/3/search/person?api_key={enc_k}&language=fr-FR&query={urllib.parse.quote(person_name)}", 4.5)
        p0 = (ps.get("results") or [None])[0]
        if p0 and p0.get("id"):
            cred = _fetch_json(f"https://api.themoviedb.org/3/person/{p0['id']}/combined_credits?api_key={enc_k}&language=fr-FR", 4.5)
            pool = (cred.get("cast") or []) + [x for x in (cred.get("crew") or []) if x.get("job") == "Director"]
            pool.sort(key=lambda x: float(x.get("popularity") or 0) + float(x.get("vote_average") or 0) * 2, reverse=True)
            for r in pool[:20]:
                mt = "series" if r.get("media_type") == "tv" else "movie"
                if media_type and mt != media_type:
                    continue
                it = _to_item(r, mt)
                if it:
                    results.append(it)
            if results:
                return results

    if query:
        # 1) Keyword exact TMDB (ex: yakuza, mafia, superhero, heist, submarine, chess...)
        kw_d = _fetch_json(f"https://api.themoviedb.org/3/search/keyword?api_key={enc_k}&query={urllib.parse.quote(query)}", 4.5)
        kw_ids = [str(k["id"]) for k in (kw_d.get("results") or [])[:4] if k.get("id")]
        if kw_ids:
            disc = _fetch_json(
                f"https://api.themoviedb.org/3/discover/{ep}?api_key={enc_k}&language=fr-FR&with_keywords={'|'.join(kw_ids)}&sort_by=vote_count.desc&vote_average.gte=6.0&page=1",
                5.0,
            )
            for r in (disc.get("results") or [])[:15]:
                it = _to_item(r, media_type)
                if it:
                    results.append(it)
        # 2) Direct search
        sr = _fetch_json(f"https://api.themoviedb.org/3/search/{ep}?api_key={enc_k}&language=fr-FR&query={urllib.parse.quote(query)}", 4.5)
        for r in (sr.get("results") or [])[:8]:
            it = _to_item(r, media_type)
            if it:
                results.append(it)
    return results


def build_natural_pitch(item: dict, query: str, ref_title: str = "", person_name: str = "", theme_label: str = "") -> str:
    if item.get("pitch"):
        return item["pitch"]
    name = item.get("name") or "Ce titre"
    yr = str(item.get("releaseInfo") or item.get("year") or "")[:4]
    rating = str(item.get("imdbRating") or item.get("rating") or "").strip()
    desc = re.sub(r"\s+", " ", str(item.get("description") or "")).strip()
    if len(desc) > 230:
        cut = desc[:225]
        sp = cut.rfind(" ")
        desc = (cut[:sp] if sp > 120 else cut) + "…"
    intro = f"Pour votre envie autour de « {ref_title or person_name or theme_label or query[:45]} », je vous conseille {name}"
    if yr:
        intro += f" ({yr})"
    if rating and rating != "0.0":
        intro += f", noté {rating}/10"
    intro += "."
    if desc:
        return f"{intro} {desc}"
    return f"{intro} Une proposition parfaitement raccord avec votre demande, à découvrir sans hésiter."


def recommend_universal(payload: dict) -> dict:
    raw_query = str(payload.get("query") or "").strip()
    media_type = str(payload.get("type") or "").strip().lower()
    if media_type not in ("movie", "series"):
        qf_pre = fold(raw_query)
        if re.search(r"\b(serie|series|mini-serie|episodes?|saisons?)\b", qf_pre):
            media_type = "series"
        else:
            media_type = "movie"
    tmdb_key = str(payload.get("tmdbKey") or "").strip()
    excluded_ids = set(str(x) for x in (payload.get("excludedIds") or []))
    excluded_titles = set(norm_title(x) for x in (payload.get("excludedTitles") or []) if x)
    max_runtime = int(payload.get("maxRuntime") or 0) or None
    classic = bool(payload.get("classic"))
    recent = bool(payload.get("recent"))

    qf = fold(raw_query)
    themes = detect_themes(qf)
    ref_title = extract_reference_title(raw_query)
    person_name = extract_person_name(raw_query)
    topic = extract_topic_phrase(raw_query)

    def _is_excl(it: dict) -> bool:
        iid = str(it.get("id") or "")
        nt = norm_title(it.get("name") or "")
        return (
            iid in excluded_ids
            or f"{it.get('type', media_type)}:{iid}" in excluded_ids
            or (nt and nt in excluded_titles)
        )

    candidates: list[dict] = []

    # 1) Match encyclopédie thématique directe (précision 100 % pour yakuza, mafia, super-héros, braquage, samouraï, échecs, sous-marin...)
    if themes and not ref_title and not person_name:
        scored = []
        for v in THEMATIC_VAULT:
            if _is_excl(v):
                continue
            overlap = sum(1 for t in themes if t in v["themes"])
            if overlap <= 0:
                continue
            sc = overlap * 50
            if v["themes"] and v["themes"][0] in themes:
                sc += 35
            if v["type"] == media_type:
                sc += 35
            else:
                sc -= 25
            if max_runtime and v.get("runtime", 0) <= max_runtime:
                sc += 18
            elif max_runtime and v.get("runtime", 0) > max_runtime + 10:
                sc -= 30
            if classic and v.get("year", 2020) <= 2002:
                sc += 15
            if recent and v.get("year", 1990) >= 2016:
                sc += 15
            sc += random.uniform(0, 6)
            scored.append((sc, v))
        scored.sort(key=lambda x: x[0], reverse=True)
        for _, v in scored:
            candidates.append({
                "id": v["id"],
                "type": v["type"],
                "name": v["name"],
                "releaseInfo": str(v["year"]),
                "imdbRating": v["rating"],
                "runtimeMinutes": v["runtime"],
                "description": v["pitch"],
                "pitch": v["pitch"],
                "director": v["director"],
                "poster": f"https://images.metahub.space/poster/medium/{v['id']}/img",
                "background": f"https://images.metahub.space/background/medium/{v['id']}/img",
            })

    # 2) Recherche universelle multi-sources en parallèle (TMDB + Wikipedia FR/Wikidata + Cinemeta)
    #    pour TOUTE autre demande (ex. « comme Inception », « avec DiCaprio », « escalade », « boulanger », ou suite après épuisement du coffre)
    if len(candidates) < 2:
        search_term = ref_title or person_name or topic or raw_query
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
            f_tmdb = ex.submit(search_tmdb_universal, search_term, media_type, tmdb_key, ref_title, person_name)
            f_wiki = ex.submit(search_wikipedia_wikidata, search_term, media_type)
            f_cm = ex.submit(search_cinemeta_topic, search_term, media_type)
            for fut in (f_tmdb, f_wiki, f_cm):
                try:
                    for it in fut.result(timeout=7.0):
                        if not _is_excl(it):
                            candidates.append(it)
                except Exception:
                    pass

    # Dédupliquer en conservant l'ordre de pertinence
    seen_ids, seen_nt, unique = set(), set(), []
    for c in candidates:
        cid = str(c.get("id") or "")
        nt = norm_title(c.get("name") or "")
        if not cid or cid in seen_ids or (nt and nt in seen_nt):
            continue
        seen_ids.add(cid)
        if nt:
            seen_nt.add(nt)
        c["pitch"] = build_natural_pitch(c, raw_query, ref_title=ref_title, person_name=person_name, theme_label=topic)
        unique.append(c)

    return {
        "ok": len(unique) > 0,
        "detectedThemes": themes,
        "topic": topic,
        "referenceTitle": ref_title,
        "personName": person_name,
        "pick": unique[0] if unique else None,
        "alternatives": unique[1:6],
    }
