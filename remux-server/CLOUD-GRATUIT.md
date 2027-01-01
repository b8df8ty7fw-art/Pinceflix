# Déployer la passerelle Apple HLS PINCEFLIX sur un Cloud 100 % gratuit (0 €, sans carte bancaire)

## Option recommandée : Hugging Face Spaces (Gratuit, 2 vCPU, 16 Go RAM, HTTPS permanent)
1. Crée un compte gratuit sur **https://huggingface.co/join** (aucune carte bancaire demandée).
2. Va sur **https://huggingface.co/new-space** :
   - **Nom** : `pinceflix-hls`
   - **SDK** : choisis **Docker** → **Blank**
   - **Hardware** : **CPU basic (Free — 2 vCPU / 16 Go RAM)**
   - **Visibilité** : **Public** (pour que Safari iPhone puisse joindre l'URL sans cookie de login).
3. Dans l'onglet **Files** du Space, clique **Add file → Upload files** et importe simplement :
   - `Dockerfile` (à la racine de ce dépôt)
   - Le dossier `remux-server/start_remuxer.py`
   - Le dossier `docs/`
   *(ou connecte directement ton dépôt GitHub `b8df8ty7fw-art/PirateFlix`)*
4. Une fois le badge passé au vert (**Running**), ton URL HTTPS permanente est :
   `https://<ton-pseudo>-pinceflix-hls.hf.space`
5. Colle cette URL une seule fois dans **PINCEFLIX → Réglages → Passerelle MKV → Safari** (ou ouvre directement `https://<ton-pseudo>-pinceflix-hls.hf.space` sur ton iPhone) :
   - **PC éteint 24h/24**, Wi-Fi ou 5G, **0 €**, lecture de **100 % des MKV + choix Audio (FR / Japonais) + Sous-titres & VoiceOver** !
