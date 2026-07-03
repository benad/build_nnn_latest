# build-nnn-latest.sh maintenance notes

## Purpose

`build-nnn-latest.sh` builds the latest `jarun/nnn` release from source in a non-interactive way, with:

- structured logging to a timestamped log file
- explicit error traps showing failed command and line number
- static-first build attempt, with dynamic fallback
- cross-compilation support via `--target-arch`
- architecture-aware output naming (`uname -m` or target arch)
- SHA256 artifact generation

---

## Current build strategy

1. Fetch latest release tag from GitHub API (`/repos/jarun/nnn/releases/latest`).
2. Download source tarball for that tag.
3. Try static build first (`make O_STATIC=1 strip`) when enabled.
4. If static cannot be produced, fall back to dynamic (`make strip`), preserving non-interactive behavior.

The script intentionally degrades gracefully instead of failing early when optional static prerequisites are missing.

---

## Ubuntu package guidance

Two helper scripts are provided to automate dependency installation:

1. `nnn-install-dependencies.sh`: Installs required host (`amd64`) build tools and optional libraries for readline and static linking (`libreadline-dev`, `libgpm-dev`).
2. `nnn-install-dependencies-arm64.sh`: Configures Ubuntu multiarch and installs the `aarch64` cross-compiler and target libraries (`libncurses-dev:arm64`, etc.).

Notes:
- If readline headers are unavailable, script builds with `O_NORL=1`.
- If `pkg-config` is unavailable, script continues with fallback linker behavior.

---

## Why ncurses/tinfo combinations are attempted

`nnn` uses wide-character ncurses APIs, so wide curses linking (`ncursesw`) is often required.

On some distros/builds (especially static linking), terminfo symbols may live in a separate library (`tinfo`), and link outcomes depend on packaging and symbol resolution order. This is why static attempts cycle through several candidates, including:

- `-lncursesw -ltinfow`
- `-lncursesw -ltinfo`
- `-lncurses -ltinfow`
- `-lncurses -ltinfo`

This specifically addresses ARM/static failures like undefined references to:

- `erasechar_sp`
- `killchar_sp`
- `SP`

which are consistent with ncurses/terminfo split or mismatched static link sets.

---

## Cross-compilation (arm64)

When `--target-arch arm64` is provided:
- The script automatically switches to the `aarch64-linux-gnu-gcc` compiler.
- It uses the standard `pkg-config` but configures `PKG_CONFIG_LIBDIR` and `PKG_CONFIG_SYSROOT_DIR` to find the cross-compiled target libraries in `/usr/lib/aarch64-linux-gnu/`.
- It uses `aarch64-linux-gnu-strip` for binary stripping.
- Target libraries (like `libncurses-dev:arm64`) must be exactly the same version as their host counterparts on Ubuntu multiarch. See `README.md` for instructions on syncing APT mirrors.

---

## Known limitations

- “Static” with glibc is not always fully self-contained in practice (toolchain/runtime nuances).
- Environments missing static variants of required libs will fall back to dynamic.
- `make` output can still print benign warnings from upstream Makefile probes (e.g., missing `pkg-config`), even when build succeeds.

---

## Maintenance checklist (when updating script)

1. Keep all paths absolute before entering source tree (`OUTDIR`, `LOG_FILE`, optional `WORKDIR`).
2. Preserve non-interactive behavior (`set -Eeuo pipefail`, no prompts).
3. Preserve explicit logging around each build path and fallback decision.
4. After edits, validate with:
   - `bash -n build-nnn-latest.sh`
   - `./build-nnn-latest.sh --help`
   - `./build-nnn-latest.sh --dynamic-only --outdir ./out-nnn-test`
   - `./build-nnn-latest.sh --prefer-static --outdir ./out-nnn-test`
5. Confirm artifact + checksum are emitted and named as expected.

---

## If upstream `nnn` build flags change

Watch for changes in `jarun/nnn` Makefile around:

- `O_STATIC`
- `O_NORL`
- curses/readline link defaults

If upstream changes build toggles, update script argument wiring first, then update this notes file.

---

## Future improvement ideas

- Optional `--tag <vX.Y>` override for reproducible builds.
- Optional checksum/signature verification of downloaded source tarball.
- Optional “strict static only” mode that fails instead of falling back.
- Optional archive output (`tar.gz`) containing binary + checksum + build metadata.
