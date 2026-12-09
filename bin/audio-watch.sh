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
# Parar:        pkill -f audio-watch.sh
#
# Liviano: 3 chequeos baratos (pulseaudio --check + 2 greps de pactl) cada 20 s,
# y SÓLO actúa cuando falta algo. Un solo proceso, sin dependencias.

PORT=4713
SINK_MOD=module-aaudio-sink          # si AAudio suena mal, cambiar por module-sles-sink
INTERVAL=20

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') audio-watch: $*"; }

running() { pactl info >/dev/null 2>&1; }
has_sink() { pactl list short sinks   2>/dev/null | grep -q aaudio; }
has_tcp()  { pactl list short modules 2>/dev/null | grep -q module-native-protocol-tcp; }

repair() {
  running || { pulseaudio --start --exit-idle-time=-1 2>/dev/null; sleep 1; }
  has_sink || { pactl load-module "$SINK_MOD" >/dev/null 2>&1 && log "sink $SINK_MOD cargado"; }
  has_tcp  || { pactl load-module module-native-protocol-tcp \
                  auth-ip-acl=127.0.0.1 auth-anonymous=1 port="$PORT" >/dev/null 2>&1 \
                && log "TCP $PORT cargado"; }
}

log "iniciado"
repair
while :; do
  if ! running || ! has_sink || ! has_tcp; then
    log "audio incompleto -> reparando"
    repair
  fi
  sleep "$INTERVAL"
done
