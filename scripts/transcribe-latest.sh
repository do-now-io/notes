#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# transcribe-latest.sh
# Transcrit le dernier fichier audio d'un dossier (via whisper.cpp)
# et dépose un .md avec frontmatter dans le dossier RAW du vault.
#
# Toute la config se surcharge par variable d'environnement.
# Voir le README pour la liste complète.
# ============================================================

# --- CONFIG (surcharger via env ou éditer les défauts) -------

# Dossier où arrivent les enregistrements (OBS, dictaphone, etc.)
AUDIO_DIR="${AUDIO_DIR:-$HOME/Documents/Audios}"

# Dossier de sortie (la couche raw/ de ton vault de notes)
OUTPUT_DIR="${OUTPUT_DIR:-$HOME/Notes/raw/audios}"

# Binaire et modèle whisper.cpp
WHISPER_BIN="${WHISPER_BIN:-$HOME/Projects/whisper.cpp/build/bin/whisper-cli}"
WHISPER_MODEL="${WHISPER_MODEL:-$HOME/Projects/whisper.cpp/models/ggml-large-v3.bin}"

# Langue de transcription (fr, en, auto)
WHISPER_LANG="${WHISPER_LANG:-fr}"

# Découpe en chunks (en secondes)
CHUNK_DURATION="${CHUNK_DURATION:-360}"  # 6 minutes par chunk
CHUNK_OVERLAP="${CHUNK_OVERLAP:-5}"      # chevauchement pour ne pas couper une phrase

# --- VÉRIFICATIONS -------------------------------------------

for bin in ffmpeg ffprobe; do
  if ! command -v "$bin" &>/dev/null; then
    echo "❌ $bin introuvable — installe-le (ex: brew install ffmpeg)"
    exit 1
  fi
done

if [ ! -d "$AUDIO_DIR" ]; then
  echo "❌ Dossier audio introuvable : $AUDIO_DIR"
  exit 1
fi

if [ ! -f "$WHISPER_BIN" ]; then
  echo "❌ whisper-cli introuvable : $WHISPER_BIN"
  echo "   → Compile whisper.cpp d'abord (voir README)"
  exit 1
fi

if [ ! -f "$WHISPER_MODEL" ]; then
  echo "❌ Modèle introuvable : $WHISPER_MODEL"
  echo "   → Lance : ./models/download-ggml-model.sh large-v3"
  exit 1
fi

# Crée le dossier de sortie si besoin
mkdir -p "$OUTPUT_DIR"

# --- TROUVER LE DERNIER FICHIER AUDIO ------------------------

LATEST=$(find "$AUDIO_DIR" -maxdepth 1 \
  -type f \( -iname "*.m4a" -o -iname "*.mp3" -o -iname "*.mp4" \
             -o -iname "*.wav" -o -iname "*.mkv" -o -iname "*.ogg" \
             -o -iname "*.flac" -o -iname "*.webm" \) \
  | sort -r \
  | head -1)

if [ -z "$LATEST" ]; then
  echo "❌ Aucun fichier audio trouvé dans $AUDIO_DIR"
  exit 1
fi

FILENAME=$(basename "$LATEST")
BASENAME="${FILENAME%.*}"
TIMESTAMP=$(date +%Y-%m-%d_%H%M)

echo "🎙  Fichier trouvé : $FILENAME"
echo "📂  Sortie dans   : $OUTPUT_DIR"

# --- CONVERSION WAV 16kHz MONO (requis par whisper.cpp) ------

TMP_DIR=$(mktemp -d /tmp/whisper-chunks.XXXXXX)
TMP_WAV="$TMP_DIR/full.wav"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "🔄  Conversion en WAV 16kHz mono..."
ffmpeg -i "$LATEST" -ar 16000 -ac 1 -c:a pcm_s16le "$TMP_WAV" -y -loglevel error

# --- DÉCOUPE EN CHUNKS ---------------------------------------

# Durée totale en secondes
TOTAL_SECONDS=$(ffprobe -v error -show_entries format=duration \
  -of default=noprint_wrappers=1:nokey=1 "$TMP_WAV" | cut -d. -f1)

NUM_CHUNKS=$(( (TOTAL_SECONDS + CHUNK_DURATION - 1) / CHUNK_DURATION ))

echo "✂️  Découpe en $NUM_CHUNKS chunks de $((CHUNK_DURATION / 60)) min (durée totale: $((TOTAL_SECONDS / 60))min)"

CHUNK_INDEX=0
START=0
while [ "$START" -lt "$TOTAL_SECONDS" ]; do
  CHUNK_FILE="$TMP_DIR/chunk_$(printf '%03d' $CHUNK_INDEX).wav"

  ffmpeg -i "$TMP_WAV" \
    -ss "$START" \
    -t "$((CHUNK_DURATION + CHUNK_OVERLAP))" \
    -c:a pcm_s16le \
    "$CHUNK_FILE" -y -loglevel error

  CHUNK_INDEX=$((CHUNK_INDEX + 1))
  START=$((START + CHUNK_DURATION))
done

echo "✂️  $CHUNK_INDEX chunks créés"

# --- TRANSCRIPTION WHISPER PAR CHUNK -------------------------

echo "🧠  Transcription en cours (modèle $(basename "$WHISPER_MODEL"), langue: $WHISPER_LANG)..."
echo "   ⏳ $CHUNK_INDEX chunks à transcrire..."

START_TIME=$(date +%s)

FULL_TRANSCRIPT=""
for CHUNK_FILE in "$TMP_DIR"/chunk_*.wav; do
  CHUNK_NAME=$(basename "$CHUNK_FILE" .wav)
  CHUNK_NUM="${CHUNK_NAME#chunk_}"
  CHUNK_OUT="$TMP_DIR/$CHUNK_NAME"

  echo "   📝 Chunk $((10#$CHUNK_NUM + 1))/$CHUNK_INDEX..."

  "$WHISPER_BIN" \
    -m "$WHISPER_MODEL" \
    -f "$CHUNK_FILE" \
    -l "$WHISPER_LANG" \
    -otxt \
    -of "$CHUNK_OUT"

  # Concatène avec un saut de ligne
  if [ -f "${CHUNK_OUT}.txt" ]; then
    FULL_TRANSCRIPT+=$(cat "${CHUNK_OUT}.txt")
    FULL_TRANSCRIPT+=$'\n'
  fi
done

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

echo "✅  Transcription terminée en ${DURATION}s ($CHUNK_INDEX chunks)"

# --- GÉNÉRATION DU MARKDOWN AVEC FRONTMATTER -----------------

MD_FILE="$OUTPUT_DIR/${TIMESTAMP}_${BASENAME}.md"
TRANSCRIPTION="$FULL_TRANSCRIPT"

# Durée de l'audio source
AUDIO_DURATION=$(ffprobe -v error -show_entries format=duration \
  -of default=noprint_wrappers=1:nokey=1 "$LATEST" 2>/dev/null \
  | cut -d. -f1)

if [ -n "$AUDIO_DURATION" ]; then
  AUDIO_DURATION_FMT="$(( AUDIO_DURATION / 3600 ))h$(( (AUDIO_DURATION % 3600) / 60 ))m"
else
  AUDIO_DURATION_FMT="unknown"
fi

cat > "$MD_FILE" <<EOF
---
type: meeting
date: $(date +%Y-%m-%d)
source_audio: ${FILENAME}
audio_duration: ${AUDIO_DURATION_FMT}
transcribed_at: $(date -Iseconds)
model: $(basename "$WHISPER_MODEL")
language: ${WHISPER_LANG}
---

# Contexte
<!-- À compléter après la réunion -->
<!-- Participants :  -->
<!-- Sujet :  -->
<!-- Décisions clés :  -->
<!-- Actions :  -->

# Transcription

${TRANSCRIPTION}
EOF

echo ""
echo "=========================================="
echo "✅  Terminé !"
echo "📄  Fichier : $MD_FILE"
echo "🎙  Source  : $FILENAME"
echo "⏱   Durée audio : $AUDIO_DURATION_FMT"
echo "🧠  Transcrit en : ${DURATION}s"
echo "=========================================="
