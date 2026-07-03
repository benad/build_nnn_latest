#!/usr/bin/env bash

set -Eeuo pipefail

echo "Updating apt package list..."
sudo apt-get update

echo "Installing base dependencies and arm64 cross-compiler..."
sudo apt-get install -y build-essential curl tar make file pkg-config \
    gcc-aarch64-linux-gnu

echo "Setting up arm64 multiarch..."
sudo dpkg --add-architecture arm64

# Note: On standard Ubuntu, arm64 packages are in ports.ubuntu.com.
# If apt update fails here because ports is not configured, the user might need
# to update their sources.list. Usually, adding the architecture is enough for some configurations.
echo "Updating apt package list for arm64..."
sudo apt-get update || echo "Warning: apt-get update had errors. You may need to configure ports.ubuntu.com in your sources.list for arm64."

echo "Installing target (arm64) dependencies for nnn..."
sudo apt-get install -y libncurses-dev:arm64

echo "Installing target (arm64) optional dependencies..."
sudo apt-get install -y libreadline-dev:arm64 libgpm-dev:arm64 || echo "Warning: Optional arm64 packages failed to install, proceeding anyway."

echo "Arm64 dependencies installed successfully!"
