# nnn Build Scripts

This repository contains scripts to automatically fetch and build the latest version of the `nnn` file manager from source, including support for cross-compiling to `arm64`.

**Note:** The build and install scripts in this repository were specifically designed and tested for **Ubuntu 24**.
## Files

- `build-nnn-latest.sh`: The main build script.
- `nnn-install-dependencies.sh`: Installs standard host (`amd64`) dependencies.
- `nnn-install-dependencies-arm64.sh`: Installs cross-compilation dependencies for `arm64`.
- `build-docker-amd64-static.sh`: Builds a static `amd64` binary using an `ubuntu:noble` Docker container.
- `build-docker-arm64-static.sh`: Builds a static `arm64` binary using an `ubuntu:noble` Docker container.

## Building with Docker (Recommended)

To avoid installing build dependencies on your host system, you can use the provided Docker build scripts. These scripts spin up an `ubuntu:noble` container, install all necessary dependencies (including multiarch setup for `arm64`), perform a static build, and copy the results back to your host.

To build for `amd64`:
```bash
./build-docker-amd64-static.sh ./out
```

To cross-compile for `arm64` (from an `amd64` host):
```bash
./build-docker-arm64-static.sh ./out
```

The statically linked binary and build logs will be placed in the `./out/` directory.

## Basic Usage (Host Architecture)

To build `nnn` for your current host architecture:

1. Install dependencies:
   ```bash
   sudo ./nnn-install-dependencies.sh
   # You may also want optional packages for a static build and readline support:
   sudo apt install -y libreadline-dev libgpm-dev
   ```

2. Run the build script:
   ```bash
   ./build-nnn-latest.sh --prefer-static
   ```

The compiled binary will be placed in the `./out/` directory.

## Cross-Compiling for arm64 on Ubuntu

Ubuntu multiarch requires that when you install host (`amd64`) and target (`arm64`) development libraries simultaneously, they must be the exact same version. Because the `arm64` packages come from `ports.ubuntu.com` and `amd64` packages usually come from standard mirrors, they can sometimes fall out of sync if your local mirror is lagging.

### 1. Configure Ubuntu Repositories for Cross-Compilation

To ensure packages are in sync, you should configure your APT sources so that `amd64` uses the official main archive and `arm64` uses the official ports archive.

Modify your `/etc/apt/sources.list.d/ubuntu.sources` file (or create a new `.sources` file) with the following configuration:

```text
Architectures: amd64
Types: deb
URIs: http://archive.ubuntu.com/ubuntu/
Suites: noble noble-updates noble-backports
Components: main universe restricted multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Architectures: amd64
Types: deb
URIs: http://security.ubuntu.com/ubuntu/
Suites: noble-security
Components: main universe restricted multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Architectures: arm64
Types: deb
URIs: http://ports.ubuntu.com/ubuntu-ports/
Suites: noble noble-updates noble-backports noble-security
Components: main universe restricted multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
```

Update your package lists after modifying the sources:
```bash
sudo apt-get update
```

### 2. Install Cross-Compilation Dependencies

Run the provided script to install the `gcc-aarch64-linux-gnu` cross-compiler and the target architecture libraries (`libncurses-dev:arm64`, etc.):

```bash
./nnn-install-dependencies-arm64.sh
```

### 3. Build for arm64

Run the build script with the `--target-arch arm64` flag:

```bash
./build-nnn-latest.sh --target-arch arm64 --prefer-static
```

The compiled `aarch64` binary will be placed in the `./out/` directory.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
