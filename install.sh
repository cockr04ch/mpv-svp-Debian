#!/usr/bin/env bash
# mpv-svp-build — build mpv with VapourSynth support for SVP4 (Debian/Ubuntu)
#
# This is the generic, installable version of the steps used to set up
# mpv + VapourSynth on Debian 13. This branch is the NVIDIA flavour:
# builds with nvdec/nvenc + nvidia-opencl-icd. For VAAPI-only (no discrete
# GPU) use the `main` branch.
#
# Usage:
#   ./install.sh                # full build + install
#   ./install.sh --mpv-release  # use mpv release instead of git master
#
# Steps: apt deps -> Python venv + VapourSynth -> register lib in loader
#        -> clone/build mpv (mpv-build) -> install -> write mpv.conf
set -euo pipefail

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/mpv-build"
VS_VENV="${VS_VENV:-${HOME}/vs-venv}"
MPV_JOBS="$(nproc 2>/dev/null || echo 4)"

MPV_RELEASE=0
for arg in "$@"; do
    case "$arg" in
        --mpv-release) MPV_RELEASE=1 ;;
        -h|--help) sed -n '1,20p' "$0"; exit 0 ;;
        *) echo "opcion desconocida: $arg" >&2; exit 1 ;;
    esac
done

# ---------------------------------------------------------------------------
# 0. Preconditions
# ---------------------------------------------------------------------------
command -v apt-get >/dev/null 2>&1 || { echo "ERROR: se requiere Debian/Ubuntu (apt)." >&2; exit 1; }

PYVER="$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')"
if ! python3 -c "import sys; sys.exit(0 if sys.version_info >= (3,12) else 1)"; then
    echo "ERROR: se requiere Python >= 3.12 (tienes $PYVER)." >&2
    exit 1
fi
echo "Python detectado: $PYVER"

# ---------------------------------------------------------------------------
# 1. System dependencies (root)
# ---------------------------------------------------------------------------
echo "== [1/6] Instalando dependencias del sistema (sudo) =="
sudo apt-get update
sudo apt-get install -y \
  build-essential git yasm meson ninja-build pkg-config autoconf automake libtool nasm \
  libssl-dev libfribidi-dev libharfbuzz-dev libluajit-5.1-dev \
  libx264-dev libx265-dev xorg-dev libxpresent-dev libegl1-mesa-dev \
  libfreetype-dev libfontconfig-dev libva-dev libdrm-dev \
  libasound2-dev libpulse-dev \
  libshaderc-dev glslang-dev liblcms2-dev spirv-headers spirv-tools \
  libffmpeg-nvenc-dev \
  lsof libxcb-cursor0 mesa-va-drivers mesa-opencl-icd nvidia-opencl-icd

# ---------------------------------------------------------------------------
# 2. VapourSynth in a virtualenv (no root)
# ---------------------------------------------------------------------------
echo "== [2/6] Instalando VapourSynth (venv) =="
if [ ! -x "${VS_VENV}/bin/python" ]; then
    python3 -m venv "${VS_VENV}"
fi
"${VS_VENV}/bin/pip" install --upgrade pip
"${VS_VENV}/bin/pip" install vapoursynth
"${VS_VENV}/bin/vapoursynth" config

# ---------------------------------------------------------------------------
# 3. Register VapourSynth library with the loader (root)
#    Path is auto-detected, never hardcoded.
# ---------------------------------------------------------------------------
echo "== [3/6] Registrando libreria de VapourSynth en el loader (sudo) =="
VS_PKG_CONFIG_DIR="$("${VS_VENV}/bin/vapoursynth" get-pkgconfig-dir)"
VS_LIB_DIR="$(dirname "${VS_PKG_CONFIG_DIR}")"
echo "Directorio VapourSynth: ${VS_LIB_DIR}"
if [ ! -e "${VS_LIB_DIR}/libvsscript.so" ]; then
    echo "ERROR: no se encuentra libvsscript.so en ${VS_LIB_DIR}" >&2
    exit 1
fi
sudo tee /etc/ld.so.conf.d/vapoursynth.conf >/dev/null <<EOF
${VS_LIB_DIR}
EOF
sudo ldconfig
sudo ldconfig -p | grep -q libvsscript.so && echo "libvsscript.so registrada" \
    || { echo "ERROR: libvsscript.so no quedo registrada" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 4. mpv-build: checkout + options
# ---------------------------------------------------------------------------
echo "== [4/6] Preparando mpv-build =="
if [ -d "${BUILD_DIR}/.git" ]; then
    echo "mpv-build ya existe, actualizando..."
    ( cd "${BUILD_DIR}" && ./update )
else
    git clone https://github.com/mpv-player/mpv-build.git "${BUILD_DIR}"
fi

( cd "${BUILD_DIR}"
  ./use-ffmpeg-release
  if [ "${MPV_RELEASE}" -eq 1 ]; then
      ./use-mpv-release
  fi

  # ffmpeg options (NVIDIA: nvdec/nvenc via ffnvcodec headers)
  printf '%s\n' --enable-libx264 > ffmpeg_options
  printf '%s\n' --enable-libx265 >> ffmpeg_options
  printf '%s\n' --enable-vaapi  >> ffmpeg_options
  printf '%s\n' --enable-nvdec  >> ffmpeg_options
  printf '%s\n' --enable-nvenc  >> ffmpeg_options

  # mpv options
  printf '%s\n' -Dvapoursynth=enabled > mpv_options
  printf '%s\n' -Dlibmpv=true >> mpv_options

  export PKG_CONFIG_PATH="${VS_PKG_CONFIG_DIR}"
  echo "== [5/6] Compilando mpv + ffmpeg + libplacebo (puede tardar 15-40 min) =="
  ./rebuild -j"${MPV_JOBS}"
)

# ---------------------------------------------------------------------------
# 5. Install system-wide
# ---------------------------------------------------------------------------
echo "== [6/6] Instalando mpv (sudo) =="
( cd "${BUILD_DIR}" && sudo ./install )

# ---------------------------------------------------------------------------
# 6. mpv.conf for SVP
# ---------------------------------------------------------------------------
mkdir -p "${HOME}/.config/mpv"
MPV_CONF="${HOME}/.config/mpv/mpv.conf"
if [ ! -f "${MPV_CONF}" ]; then
    cat > "${MPV_CONF}" <<EOF
input-ipc-server=/tmp/mpvsocket
hwdec=auto-copy
EOF
    echo "mpv.conf creado: ${MPV_CONF}"
else
    echo "mpv.conf ya existe (no se toca): ${MPV_CONF}"
    grep -q input-ipc-server "${MPV_CONF}" \
        || echo "SUGERENCIA: anade 'input-ipc-server=/tmp/mpvsocket' a tu mpv.conf"
    grep -q hwdec=auto-copy "${MPV_CONF}" \
        || echo "SUGERENCIA: anade 'hwdec=auto-copy' a tu mpv.conf"
fi

echo
echo "=========================== LISTO ==========================="
echo "mpv:          $(mpv --version 2>/dev/null | head -1 || echo /usr/local/bin/mpv)"
echo "VapourSynth:  $("${VS_VENV}/bin/vspipe" --version 2>/dev/null | head -1 || echo '?')"
echo
echo "No borres ${VS_VENV}: mpv lo necesita en runtime."
echo "En SVP4: All settings -> mpv path = /usr/local/bin/mpv"
echo "El binario funciona tal cual: mpv <video>  (con --vf=vapoursynth:... para SVP)"
echo "============================================================="
