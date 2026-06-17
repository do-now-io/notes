# Audio → Wiki — pipeline de transcription & analyse

Deux scripts shell qui transforment un enregistrement audio (réunion, mémo vocal…)
en note structurée dans un vault de notes, le tout en local :

1. **`transcribe-latest.sh`** — transcrit le dernier fichier audio d'un dossier avec
   [whisper.cpp](https://github.com/ggerganov/whisper.cpp) et dépose un Markdown
   (avec frontmatter) dans la couche `raw/` du vault.
2. **`analyze-meeting.sh`** — lance Claude Code en mode headless pour lire cette
   transcription, la compiler dans le wiki (`/ingest`) et faire remonter les tâches.

Pensés pour le [Second Brain Kit](../README.md) (vault Obsidian + Claude Code),
mais les deux scripts fonctionnent avec n'importe quelle arborescence de notes.

```
audio.m4a ──[transcribe-latest.sh]──> raw/audios/2026-06-17_audio.md ──[analyze-meeting.sh]──> wiki/
```

## Prérequis

| Outil | Pour quoi | Installation |
| ----- | --------- | ------------ |
| [ffmpeg](https://ffmpeg.org/) (+ `ffprobe`) | conversion/découpe audio | `brew install ffmpeg` |
| [whisper.cpp](https://github.com/ggerganov/whisper.cpp) | transcription locale | voir ci-dessous |
| [Claude Code CLI](https://docs.claude.com/en/docs/claude-code) | analyse → wiki | `npm install -g @anthropic-ai/claude-code` |

> `transcribe-latest.sh` n'a besoin que de ffmpeg + whisper.cpp.
> `analyze-meeting.sh` n'a besoin que de Claude Code.
> Les notifications de fin (`osascript`) sont spécifiques à macOS et échouent
> silencieusement ailleurs.

### Installer whisper.cpp

```bash
git clone https://github.com/ggerganov/whisper.cpp
cd whisper.cpp
cmake -B build && cmake --build build --config Release   # produit build/bin/whisper-cli
./models/download-ggml-model.sh large-v3                 # télécharge le modèle
```

## Configuration

Aucune info n'est codée en dur : chaque script lit ses chemins depuis des **variables
d'environnement**, avec des défauts basés sur `$HOME`. Tu peux soit éditer les défauts
en tête de fichier, soit exporter les variables (ex. dans `~/.zshrc` ou un `.env` que
tu sources avant de lancer).

### `transcribe-latest.sh`

| Variable | Défaut | Rôle |
| -------- | ------ | ---- |
| `AUDIO_DIR` | `$HOME/Documents/Audios` | Dossier surveillé pour les enregistrements |
| `OUTPUT_DIR` | `$HOME/Notes/raw/audios` | Où déposer le `.md` transcrit (couche `raw/`) |
| `WHISPER_BIN` | `$HOME/Projects/whisper.cpp/build/bin/whisper-cli` | Binaire whisper.cpp compilé |
| `WHISPER_MODEL` | `$HOME/Projects/whisper.cpp/models/ggml-large-v3.bin` | Modèle GGML |
| `WHISPER_LANG` | `fr` | Langue (`fr`, `en`, `auto`…) |
| `CHUNK_DURATION` | `360` | Taille des chunks en secondes (6 min) |
| `CHUNK_OVERLAP` | `5` | Chevauchement entre chunks, en secondes |

### `analyze-meeting.sh`

| Variable | Défaut | Rôle |
| -------- | ------ | ---- |
| `NOTES_DIR` | `$HOME/Notes` | Racine du vault (dossier de travail de Claude) |
| `RAW_DIR` | `$NOTES_DIR/raw/audios` | Où chercher la dernière transcription |
| `MAX_TURNS` | `25` | Limite de tours Claude (garde-fou anti-boucle) |
| `LOG_DIR` | `$HOME/.local/log` | Dossier des logs et rapports |

## Utilisation

```bash
chmod +x transcribe-latest.sh analyze-meeting.sh   # une seule fois
```

### 1. Transcrire

```bash
./transcribe-latest.sh
```

Prend le fichier audio le plus récent de `AUDIO_DIR` (m4a, mp3, mp4, wav, mkv, ogg,
flac, webm), le convertit en WAV 16 kHz mono, le découpe en chunks, transcrit chaque
chunk avec whisper.cpp, puis écrit un Markdown dans `OUTPUT_DIR` :

```
raw/audios/2026-06-17_1430_ma-reunion.md
```

Avec un frontmatter prérempli (`type`, `date`, `source_audio`, `audio_duration`,
`model`, `language`) et un bloc « Contexte » à compléter à la main.

### 2. Analyser → wiki

```bash
./analyze-meeting.sh                    # dernière transcription de RAW_DIR
./analyze-meeting.sh chemin/vers/note.md  # une transcription précise
```

Lance Claude Code en headless dans `NOTES_DIR`, lui demande d'appliquer les directives
du `CLAUDE.md` du vault, d'exécuter `/ingest` sur la transcription, de structurer un
compte-rendu et de faire remonter les tâches. Le rapport complet est sauvegardé dans
`LOG_DIR/meeting-analysis-<date>.txt`.

> Le prompt suppose que ton vault contient un `CLAUDE.md` et une commande `/ingest`
> (fournis par le Second Brain Kit). Adapte-le dans le script si ton setup diffère.

### Enchaîner les deux

```bash
./transcribe-latest.sh && ./analyze-meeting.sh
```

## Personnalisation rapide

- **Autre langue** : `WHISPER_LANG=en ./transcribe-latest.sh`
- **Modèle plus léger/rapide** : pointe `WHISPER_MODEL` vers `ggml-base.bin` ou
  `ggml-small.bin` (qualité moindre, mais bien plus rapide).
- **Chunks plus longs** : augmente `CHUNK_DURATION` (whisper.cpp gère de longs audios,
  le découpage sert surtout à voir la progression et limiter la RAM).
- **Sans Claude Code** : `transcribe-latest.sh` est autonome, garde juste celui-là.

## Licence

Voir [LICENSE](../LICENSE) à la racine du dépôt.
