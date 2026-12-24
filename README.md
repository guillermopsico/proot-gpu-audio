# proot-gpu-audio

GPU real y audio funcionando dentro del **proot Debian** de un **Samsung Galaxy
S25 FE** (SoC Exynos 2400, GPU **Xclipse 940**) — adaptable a cualquier smartphone
Android —, corriendo bajo **Termux + proot-distro** y mostrado por **Termux:X11**.
Sin root de Android.

## ✅ RESUELTO 2026-12-23 (noche) — Zink en el proot AHORA PRESENTA por la GPU real

El "Zink = negro" de abajo **se resolvió recompilando el driver RADV**. La causa exacta era un
bug de WSI: `wsi_drm_init_swapchain_implicit_sync()` intentaba inicializar semáforos de
implicit-sync de dma-buf sobre imágenes CPU/SHM (sin fd) → `IMPORT_SYNC_FILE` sobre fd=-1 →
`EBADF` → `present -8` (VK_ERROR_FEATURE_NOT_PRESENT) → el swapchain fallaba en modo copia.

- **Fix** = un guard de una línea (`WSI_IMAGE_TYPE_DRM`): ver `research/cpu-wsi-sync.patch`.
- **Build**: `radv-xclipse` (JimVulkan) + el patch, techo **glibc 2.36** (carga en Debian 12).
  Release **`radv-wsi-fix-glibc236`** (ver `research/BUILD-radv-wsi-fix.md`).
- **CLAVE: hace falta `MESA_VK_WSI_DEBUG=sw,noshm`** (copia por PutImage). Con `sw` a secas
  (MIT-SHM) todavía crashea el swapchain — queda un fallo secundario **solo** de la ruta
  MIT-SHM, que no necesitamos. Con `noshm` presenta **limpio**, por la GPU real.
- **Verificado con capturas**: `vkcube` presenta (RADV MAGELLAN CARL), **glxgears por Zink
  = 221 FPS limpio** (antes: negro), `mpv --vo=gpu` reproduce video. Todo por `bin/gpu-zink`.
- **Instalación permanente**: el `.so` nuevo reemplazó a `/usr/lib/xclipse/libvulkan_radeon.so`
  (backup en `…libvulkan_radeon.so.bak-computo-20261223`); el cómputo (ds/archivo/cobertura/LLM)
  se revalidó OK con el driver nuevo. Wrappers `bin/{gpu-zink,glgpu,vlc-gpu,mpv-gpu}` usan la
  receta `sw,noshm`.
- Esto **supera** al VirGL del veredicto de abajo: Zink presenta y rinde más (221 vs ~103 FPS).

Lo de abajo queda como registro histórico del camino recorrido.

---

## ⚠️ VEREDICTO 2026-12-23 (SUPERADO por el bloque de arriba — era antes de recompilar el driver)

La premisa original de este repo ("VLC/apps OpenGL por **Zink** en el proot") era **falsa en
la práctica** _con el driver prebuilt_: en el proot **Zink NO presentaba** — pantalla **NEGRA**.
Renderizaba y reportaba FPS, pero la imagen no llegaba a Termux:X11 (bug de WSI, ya corregido arriba).

- **Zink en proot → negro.** Solo sirve para **cómputo offscreen** (que no dibuja).
- **VirGL en proot → SÍ se ve**, por la GPU real (`virgl (ANGLE (Xclipse 940) on Vulkan 1.3)`):
  el cliente manda GL a un server en Termux nativo (`con-gpu` lo arranca) y ese presenta.
  **Pero es más LENTO que software** (glxgears sw 189 FPS vs virgl 103; fullscreen 97 vs 53):
  el round-trip se come la ventaja. Solo paga en 3D muy pesado (juegos/WebGL).
- **Para ver video lo mejor posible → reproductor NATIVO de Termux**, no el proot. `bin/vlc-nativo`
  dispara el `vlc-x11` nativo por un puente ssh (como firefox-gpu); el VLC de Termux viene sin Qt
  → flags `--intf dummy --vout=xcb_x11 --fullscreen` (control por teclado). Audio por el pulse
  local de Termux. Video fluido + audio verificados.
- **Regla práctica:** proot visible = **software (llvmpipe)**; cómputo pesado = GPU por wgpu;
  GPU visible de verdad = apps **nativas** de Termux.

Lo de abajo queda como registro histórico; la parte de "Zink presenta en proot" está **desmentida**.

---

Dos cosas que este repo resuelve y documenta:

1. **GPU para apps del proot**: Zink (no presenta, solo cómputo), VirGL (se ve, lento) y el
   camino que de verdad rinde para video — el reproductor **nativo** de Termux (`vlc-nativo`).
2. **Audio estable** para el proot con un **watcher liviano** que mantiene vivo
   el PulseAudio de Termux (sink + TCP).

Más el **veredicto sobre Chrome/Chromium por GPU** (no viable acá) y por qué.

> Fechas: 2026-12-08 (inicial) / **2026-12-23 (veredicto GPU + vlc-nativo + fix pulse)**.
> Probado en S25 FE / Xclipse 940 / Debian 12 (proot) / Mesa 22.3.6.

---

## 1. GPU por RADV + Zink (lo que funciona)

La GPU Xclipse 940 **no es Adreno** (no sirve Turnip) y **virgl falla**
(`virgl_fence_set_fd: failed`, video corrupto). El camino que sí anda:

```
App OpenGL ──► Zink (Mesa) ──► Vulkan ──► RADV (radv-xclipse) ──► Xclipse 940
```

- **Driver Vulkan:** [JimVulkan/radv-xclipse](https://github.com/JimVulkan/radv-xclipse)
  (paquete glibc `v1.9.0`, para proot).
  - Se instala en: `/usr/lib/xclipse/libvulkan_radeon.so`
  - ICD: `/usr/share/vulkan/icd.d/radeon_xclipse_icd.aarch64.json`
  - Abre `/dev/dri/renderD128` directo (los render nodes son world-rw → anda sin root).
- **OpenGL por Zink:** el Mesa del proot ya trae `zink_dri.so`. Se activa con
  `MESA_LOADER_DRIVER_OVERRIDE=zink`.

### Verificar que la GPU responde

```sh
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/radeon_xclipse_icd.aarch64.json
vulkaninfo --summary | grep deviceName      # -> AMD Radeon Graphics (RADV MAGELLAN CARL)

export GALLIUM_DRIVER=zink LIBGL_KOPPER_DISABLE=1 MESA_VK_WSI_DEBUG=sw DISPLAY=:0
glxinfo -B | grep -E "renderer|Accelerated"  # -> zink (RADV MAGELLAN CARL) / Accelerated: yes
```

> **⚠️ Actualización 2026-12-23 — regresión y fix.** La receta original
> (`MESA_LOADER_DRIVER_OVERRIDE=zink`, Kopper activo) **dejó de funcionar**: Kopper
> intenta crear el `VkSwapchain` sobre X11 y revienta con
> `CreateSwapchainKHR failed VK_ERROR_INVALID_EXTERNAL_HANDLE` (bug dmabuf de
> Termux:X11), cayendo a software (`llvmpipe`) o muriendo. **Fix:** usar
> `GALLIUM_DRIVER=zink` + **`LIBGL_KOPPER_DISABLE=1`** (Zink en modo *legacy*:
> presenta la imagen por copia **XShm** en vez de un swapchain dmabuf). Medido:
> **glxgears 331–401 FPS**, `renderer = zink (RADV MAGELLAN CARL)`, `Accelerated: yes`.
> Límite: anda **GLX**; el EGL "puro" y el Vulkan-swapchain directo siguen rotos.

### Wrapper genérico — `bin/glgpu` (alias histórico `bin/gpu-zink`)

Para correr **cualquier** app OpenGL por la GPU. Instalado en `/usr/local/bin/glgpu`.
Setea `VK_ICD_FILENAMES` + `GALLIUM_DRIVER=zink` + `LIBGL_KOPPER_DISABLE=1` +
`MESA_VK_WSI_DEBUG=sw` y ejecuta lo que le pases:
```sh
glgpu glxgears -info      # app de prueba -> ~331–401 FPS por GPU
glgpu glxinfo -B          # ver el renderer (zink / RADV / Accelerated: yes)
```
`gpu-zink` queda como alias del mismo efecto. Para Vulkan nativo de cómputo/offscreen
basta con `VK_ICD_FILENAMES`; el swapchain Vulkan directo a pantalla sigue roto (ver abajo).

### Vulkan nativo — qué anda y qué no

RADV da **Vulkan nativo** sobre la Xclipse 940, pero con un límite importante:

| Caso | Estado |
|---|---|
| Device-level (`vulkaninfo`, compute, offscreen) | ✅ anda — selecciona `RADV MAGELLAN CARL` |
| **OpenGL por Zink en pantalla** (VLC, glmark2) | ✅ anda (Zink maneja la presentación + copia CPU) |
| **Vulkan directo en pantalla** (swapchain; p. ej. `vkcube`) | ❌ falla — `demo_prepare_buffers: Assertion !err` (con y sin `WSI=sw`) |

O sea: la GPU hace Vulkan, pero la **presentación por swapchain Vulkan directo a
Termux:X11 está rota** (mismo muro DRI3 que corrige Zink por otro camino). Para
apps **visibles** usar **OpenGL/Zink**; Vulkan directo sirve para cómputo/offscreen,
no para dibujar en la ventana.

---

## 2. VLC por GPU — `bin/vlc-gpu`

Wrapper instalado en `/usr/local/bin/vlc-gpu`. Lanza VLC por la GPU y por el
audio correcto. El lanzador del menú (`desktop/vlc.desktop`, instalado en
`~user/.local/share/applications/vlc.desktop`) apunta a este wrapper, así que
**VLC siempre arranca por GPU** desde el menú.

Claves del wrapper:

| Variable / flag | Para qué |
|---|---|
| `VK_ICD_FILENAMES=.../radeon_xclipse_icd.aarch64.json` | usar la GPU (RADV) |
| `GALLIUM_DRIVER=zink` | OpenGL por Zink sobre esa GPU (**no** `MESA_LOADER_DRIVER_OVERRIDE`, ese hoy falla) |
| `LIBGL_KOPPER_DISABLE=1` | **CLAVE**: Zink *legacy*, presenta por copia XShm en vez de swapchain dmabuf (que revienta en Termux:X11) |
| `MESA_VK_WSI_DEBUG=sw` | refuerza el WSI por software |
| `PULSE_SERVER=tcp:127.0.0.1:4713` + `--aout=pulse` | audio por el PulseAudio de Termux (si no, VLC cae a ALSA y no suena) |
| `--vout=gl` | salida de video OpenGL (la que va por GPU) |

También hay `bin/mpv-gpu` (mpv por GPU): esta build de mpv no trae contexto GLX, así que
usa `--gpu-context=x11egl` + Zink legacy (aparece un warning cosmético `DRI3: Screen seems
not DRI3 capable` pero el `GL_RENDERER` es zink/RADV y presenta igual).

### Límites honestos
- El **decode de video sigue en CPU** (VA-API/vdpau no tiene backend en el proot):
  ~91% de 1 core en 1080p x264. La GPU acelera **dibujado/escalado**, no la
  decodificación. Para ver video gastando poco, el **reproductor nativo de
  Android** sigue siendo mejor.

### Revertir
```sh
rm ~user/.local/share/applications/vlc.desktop   # vuelve al VLC del sistema (software)
```

---

## 3. Audio — watcher `bin/audio-watch.sh`

### El problema
El **PulseAudio de Termux** (el que habla con el audio de Android) tras un
reinicio o un "se cerró todo" queda **sin el módulo TCP 4713** (a veces sin
sink). Sin TCP, el proot no lo alcanza → VLC cae a ALSA `default` → **sin sonido**
(error `audio device "default" could not be used`).

### La solución
`audio-watch.sh` — **corre en Termux NATIVO** (no en el proot; el binario de
pulse de Termux no se ejecuta bien desde el proot-root). Cada 20 s hace 3
chequeos baratos (`pactl info` + 2 greps) y **sólo si falta algo**:
- levanta `pulseaudio`,
- carga `module-aaudio-sink`,
- carga `module-native-protocol-tcp port=4713 auth-ip-acl=127.0.0.1 auth-anonymous=1`.

Liviano: un proceso, un loop, sin dependencias.

### Instalación / arranque
- Script: `~/bin/audio-watch.sh` (Termux home).
- Autoarranque: `~/.termux/boot/20-audio-watch` (Termux:Boot) → sobrevive reinicios.
- A mano, **en Termux nativo**:
  ```sh
  setsid sh ~/bin/audio-watch.sh >>~/.cache/audio-watch.log 2>&1 &
  ```
- Parar: matar por PID. **NO** `pkill -f audio-watch.sh` (se mata a sí mismo).
- Log: `~/.cache/audio-watch.log`.
- Si AAudio suena mal, en el script cambiar `SINK_MOD=module-aaudio-sink` por
  `module-sles-sink`.

### Controlar Termux nativo desde el proot
El pulse de Termux no se maneja desde el proot-root. Para ejecutar en Termux
nativo (uid del teléfono) se usa **SSH a localhost** (el sshd de Termux
autoarranca en :8022):
```sh
ssh -i ~/.ssh/id_ed25519_termux -p 8022 u0_a375@127.0.0.1 'comando...'
```

### Verificar que el audio llega al proot
```sh
PULSE_SERVER=tcp:127.0.0.1:4713 pactl info | grep "Default Sink"   # -> AAudio_sink
```

---

## 4. Chrome / Chromium por GPU — NO viable (veredicto)

Probado a fondo: **Chrome y Chromium NO arrancan la GPU dentro del proot**,
aunque la GPU de fondo ande (VLC lo prueba).

- El proceso GPU del navegador sale con `exit_code=256` en la init y a los ~9
  crashes aborta ("GPU process isn't usable. Goodbye").
- Con `--in-process-gpu` no crashea pero **se cuelga** sin abrir ventana.
- Igual con **Chrome y Chromium 156**, con **ANGLE-GL (Zink)** y **ANGLE-Vulkan (RADV)**.
- Probados sin éxito: `--no-sandbox --disable-gpu-sandbox`, correr como usuario
  (no root), `--ozone-platform=x11`, `--disable-gpu-compositing`,
  `--enable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan`.

**Por qué:** el crash es del **arranque del proceso GPU en proot**, no del
backend GL/Vulkan. En [lfdevs/mesa-for-android-container#97](https://github.com/lfdevs/mesa-for-android-container/issues/97)
el mismo `exit_code=256` pasa incluso con `--headless` y sin `--use-angle`.
[tur#1314](https://github.com/termux-user-repository/tur/issues/1314) es el mismo
chip (Xclipse 940) sin solución.

### El único camino conocido (en OTRO chip, NO hecho)
[Miu-exe/mesa-for-android-container](https://github.com/Miu-exe/mesa-for-android-container)
logró **WebGL en Chromium por ANGLE+Zink**, pero:
- Solo **Xclipse 920** (S23 FE); la 940 habría que adaptarla y recompilar.
- Exige **Mesa compilado a medida** (con parches para Xclipse, armado en una PC
  x86_64 con Docker que cross-compila para ARM64).
- Exige un **fork de Termux:X11** (KiralyCraft) que hace presentación **DRI3/Present**
  correcta (dmabuf + vblank pacing) → reemplaza la APK del servidor X, afecta
  **todo** el escritorio.
- Es **experimental**: un GPU hang **reinicia el teléfono**.

**Decisión:** `chrome-proot` queda con `--disable-gpu` (software, que funciona).
Para ver video con HW, usar la app nativa de Android.

---

## Archivos de este repo

```
bin/vlc-gpu          -> /usr/local/bin/vlc-gpu          (proot)  VLC por GPU + audio
bin/gpu-zink         -> /usr/local/bin/gpu-zink         (proot)  correr cualquier app GL/Vulkan por GPU
bin/audio-watch.sh   -> ~/bin/audio-watch.sh            (Termux) watcher de audio
bin/con-gpu          -> /usr/local/bin/con-gpu          (proot)  [pre-existente] 1 app por GPU vía virgl
bin/gpu-run          -> /usr/local/bin/gpu-run          (proot)  [pre-existente] selector CPU/virgl
termux-boot/20-audio-watch -> ~/.termux/boot/20-audio-watch  (Termux) autoarranque del watcher
desktop/vlc.desktop  -> ~user/.local/share/applications/vlc.desktop  (proot) lanzador de menú
```

> `con-gpu`/`gpu-run` son el camino **virgl** anterior (quedó para CPU/otras cosas).
> Para GPU de apps OpenGL el camino bueno es **RADV+Zink** (este repo), no virgl.

## Reinstalar desde cero
1. Instalar el driver: bajar `radv-xclipse-glibc-*.zip` de
   [radv-xclipse releases](https://github.com/JimVulkan/radv-xclipse/releases),
   `unzip` y correr su `install.sh` dentro del proot como root.
2. `cp bin/vlc-gpu /usr/local/bin/ && chmod +x /usr/local/bin/vlc-gpu`
3. `cp desktop/vlc.desktop ~user/.local/share/applications/`
4. `cp bin/audio-watch.sh ~/bin/` y `cp termux-boot/20-audio-watch ~/.termux/boot/`
   (en el **Termux home**), `chmod +x` ambos.
5. Arrancar el watcher en Termux nativo (ver sección 3).

---

## Apéndice: fluidez de VLC

El cuello de botella es el **decode (CPU)**, no la GPU. Medición en 1080p x264
(20 s, ~480 frames, frames que llegan tarde = menos es más fluido):

| Config | Frames tarde |
|---|---|
| GPU `--vout=gl` | 4 |
| GPU + `--avcodec-skiploopfilter=all` | ~1 |
| Software (`--vout` por defecto, sin GPU) | 0 |

**Conclusión honesta:** para *fluidez* pura, el **software vout gana** — el camino
GPU agrega una copia por frame (`MESA_VK_WSI_DEBUG=sw`) que resta. La GPU no baja
el decode (sigue en CPU). Mejoras aplicadas/opciones:

- `--avcodec-skiploopfilter=all` (ya en `vlc-gpu`): salta el deblocking → más
  headroom de decode, calidad casi igual en alto bitrate.
- Para **máxima fluidez**, usar VLC normal (software) en vez de `vlc-gpu`.
- `avcodec-threads=0` (default) ya reparte el decode en varios cores (9 disponibles,
  cpuset `/foreground`; si Termux pasa a background One UI puede limitarlo a 3).

---

## VLC nativo (sin proot) — `bin/vlc-x11`

La aceleración más efectiva para ver video **no es la GPU** sino **sacar el proot**:
el proot mete overhead de ptrace en cada syscall, y el decode (que es por CPU)
sufre. VLC **nativo** de Termux sobre Termux:X11 reproduce más fluido.

- Script: `~/bin/vlc-x11` (Termux home). Corre `vlc` nativo con `DISPLAY=:0` +
  `--avcodec-skiploopfilter=all`.
- Audio: por el PulseAudio **local** de Termux (no hace falta el TCP; el watcher
  mantiene el sink AAudio vivo).
- Medición 1080p x264 (20 s): **0 frames tarde**, imagen limpia. Más fluido y más
  liviano que cualquier VLC dentro del proot.

Uso: `vlc-x11 /sdcard/Download/pelicula.mp4`

> GPU nativa: el Vulkan por HW existe nativo (`wrapper_icd` = `Wrapper(Samsung
> Xclipse 940)`) y `zink_dri.so` está, pero Zink directo sobre Termux:X11 no carga
> (`failed to load driver: zink`; GLX sin DRI, necesitaría el server virgl como
> puente). No vale la pena: el software nativo ya da 0 frames tarde, porque el
> cuello es el decode (CPU), no el dibujado.
