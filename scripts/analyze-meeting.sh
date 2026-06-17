#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# analyze-meeting.sh
# Lance Claude Code en headless (-p) pour analyser une
# transcription et l'intégrer dans le wiki de notes.
#
# Usage :
#   ./analyze-meeting.sh                  # dernière transcription
#   ./analyze-meeting.sh fichier.md       # transcription spécifique
#
# Toute la config se surcharge par variable d'environnement.
# Voir le README pour la liste complète.
# ============================================================

# --- CONFIG (surcharger via env ou éditer les défauts) -------

# Dossier racine des notes (là où Claude gère le wiki)
NOTES_DIR="${NOTES_DIR:-$HOME/Notes}"

# Dossier des transcriptions brutes
RAW_DIR="${RAW_DIR:-$NOTES_DIR/raw/audios}"

# Limite de tours pour éviter les boucles infinies
MAX_TURNS="${MAX_TURNS:-25}"

# Log
LOG_DIR="${LOG_DIR:-$HOME/.local/log}"
LOG_FILE="$LOG_DIR/analyze-meeting.log"
mkdir -p "$LOG_DIR"

# --- FONCTIONS -----------------------------------------------

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

# --- TROUVER LA TRANSCRIPTION --------------------------------

if [ -n "${1:-}" ]; then
  # Fichier passé en argument
  TRANSCRIPTION="$1"
  if [ ! -f "$TRANSCRIPTION" ]; then
    log "❌ Fichier introuvable : $TRANSCRIPTION"
    exit 1
  fi
else
  # Dernière transcription dans RAW
  TRANSCRIPTION=$(find "$RAW_DIR" -maxdepth 1 -name "*.md" -type f | sort -r | head -1)
  if [ -z "$TRANSCRIPTION" ]; then
    log "❌ Aucune transcription trouvée dans $RAW_DIR"
    exit 1
  fi
fi

FILENAME=$(basename "$TRANSCRIPTION")
log "📄 Transcription : $FILENAME"

# --- VÉRIFICATIONS -------------------------------------------

if ! command -v claude &>/dev/null; then
  log "❌ Claude Code CLI non installé"
  log "   → npm install -g @anthropic-ai/claude-code"
  exit 1
fi

# --- PROMPT POUR CLAUDE --------------------------------------

PROMPT="Applique les directives du CLAUDE.md de ce vault. Analyse la transcription située dans : $TRANSCRIPTION

Lance le workflow /ingest pour l'intégrer au wiki. Structure un compte-rendu avec les points clés abordés et les décisions prises. Si tu identifies des tâches, fais-les remonter."

# --- LANCEMENT CLAUDE HEADLESS -------------------------------

log "🧠 Lancement de Claude Code en mode headless..."
log "   Dossier de travail : $NOTES_DIR"

START_TIME=$(date +%s)

# Lance Claude dans le contexte du dossier Notes
# --allowedTools : autorise lecture, écriture, et bash (ls, find, etc.)
# --max-turns : limite pour éviter les boucles infinies
OUTPUT=$(cd "$NOTES_DIR" && claude -p "$PROMPT" \
  --allowedTools "Read,Edit,Write,Bash(ls *),Bash(find *),Bash(cat *),Bash(head *),Bash(tree *),Bash(mkdir *)" \
  --max-turns "$MAX_TURNS" \
  --output-format text \
  2>&1) || true

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

# --- LOG & NOTIFICATION --------------------------------------

log "✅ Analyse terminée en ${DURATION}s"

# Sauvegarde le rapport complet de Claude
REPORT_FILE="$LOG_DIR/meeting-analysis-$(date +%Y-%m-%d_%H%M).txt"
echo "$OUTPUT" > "$REPORT_FILE"
log "📋 Rapport complet : $REPORT_FILE"

# Affiche le résultat
echo ""
echo "=========================================="
echo "  ANALYSE DE RÉUNION — $(date +%Y-%m-%d)"
echo "=========================================="
echo ""
echo "$OUTPUT"
echo ""
echo "=========================================="
echo "⏱  Durée : ${DURATION}s"
echo "📄 Source : $FILENAME"
echo "📋 Log   : $REPORT_FILE"
echo "=========================================="

# Notification macOS (silencieuse si osascript absent, ex: Linux)
osascript -e "display notification \"Analyse terminée pour $FILENAME\" with title \"Meeting → Wiki\" sound name \"Glass\"" 2>/dev/null || true
