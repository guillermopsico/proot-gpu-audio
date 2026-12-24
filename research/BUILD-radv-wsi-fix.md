# RADV Xclipse con present por copia en Termux:X11 (opción A)

**Objetivo:** un `libvulkan_radeon.so` (RADV, Xclipse 940 / "RADV MAGELLAN CARL")
que (a) **cargue** en el proot Debian 12 (**glibc 2.36**) y (b) traiga el **fix
CPU-WSI-sync**, para presentar por copia (`MESA_VK_WSI_DEBUG=sw`) sobre Termux:X11
usando la **GPU real** — en vez de VirGL/llvmpipe.

## Diagnóstico (fase 0, 2026-12-23, hecho en el teléfono)

- Termux:X11 ofrece **DRI3, Present, MIT-SHM** → el present por copia es posible.
- **lavapipe + `MESA_VK_WSI_DEBUG=sw` → PRESENTA** (cubo visible). El camino por
  copia sobre Termux:X11 funciona.
- **RADV default (DRI3) → presenta pero CORRUPTO** (franjas) = mismatch de
  tiling/modifier del dmabuf cruzando el proot.
- **RADV + sw → CRASHEA el swapchain**: `demo_prepare_buffers: Assertion !err`.
  Causa = `present -8` (VK_ERROR_FEATURE_NOT_PRESENT).

### Causa raíz
`wsi_drm_init_swapchain_implicit_sync()` inicializa semáforos de implicit-sync de
DMA-BUF también para imágenes **CPU/SHM**, que **no tienen** fd de dma-buf. El
`IMPORT_SYNC_FILE` sobre `fd=-1` da **EBADF** → se mapea a
`VK_ERROR_FEATURE_NOT_PRESENT` → falla la creación del swapchain en modo sw.

### Fix
`research/cpu-wsi-sync.patch` (de shin5968, idéntico al concepto de Ruraam):
guard en `src/vulkan/wsi/wsi_common_drm.c` →
`if (chain->image_info.image_type != WSI_IMAGE_TYPE_DRM) return VK_SUCCESS;`

## Por qué NO alcanzan los prebuilts

| Driver | ¿Carga en glibc 2.36? | ¿Tiene el fix? |
|---|---|---|
| JimVulkan radv-xclipse **v1.9.5 glibc** (Mesa 27.0.0-devel, 1fb017b) | **SÍ** (pide ≤glibc 2.29) | **NO** (crashea en sw, probado) |
| shin5968 **radv-wsi-fix-20261028** | **NO** (pide **glibc 2.38**) | SÍ |

→ Hay que **recompilar** la base que carga (JimVulkan/Mesa 27-devel) **con el
patch**, en un entorno **glibc ≤ 2.36**.

## Build (en Neuromancer)

1. **Entorno glibc ≤2.36 + arm64.** Neuromancer es x86_64 → contenedor arm64
   EMULADO: registrar binfmt (`docker run --privileged --rm tonistiigi/binfmt
   --install arm64`) y `docker run --platform linux/arm64 debian:bookworm`
   (glibc 2.36). Así el `.so` queda con techo glibc 2.36 por construcción.
2. **Fuente:** `JimVulkan/radv-xclipse` @ `1fb017b` (Mesa 27.0.0-devel, v1.9.5).
   OJO: el repo ES el fork de Mesa, no hay que clonar Mesa aparte. El script es
   `./build-glibc.sh` en la raíz (nativo arm64, sin cross file).
3. **Aplicar** `cpu-wsi-sync.patch` al árbol **antes** de compilar
   (`git apply -p1` desde la raíz; aplica limpio en `src/vulkan/wsi/wsi_common_drm.c`).
4. **Gotcha de deps (lo que realmente pasó):**
   - `build-glibc.sh` usa `-Dllvm=disabled` → **NO hace falta LLVM** (ACO).
   - meson: bookworm trae 1.0 → `pip install 'meson>=1.4' ninja mako packaging pyyaml`
     (PyYAML es obligatorio o `meson setup` corta).
   - **glslang:** bookworm trae 12.0.0 pero Mesa 27 pide **≥12.2** (shaders BVH) →
     compilar glslang de fuente (p.ej. 14.3.0, `-DENABLE_OPT=OFF`) y ponerlo
     primero en PATH. Es tool de build; su libc no afecta al `.so`.
   - Dep del sistema: `build-essential pkg-config python3-venv cmake glslang-tools`
     no-necesario + los `-dev` de x11/xcb/wayland que lista el README.
5. **Verificar** el binario: `readelf -V libvulkan_radeon.so | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -uV | tail`
   → el máximo debe ser **≤ 2.36** (acá dio 2.36). Confirmar también ICD válido
   (`readelf --dyn-syms | grep vk_icdNegotiate`) y NEEDED sin LLVM.
6. **Salida:** release en el repo (ver Estado) + `dist/*.zip` con ICD json + `install.sh`.

## Test en el teléfono (post-build)

```sh
# ICD temporal apuntando al .so nuevo, sin pisar el instalado
export DISPLAY=:0 VK_DRIVER_FILES=<icd.json> MESA_VK_WSI_DEBUG=sw,noshm
vkcube            # debe PRESENTAR (como lavapipe pero en GPU real)
```
**Flag recomendado: `MESA_VK_WSI_DEBUG=sw,noshm`** (copia por PutImage normal).
Con `sw` a secas (MIT-SHM) todavía crashea el swapchain en `demo_prepare_buffers`:
el parche arregla el implicit-sync de dma-buf para imágenes CPU, pero queda un
fallo **secundario y aparte** en la ruta sw+SHM (fence/formato del buffer
PutImageSHM). No es bloqueante (no se usa SHM).

Si vkcube presenta → wire-up de **Zink** (OpenGL→Zink→RADV) con el mismo modo sw
para VLC/apps del proot. Instalar el .so en `/usr/lib/xclipse/` (con backup del
actual, que sigue usándose para cómputo Vulkan: ds/archivo/cobertura/LLM).

## Estado
- Fase 0 (diagnóstico): **HECHA**. Causa y fix confirmados.
- Fase 1 (build con patch): **HECHA** (2026-12-23). Compilado en Neuromancer
  (contenedor arm64 emulado), techo **GLIBC_2.36** verificado por `readelf`.
  → Release **`radv-wsi-fix-glibc236`** en `guillermopsico/proot-gpu-audio`
  (`.so` pelado + zip completo). sha256 del `.so`:
  `eac9c945a2a69072d10ae869170f8e9cd4289e7fcb1da4c7c6f5b63611a10506`.
- Fase 2 (prueba en teléfono): **HECHA**. vkcube presenta en GPU real (RADV
  MAGELLAN CARL), Zink glxgears 221 FPS (antes pantalla negra), mpv `--vo=gpu`,
  todo con `sw,noshm` y aislado por `VK_DRIVER_FILES` (sin tocar el de cómputo).
- Opcional/no prioritario: bucear la ruta sw+SHM del swapchain para que ande
  `sw` a secas también.
- Patch en `research/cpu-wsi-sync.patch`.
