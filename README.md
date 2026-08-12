# mpv-svp-build

Build **mpv** with **VapourSynth** support (with VAAPI) for use with
[SVP4](https://www.svp-team.com) on **Debian 13 / Ubuntu**. One script does
everything: installs dependencies, sets up VapourSynth in an isolated
virtualenv, compiles mpv + ffmpeg + libplacebo from source via
[mpv-build](https://github.com/mpv-player/mpv-build), installs it system-wide
and writes the mpv config SVP expects.

> Distro packages of mpv do **not** support VapourSynth — that is why mpv is
> built from source (mpv-build), same as the official
> [SVP wiki](https://www.svp-team.com/wiki/SVP:Linux).

## Features built in

- mpv (git master by default, or `--mpv-release` for the stable release)
- ffmpeg (latest release) with `libx264`, `libx265`, `vaapi`
- libplacebo with Vulkan + SPIR-V (shaderc) + LittleCMS2
- VapourSynth bridge (`--vf=vapoursynth:...`)
- `libmpv` shared library
- VapourSynth R7x (via pip binary wheels, Python 3.12+, in `~/vs-venv`)

## Usage

```bash
git clone https://github.com/<you>/mpv-svp-build.git
cd mpv-svp-build
./install.sh
```

The script asks for `sudo` (apt + ldconfig + installing mpv). The compile
step takes roughly 15–40 minutes depending on your CPU.

Options:

| Flag              | Description                                        |
| ----------------- | -------------------------------------------------- |
| `--mpv-release`   | Build mpv release instead of git master            |

## NVIDIA / AMD

- **NVIDIA:** use the [`nvidia`](../../tree/nvidia) branch, which adds
  `libffmpeg-nvenc-dev` and `--enable-nvdec/--enable-nvenc` (needs NVIDIA
  proprietary drivers + `nvidia-opencl`).
- **No discrete GPU / integrated (Intel/AMD):** this branch (main), VAAPI.

## After install

- mpv is installed at `/usr/local/bin/mpv`. In SVP set
  **All settings → mpv path** to that (or `/usr/bin/mpv` via a symlink).
- The script writes `~/.config/mpv/mpv.conf` with the two SVP requirements:
  ```
  input-ipc-server=/tmp/mpvsocket
  hwdec=auto-copy
  ```
- **Do not delete `~/vs-venv`** — mpv loads `libvsscript.so` from it at
  runtime (an `ld.so.conf.d` entry points the loader there).

## Verifying

```bash
mpv --version | grep -i vapoursynth   # must list the filter
mpv --vf=help 2>&1 | grep vapoursynth # VapourSynth bridge
~/vs-venv/bin/vspipe --version        # VapourSynth works
```

## Notes / caveats

- The SVP wiki mentions "Python 3.12 specifically". VapourSynth R7x supports
  Python 3.12 **or later** (3.13/3.14 fine); Debian 13 ships 3.13. If SVP
  Manager itself complains about the Python version, that is an SVP-side
  limitation, not this build.
- `mpv-build` builds **git master** libplacebo/ffmpeg/mpv, so versions are
  tracked to upstream volatile. Use `--mpv-release` if you want stability.
- Build deps on Debian: package is `glslang-dev` (not `libglslang-dev`).

## License

MIT — see [LICENSE](LICENSE).