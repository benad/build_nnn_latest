#!/usr/bin/env bash

set -Eeuo pipefail

echo "Updating apt package list..."
sudo apt-get update

echo "Installing required dependencies for nnn..."
sudo apt-get install -y build-essential curl tar make file pkg-config libncurses-dev

echo "Installing optional dependencies for readline support..."
sudo apt-get install -y libreadline-dev

echo "Installing optional dependencies for static build attempts..."
sudo apt-get install -y libgpm-dev

echo "All dependencies installed successfully!"
