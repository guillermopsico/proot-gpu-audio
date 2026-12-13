#!/data/data/com.termux/files/usr/bin/sh
# audio-watch.sh  -- watcher liviano del audio para el proot Debian (Galaxy S25 FE; cualquier smartphone Android)
# Mantiene vivo el PulseAudio de Termux con:
#   - sink de Android (AAudio)        -> para que SALGA sonido
#   - module-native-protocol-tcp 4713 -> para que el proot (VLC, Firefox, etc.) lo alcance
# Tras cada reinicio o "se cerró todo", el pulse de Termux arranca pelado y hay que
# recargarle esas dos cosas; este watcher lo detecta y lo repara solo.
#
# CORRE EN TERMUX NATIVO (uid del teléfono), NO dentro del proot: el binario pulseaudio
# de Termux no se puede ejecutar bien desde el proot-root.
#
# Uso manual:   sh ~/bin/audio-watch.sh &
# Arranque:     se autolanza por ~/.termux/boot/20-audio-watch (Termux:Boot)
# Parar:        matar por PID (NO 'pkill -f audio-watch.sh': se mata solo si el PATRON
#               aparece en otro comando; usar 'pkill -f audio-watc[h].sh').
#
# Liviano: chequeos baratos con TIMEOUT cada 20 s, y SÓLO actúa cuando falta algo.
#
# 2026-12-13: endurecido para el caso "pulse COLGADO" (proceso vivo pero pactl no
# responde -> antes trababa el loop y pulseaudio --start era no-op). Ahora todo pactl
# lleva timeout, y si el proceso existe pero no responde se lo mata antes de relevantar.

PORT=4713
SINK_MOD=module-aaudio-sink          # si AAudio suena mal, cambiar por module-sles-sink
INTERVAL=20
PCTL_T=4                             # timeout (s) para que un pulse colgado no trabe el loop

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') audio-watch: $*"; }

# pactl con timeout: si el server está colgado, falla rápido en vez de bloquear.
pc() { timeout "$PCTL_T" pactl "$@"; }

proc_up()  { pgrep -x pulseaudio >/dev/null 2>&1; }          # ¿hay proceso pulseaudio?
running()  { pc info >/dev/null 2>&1; }                      # ¿responde?
has_sink() { pc list short sinks   2>/dev/null | grep -q aaudio; }
has_tcp()  { pc list short modules 2>/dev/null | grep -q module-native-protocol-tcp; }

kill_hung() {
  # Proceso vivo pero sin responder (colgado): matarlo para poder relevantar limpio.
  log "pulse colgado -> lo mato"
  pkill -x pulseaudio 2>/dev/null
  sleep 2
  pkill -9 -x pulseaudio 2>/dev/null
  sleep 1
}

repair() {
  # Si hay proceso pero no responde, es un pulse colgado: matarlo primero.
  if proc_up && ! running; then
    kill_hung
  fi
  running || { pulseaudio --start --exit-idle-time=-1 2>/dev/null; sleep 1; }
  has_sink || { pc load-module "$SINK_MOD" >/dev/null 2>&1 && log "sink $SINK_MOD cargado"; }
  has_tcp  || { pc load-module module-native-protocol-tcp \
                  auth-ip-acl=127.0.0.1 auth-anonymous=1 port="$PORT" >/dev/null 2>&1 \
                && log "TCP $PORT cargado"; }
}

log "iniciado"
repair
while :; do
  if ( proc_up && ! running ) || ! running || ! has_sink || ! has_tcp; then
    log "audio incompleto -> reparando"
    repair
  fi
  sleep "$INTERVAL"
done
