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

1. **Entorno glibc ≤2.36 + arm64.** Neuromancer es x86_64 → usar contenedor arm64
   emulado: `podman run --platform linux/arm64 debian:bookworm` (requiere
   `qemu-user-static` + binfmt), o un chroot bookworm arm64.
2. **Fuente:** clonar `JimVulkan/radv-xclipse` (tag/commit de v1.9.5, Mesa
   27.0.0-devel 1fb017b) y usar su `scripts/build/build-radv-xclipse-glibc.sh`.
3. **Aplicar** `cpu-wsi-sync.patch` al árbol Mesa **antes** de compilar
   (`git apply` / `patch -p1` dentro de la carpeta de Mesa).
4. **Gotcha de deps:** Mesa 27-devel puede pedir meson ≥1.4 y LLVM ≥15; bookworm
   trae meson 1.0 → instalar meson por `pip`, y LLVM de bookworm (15) o tarball.
5. **Verificar** el binario: `readelf -V libvulkan_radeon.so | grep GLIBC_` →
   el máximo debe ser **≤ 2.36**. Si sale 2.38, se compiló contra glibc nueva:
   rehacer dentro del contenedor bookworm.
6. **Salida:** `libvulkan_radeon.so` al teléfono (scp, o release en el repo).

## Test en el teléfono (post-build)

```sh
# ICD temporal apuntando al .so nuevo, sin pisar el instalado
export DISPLAY=:0 VK_DRIVER_FILES=<icd.json> MESA_VK_WSI_DEBUG=sw
vkcube            # debe PRESENTAR (como lavapipe pero en GPU real)
```
Si vkcube presenta → wire-up de **Zink** (OpenGL→Zink→RADV) con el mismo modo sw
para VLC/apps del proot. Instalar el .so en `/usr/lib/xclipse/` (con backup del
actual, que sigue usándose para cómputo Vulkan: ds/archivo/cobertura/LLM).

## Estado
- Fase 0 (diagnóstico): **HECHA**. Causa y fix confirmados.
- Fase 1 (build con patch): **pendiente** — Neuromancer estaba offline el 2026-12-23.
- Patch ya en `research/cpu-wsi-sync.patch`.
