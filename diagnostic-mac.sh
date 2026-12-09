#!/bin/bash
# Diagnostic Sovo pour Mac : vérifie tout, répare ce qui peut l'être, ouvre les bons
# réglages pour le reste. Lancement (une ligne dans le Terminal) :
#   curl -fsSL https://raw.githubusercontent.com/Yoanmot/sovo/main/diagnostic-mac.sh | bash
# Copie publiée dans le dépôt public Yoanmot/sovo : republier après chaque modif.
#
# Les autorisations sont lues dans le journal de Sovo (~/Library/Logs/Sovo.log) après
# un redémarrage de l'app : macOS ne laisse pas un script lire celles d'une autre app.

set -u
BUNDLE_ID="com.yoanmottier.WhisperflowClone"
APP="${SOVO_APP:-/Applications/Sovo.app}"
LOG="${SOVO_LOG:-$HOME/Library/Logs/Sovo.log}"
MODELS_DIR="$HOME/Documents/huggingface/models/argmaxinc/whisperkit-coreml"
DOWNLOAD_URL="https://github.com/Yoanmot/sovo/releases/latest/download/Sovo-Mac.zip"
LATEST_VERSION="1.4"   # à mettre à jour à chaque nouvelle release Mac
REPORT="${TMPDIR:-/tmp}/sovo-diagnostic.txt"
PROBLEMS=()

if [ -t 1 ]; then
  G=$'\033[32m'; R=$'\033[31m'; Y=$'\033[33m'; B=$'\033[1m'; N=$'\033[0m'
else
  G=""; R=""; Y=""; B=""; N=""
fi
ok()    { echo "  ${G}✔${N} $1"; }
ko()    { echo "  ${R}✘${N} $1"; PROBLEMS+=("$1"); }
warn()  { echo "  ${Y}!${N} $1"; }
info()  { echo "    $1"; }
title() { echo; echo "${B}$1${N}"; }
# Sous `curl | bash`, l'entrée standard est le script : on lit le clavier sur /dev/tty.
pause() { printf "    %s" "${1:-Appuie sur Entrée pour continuer.}"; read -r _ < /dev/tty 2>/dev/null || echo; }
ask_yes() {
  local a=""
  printf "    %s (o/n) " "$1"
  read -r a < /dev/tty 2>/dev/null || a="o"
  case "$a" in n|N|non|Non) return 1 ;; *) return 0 ;; esac
}

# Section du journal écrite depuis le dernier lancement de Sovo.
log_since_launch() {
  [ -f "$LOG" ] || return 0
  local start
  start=$(grep -n "===== Sovo launched" "$LOG" | tail -1 | cut -d: -f1)
  [ -n "$start" ] || return 0
  tail -n +"$start" "$LOG"
}

# État d'une autorisation d'après le journal : granted / missing / pending / unknown.
perm_accessibility() {
  local s; s=$(log_since_launch)
  if echo "$s" | grep -q "accessibility granted at startup: true\|Accessibility granted after"; then echo granted
  elif echo "$s" | grep -q "accessibility granted at startup: false"; then echo missing
  else echo unknown; fi
}
perm_input_monitoring() {
  local s; s=$(log_since_launch)
  if ! echo "$s" | grep -q "register() — accessibility granted"; then echo unknown
  elif echo "$s" | grep -q "Input Monitoring not granted"; then echo missing
  else echo granted; fi
}
perm_microphone() {
  local s; s=$(log_since_launch)
  if echo "$s" | grep -q "Mic access already authorized\|Mic access granted"; then echo granted
  elif echo "$s" | grep -q "Mic access DENIED\|Mic access denied\|Mic access restricted"; then echo missing
  elif echo "$s" | grep -q "Requesting mic access"; then echo pending
  else echo unknown; fi
}

launch_count() {
  local n; n=$(grep -c "===== Sovo launched" "$LOG" 2>/dev/null); echo "${n:-0}"
}

# Quitte Sovo, attend qu'il soit vraiment fermé, le rouvre, et attend que le NOUVEAU
# lancement ait écrit son journal (sinon on lirait les autorisations de l'ancien).
relaunch_sovo() {
  local before i attempt
  before=$(launch_count)
  pkill -x Sovo 2>/dev/null
  for i in $(seq 1 20); do pgrep -x Sovo >/dev/null || break; sleep 0.25; done
  pkill -9 -x Sovo 2>/dev/null; sleep 0.5
  for attempt in 1 2 3; do
    open "$APP" 2>/dev/null
    for i in $(seq 1 20); do
      sleep 0.5
      if [ "$(launch_count)" != "$before" ] && pgrep -x Sovo >/dev/null && [ "$(perm_input_monitoring)" != unknown ]; then
        # La ligne du micro arrive un peu après : l'attendre, sinon « refusé » à tort.
        local j; for j in $(seq 1 20); do [ "$(perm_microphone)" != unknown ] && break; sleep 0.5; done
        return 0
      fi
    done
  done
  return 1
}

# Sovo doit tourner. Fermé sans plantage (macOS le ferme quand on active
# « Surveillance de l'entrée ») : on le relance. Planté : code 1.
ensure_running() {
  pgrep -x Sovo >/dev/null && return 0
  if log_since_launch | grep -q "Terminating app"; then return 1; fi
  info "Sovo a été fermé (macOS le fait parfois après une autorisation) : je le relance."
  relaunch_sovo
}

selected_model() {
  local m
  m=$(defaults read "$BUNDLE_ID" selectedModel 2>/dev/null)
  echo "${m:-openai_whisper-medium}"
}

model_complete() {
  local dir="$MODELS_DIR/$1" f
  for f in AudioEncoder.mlmodelc/coremldata.bin AudioEncoder.mlmodelc/weights/weight.bin \
           TextDecoder.mlmodelc/coremldata.bin TextDecoder.mlmodelc/weights/weight.bin \
           MelSpectrogram.mlmodelc/coremldata.bin MelSpectrogram.mlmodelc/weights/weight.bin \
           config.json generation_config.json; do
    [ -s "$dir/$f" ] || return 1
  done
  return 0
}

# Raison du dernier plantage, lue dans le journal (message d'exception d'Apple).
crash_reason() {
  local r
  r=$(log_since_launch | grep "Terminating app" | tail -1 | sed 's/.*reason: //' | cut -c1-250)
  echo "${r:-raison inconnue}"
}

# Vérifie les trois autorisations dans le journal, ouvre le réglage de chaque manque,
# relance Sovo et revérifie (remise à zéro tccutil au 2e échec).
check_permissions() {
  local round state_ax state_im state_mic changed
  for round in 1 2 3; do
    if [ "$(perm_microphone)" = pending ]; then
      warn "macOS te demande l'accès au micro pour Sovo : clique « Autoriser »."
      local i; for i in $(seq 1 60); do [ "$(perm_microphone)" != pending ] && break; sleep 1; done
    fi
    state_ax=$(perm_accessibility); state_im=$(perm_input_monitoring); state_mic=$(perm_microphone)
    [ "$state_ax" = granted ] && [ "$state_im" = granted ] && [ "$state_mic" = granted ] && break

    changed=0
    if [ "$state_ax" != granted ]; then
      warn "Accessibilité manquante (sert à écrire le texte à ta place)."
      [ "$round" -ge 2 ] && tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1
      open_pane "Privacy_Accessibility"
      info "J'ai ouvert le bon réglage : active l'interrupteur à côté de Sovo."
      info "Sovo n'est pas dans la liste ? Clique sur + en bas, choisis Sovo dans Applications."
      pause "Une fois activé, appuie sur Entrée."; changed=1
    fi
    if [ "$state_im" != granted ]; then
      warn "Surveillance de l'entrée manquante (sert à entendre la touche Fn)."
      [ "$round" -ge 2 ] && tccutil reset ListenEvent "$BUNDLE_ID" >/dev/null 2>&1
      open_pane "Privacy_ListenEvent"
      info "J'ai ouvert le bon réglage : active l'interrupteur à côté de Sovo."
      info "Sovo n'est pas dans la liste ? Clique sur + en bas, choisis Sovo dans Applications."
      info "Si macOS propose « Quitter et rouvrir », clique dessus : c'est normal, je vérifie ensuite."
      pause "Une fois activé, appuie sur Entrée."; changed=1
    fi
    if [ "$state_mic" != granted ]; then
      warn "Micro refusé (sert à capter ta voix)."
      if [ "$round" -ge 2 ]; then
        tccutil reset Microphone "$BUNDLE_ID" >/dev/null 2>&1
        info "J'ai remis la demande à zéro : au redémarrage de Sovo, clique « Autoriser »."
      else
        open_pane "Privacy_Microphone"
        info "J'ai ouvert le bon réglage : active l'interrupteur à côté de Sovo."
        pause "Une fois activé, appuie sur Entrée."
      fi
      changed=1
    fi
    [ "$changed" = 1 ] || break
    echo "    Je redémarre Sovo pour vérifier…"
    relaunch_sovo >/dev/null
  done

  state_ax=$(perm_accessibility); state_im=$(perm_input_monitoring); state_mic=$(perm_microphone)
  [ "$state_ax" = granted ]  && ok "Accessibilité"           || ko "Accessibilité toujours manquante"
  [ "$state_im" = granted ]  && ok "Surveillance de l'entrée" || ko "Surveillance de l'entrée toujours manquante"
  [ "$state_mic" = granted ] && ok "Micro"                    || ko "Micro toujours refusé"
}

# Remet à zéro les trois autorisations de Sovo : macOS les redemande proprement.
reset_permissions() {
  local svc
  for svc in Accessibility ListenEvent Microphone; do
    tccutil reset "$svc" "$BUNDLE_ID" >/dev/null 2>&1
  done
}

open_pane() { open "x-apple.systempreferences:com.apple.preference.security?$1" 2>/dev/null; }

main() {
  echo "${B}Diagnostic Sovo${N} : je vérifie tout, je répare ce que je peux et je t'ouvre les bons réglages pour le reste."
  echo "Sovo va être redémarré pendant le diagnostic, c'est normal."

  # ---------------------------------------------------------------- 1. Mac
  title "1. Ton Mac"
  local osv major
  osv=$(sw_vers -productVersion); major=${osv%%.*}
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then
    ok "Puce Apple ($(sysctl -n machdep.cpu.brand_string 2>/dev/null))"
  else
    ko "Mac à processeur Intel : Sovo ne fonctionne que sur les Mac à puce Apple (M1 ou plus récent)."
    finish; return
  fi
  if [ "$major" -ge 14 ]; then ok "macOS $osv"
  else ko "macOS $osv : Sovo demande macOS 14 (Sonoma) ou plus récent. Mets ton Mac à jour puis relance ce diagnostic."; finish; return; fi

  # ---------------------------------------------------------------- 2. App
  title "2. L'application"
  if [ ! -d "$APP" ]; then
    local found
    found=$(mdfind "kMDItemCFBundleIdentifier == '$BUNDLE_ID'" 2>/dev/null | grep -v "AppTranslocation\|/Library/Developer\|/Build/Products" | head -1)
    if [ -n "$found" ]; then
      warn "Sovo est ici : $found, il doit être dans Applications."
      if ask_yes "Je le déplace dans Applications ?"; then
        pkill -x Sovo 2>/dev/null; sleep 1
        if mv "$found" "$APP" 2>/dev/null || sudo mv "$found" "$APP"; then ok "Sovo déplacé dans Applications"
        else ko "Impossible de déplacer Sovo : glisse-le toi-même dans Applications puis relance ce diagnostic."; finish; return; fi
      else
        ko "Sovo n'est pas dans Applications."; finish; return
      fi
    else
      ko "Sovo n'est pas installé. Je télécharge le zip : double-clique dessus, glisse Sovo.app dans Applications, puis relance ce diagnostic."
      open "$DOWNLOAD_URL"; finish; return
    fi
  else
    ok "Sovo est dans Applications (version $(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null))"
  fi

  local current; current=$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null)
  if [ "$current" != "$LATEST_VERSION" ] && [ -z "${SOVO_APP:-}" ]; then
    warn "Sovo $current est installé, la version $LATEST_VERSION corrige des bugs. Je la télécharge et je l'installe…"
    local tmpd; tmpd=$(mktemp -d)
    if curl -fsSL -o "$tmpd/Sovo.zip" "$DOWNLOAD_URL" && ditto -x -k "$tmpd/Sovo.zip" "$tmpd" && [ -d "$tmpd/Sovo.app" ]; then
      pkill -x Sovo 2>/dev/null; sleep 1
      if { rm -rf "$APP" && ditto "$tmpd/Sovo.app" "$APP"; } 2>/dev/null || { sudo rm -rf "$APP" && sudo ditto "$tmpd/Sovo.app" "$APP"; }; then
        ok "Sovo mis à jour en $LATEST_VERSION"
        if [ -z "${SOVO_NO_TCC_RESET:-}" ]; then
          reset_permissions
          warn "Nouvelle version : macOS doit réautoriser Sovo. J'ai remis ses autorisations à zéro."
          info "À l'étape suivante, je t'ouvre chaque réglage : tu n'as qu'à réactiver Sovo."
        fi
      else
        ko "Impossible d'installer la mise à jour : retélécharge Sovo et remplace-le dans Applications."; open "$DOWNLOAD_URL"; rm -rf "$tmpd"; finish; return
      fi
    else
      ko "Téléchargement de la mise à jour impossible : vérifie ta connexion Internet."; rm -rf "$tmpd"; finish; return
    fi
    rm -rf "$tmpd"
  fi

  if codesign --verify --deep --strict "$APP" 2>/dev/null; then ok "L'app est intacte"
  else ko "L'app est abîmée (téléchargement incomplet ?). Supprime Sovo de Applications, retélécharge-le, puis relance ce diagnostic."; open "$DOWNLOAD_URL"; finish; return; fi

  if xattr -p com.apple.quarantine "$APP" >/dev/null 2>&1; then
    if xattr -dr com.apple.quarantine "$APP" 2>/dev/null || sudo xattr -dr com.apple.quarantine "$APP"; then
      ok "Blocage de macOS retiré (c'est ce qui empêchait souvent Sovo de s'ouvrir)"
    else
      ko "Impossible de retirer le blocage de macOS."
    fi
  else
    ok "Pas de blocage macOS"
  fi

  # ---------------------------------------------------------------- 3. Lancement + autorisations
  title "3. Lancement et autorisations"
  if relaunch_sovo; then ok "Sovo tourne"
  else
    ko "Sovo ne démarre pas. Réglages Système > Confidentialité et sécurité, tout en bas : clique « Ouvrir quand même » si tu vois Sovo, puis relance ce diagnostic."
    open_pane "Privacy_Security"; finish; return
  fi

  check_permissions

  # ---------------------------------------------------------------- 4. Modèle
  title "4. Modèle de transcription"
  local model; model=$(selected_model)
  info "(Si macOS demande que Terminal accède au dossier Documents, clique « Autoriser » : le modèle est rangé là.)"
  if model_complete "$model"; then
    ok "Modèle ${model#openai_whisper-} téléchargé ($(du -sh "$MODELS_DIR/$model" 2>/dev/null | cut -f1))"
  else
    local free_gb; free_gb=$(df -g "$HOME" | awk 'NR==2 {print $4}')
    if [ "${free_gb:-0}" -lt 3 ]; then ko "Plus que ${free_gb} Go libres : il en faut environ 3 pour le modèle. Fais de la place puis relance ce diagnostic."; fi
    if curl -fsI -m 10 https://huggingface.co >/dev/null 2>&1; then ok "Connexion au serveur du modèle"
    else ko "Le serveur du modèle (huggingface.co) est injoignable : vérifie ta connexion Internet ou ton VPN."; fi
    warn "Modèle pas encore complet : Sovo le télécharge (1,5 Go), puis le prépare pour ta puce (plusieurs minutes)."
  fi

  # Attente du chargement du modèle par Sovo (lancé au démarrage).
  local t=0 s size
  while :; do
    s=$(log_since_launch)
    if ! ensure_running; then
      ko "Sovo s'est arrêté brutalement (plantage) : $(crash_reason)"
      break
    fi
    if echo "$s" | grep -q "Loaded model"; then ok "Modèle chargé par Sovo : prêt à dicter"; break; fi
    if echo "$s" | grep -q "Load failed"; then
      ko "Sovo n'a pas réussi à charger le modèle : $(echo "$s" | grep "Load failed" | tail -1 | cut -c1-200)"
      if ! model_complete "$model" && [ -d "$MODELS_DIR/$model" ]; then
        if ask_yes "Le téléchargement est incomplet. Je le supprime et je relance Sovo pour repartir de zéro ?"; then
          pkill -x Sovo; sleep 1; rm -rf "$MODELS_DIR/$model"
          relaunch_sovo >/dev/null; t=0; PROBLEMS=("${PROBLEMS[@]:0:${#PROBLEMS[@]}-1}"); continue
        fi
      fi
      break
    fi
    if [ $((t % 10)) -eq 0 ]; then
      size=$(du -sh "$MODELS_DIR/$model" 2>/dev/null | cut -f1)
      info "Chargement en cours… (${size:-0} sur environ 1,5 Go, ${t}s) : laisse tourner, Ctrl+C pour arrêter."
    fi
    if [ "$t" -ge 1500 ]; then ko "Le modèle n'est toujours pas prêt après 25 minutes."; break; fi
    sleep 2; t=$((t + 2))
  done

  # ---------------------------------------------------------------- 5. Touche Fn
  title "5. Touche Fn"
  local fn; fn=$(defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null)
  if [ "${fn:-1}" = "0" ]; then ok "Fn ne déclenche rien d'autre dans macOS"
  else
    warn "Fn ouvre encore autre chose (emojis, dictée Apple ou changement de langue)."
    open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension" 2>/dev/null
    info "J'ai ouvert Clavier : « Appuyer sur la touche 🌐 pour » > « Ne rien faire »."
    pause "Une fois réglé, appuie sur Entrée."
    fn=$(defaults read com.apple.HIToolbox AppleFnUsageType 2>/dev/null)
    [ "${fn:-1}" = "0" ] && ok "Réglage Fn corrigé" || ko "Fn déclenche toujours autre chose (Clavier > touche 🌐 > Ne rien faire)."
  fi
  info "Fn doit être celle du clavier du Mac : beaucoup de claviers externes n'en ont pas."
  info "L'icône de Sovo est en haut à droite de l'écran, pas dans le Dock. Pas visible ?"
  info "Elle peut être cachée derrière l'encoche : maintiens Cmd et glisse d'autres icônes hors de la barre."

  # ---------------------------------------------------------------- 6. Essai réel
  if [ ${#PROBLEMS[@]} -eq 0 ] && [ -e /dev/tty ] && [ -z "${SOVO_DIAG_AUTO:-}" ]; then
    title "6. Essai réel"
    ensure_running >/dev/null
    info "Ouvre Notes (ou n'importe quel champ texte), clique dedans,"
    info "maintiens Fn, dis une phrase, relâche. J'attends 60 secondes."
    local attempt result
    for attempt in 1 2; do
      fn_test; result=$?
      [ "$result" = 2 ] || break
      [ "$attempt" = 1 ] || { ko "Sovo n'a pas entendu la touche Fn (clavier externe sans Fn ? réglage Clavier ?)."; break; }
      warn "Sovo n'a pas entendu la touche Fn."
      if ask_yes "Souvent, macOS garde une autorisation périmée. Je les remets à zéro et on réessaie ?"; then
        reset_permissions
        relaunch_sovo >/dev/null
        check_permissions
        info "On réessaie : clique dans Notes, maintiens Fn, dis une phrase, relâche."
      else
        ko "Sovo n'a pas entendu la touche Fn (clavier externe sans Fn ? réglage Clavier ?)."; break
      fi
    done
  fi

  finish
}

# Essai réel : 0 = dictée réussie ou problème déjà signalé, 2 = Fn jamais reçu.
fn_test() {
  local before s t=0 pressed=0 last
  before=$(log_since_launch | grep -c "Done in\|Recording too short")
  while [ "$t" -lt 60 ]; do
    s=$(log_since_launch)
    echo "$s" | grep -q "\[Audio\] start()" && pressed=1
    if ! pgrep -x Sovo >/dev/null; then
      if ! ensure_running; then ko "Sovo a planté pendant l'essai : $(crash_reason)"; return 0; fi
      before=$(log_since_launch | grep -c "Done in\\|Recording too short"); t=0
      info "Sovo est relancé : refais l'essai (maintiens Fn, parle, relâche)."
      continue
    fi
    if [ "$(echo "$s" | grep -c "Done in\|Recording too short")" -gt "$before" ]; then
      last=$(echo "$s" | grep "Done in\|Recording too short" | tail -1)
      if echo "$last" | grep -q "Done in"; then ok "Dictée réussie : ${last#*→ }"
      else ko "Sovo a entendu Fn mais pas ta voix (enregistrement trop court ou silencieux) : vérifie le micro. $(echo "$s" | grep "Engine start failed\|Capture session\|installTap" | tail -2 | cut -c1-160 | tr '\n' ' ')"; fi
      return 0
    fi
    sleep 1; t=$((t + 1))
  done
  if [ "$pressed" = 1 ]; then ko "Sovo a enregistré mais la transcription n'est pas revenue."; return 0; fi
  return 2
}

finish() {
  {
    echo "Diagnostic Sovo $(date)"
    echo "macOS $(sw_vers -productVersion) / $(sysctl -n machdep.cpu.brand_string 2>/dev/null) / $(uname -m)"
    echo "App : $(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo absente)"
    echo "Problèmes : ${#PROBLEMS[@]}"
    local p; for p in "${PROBLEMS[@]+"${PROBLEMS[@]}"}"; do echo "- $p"; done
    echo; echo "--- Plantages ---"
    grep -h "Terminating app\|reason:" "$LOG" 2>/dev/null | tail -3
    echo; echo "--- Journal (80 dernières lignes, piles d'appels retirées) ---"
    grep -v "^ *[0-9][0-9]*  *[A-Za-z]\|^(\|^)" "$LOG" 2>/dev/null | tail -80
  } > "$REPORT"
  pbcopy < "$REPORT" 2>/dev/null

  echo
  if [ ${#PROBLEMS[@]} -eq 0 ]; then
    echo "${G}${B}Tout est bon.${N} Maintiens Fn, parle, relâche : le texte s'écrit là où est ton curseur."
  else
    echo "${R}${B}${#PROBLEMS[@]} problème(s) restant(s) :${N}"
    local p; for p in "${PROBLEMS[@]}"; do echo "  - $p"; done
    echo
    echo "Le rapport complet est copié dans ton presse-papier : colle-le (Cmd+V) dans un message à Yoan."
  fi
}

[ -n "${SOVO_DIAG_LIB:-}" ] || main
