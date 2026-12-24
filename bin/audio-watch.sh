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
#
# 2026-12-21: arreglado el caso "pidfile HUERFANO". En Android el daemon no puede leer
# /proc/<pid>/stat de pids ajenos, asi que ante un pidfile viejo ASUME que ya hay un
# pulse corriendo y se niega a arrancar ("pa_pid_file_create() failed. Daemon startup
# failed."). El watcher giraba en falso para siempre. Ahora: si NO hay proceso pulse
# vivo, cualquier pidfile es por definicion huerfano -> se borra antes de --start.
#
# 2026-12-23: borrar solo el pidfile no alcanzaba: a veces queda stale el runtime dir
# ENTERO (socket incluido) y --start igual falla ("pulseaudio NO arranco" en loop).
# Ahora, sin proceso pulse vivo, se borra el runtime dir completo (*-runtime), que es
# lo que recupero a mano. pulse recrea uno limpio al arrancar.

PORT=4713
SINK_MOD=module-aaudio-sink          # si AAudio suena mal, cambiar por module-sles-sink
INTERVAL=20
PCTL_T=4                             # timeout (s) para que un pulse colgado no trabe el loop
PULSE_CFG="$HOME/.config/pulse"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') audio-watch: $*"; }

# pactl con timeout: si el server está colgado, falla rápido en vez de bloquear.
pc() { timeout "$PCTL_T" pactl "$@"; }

proc_up()  { pgrep -x pulseaudio >/dev/null 2>&1; }          # ¿hay proceso pulseaudio?
running()  { pc info >/dev/null 2>&1; }                      # ¿responde?
has_sink() { pc list short sinks   2>/dev/null | grep -q aaudio; }
has_tcp()  { pc list short modules 2>/dev/null | grep -q module-native-protocol-tcp; }

kill_all_pulse() {
  # Mata TODO pulseaudio por PID exacto (cmdline). 'pkill -x pulseaudio' NO alcanza:
  # a veces queda un zombie (p.ej. el de Termux:Boot) cuyo comm no matchea -x y
  # sobrevive al -9, dejando TOMADO el puerto 4713 -> el load-module TCP falla con
  # EADDRINUSE para siempre. Acá se lo baja por PID. Se excluye el plugin del panel
  # XFCE (wrapper-2.0 ... libpulseaudio-plugin), que NO es el daemon.
  pids=$(pgrep -af pulse 2>/dev/null | grep -vi wrapper | grep -vi 'pulseaudio-plugin' \
         | grep pulseaudio | awk '{print $1}')
  [ -n "$pids" ] || return 0
  # shellcheck disable=SC2086
  kill $pids 2>/dev/null; sleep 2
  # shellcheck disable=SC2086
  kill -9 $pids 2>/dev/null; sleep 1
}

kill_hung() {
  # Proceso vivo pero sin responder (colgado) o zombie que ocupa el puerto: bajarlo.
  log "pulse colgado/zombie -> lo mato por PID"
  kill_all_pulse
}

clear_stale_runtime() {
  # Solo se llama cuando NO hay proceso pulse vivo: entonces TODO el runtime dir
  # (pidfile, lock Y socket) es huerfano. Borrar solo el pidfile no alcanza -> si el
  # socket/dir queda stale el daemon igual no arranca. Se borra el *-runtime entero,
  # que es symlink a usr/tmp/pulse-XXXX; con quitar el symlink pulse recrea uno limpio.
  found=0
  for d in "$PULSE_CFG"/*-runtime; do
    { [ -e "$d" ] || [ -L "$d" ]; } && { rm -rf "$d" 2>/dev/null; found=1; }
  done
  [ "$found" = 1 ] && log "runtime dir huerfano limpiado"
}

start_pulse() {
  running && return 0
  if ! proc_up; then
    clear_stale_runtime
  fi
  pulseaudio --start --exit-idle-time=-1 2>/dev/null
  sleep 1
  running || log "pulseaudio NO arranco (reintento el proximo ciclo)"
}

repair() {
  # Si hay proceso pero no responde, es un pulse colgado: matarlo primero.
  if proc_up && ! running; then
    kill_hung
  fi
  start_pulse
  has_sink || { pc load-module "$SINK_MOD" >/dev/null 2>&1 && log "sink $SINK_MOD cargado"; }
  has_tcp  || { pc load-module module-native-protocol-tcp \
                  auth-ip-acl=127.0.0.1 auth-anonymous=1 port="$PORT" >/dev/null 2>&1 \
                && log "TCP $PORT cargado"; }
  # Si el TCP SIGUE sin cargar aunque el pulse responde, el 4713 lo tiene tomado un
  # pulse stale/zombie (EADDRINUSE). Hay que bajarlo TODO por PID y relevantar limpio,
  # si no el watcher gira en falso para siempre y el proot se queda sin sonido.
  if ! has_tcp; then
    log "TCP $PORT no carga (puerto ocupado por pulse stale) -> mato todo y reinicio"
    kill_all_pulse
    clear_stale_runtime
    start_pulse
    has_sink || pc load-module "$SINK_MOD" >/dev/null 2>&1
    has_tcp  || { pc load-module module-native-protocol-tcp \
                    auth-ip-acl=127.0.0.1 auth-anonymous=1 port="$PORT" >/dev/null 2>&1 \
                  && log "TCP $PORT cargado (tras reinicio limpio)"; }
  fi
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
