#!/bin/bash
set -euo pipefail

GODOT_VERSION="${GODOT_VERSION:-4.8-stable}"

# Install just (task runner)
curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --to /usr/local/bin

# Install Godot
godot_tmp="$(mktemp -d)"
trap 'rm -rf "${godot_tmp:-}"' EXIT
curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" -o "${godot_tmp}/godot.zip"
unzip -q "${godot_tmp}/godot.zip" -d "${godot_tmp}"
sudo mv "${godot_tmp}/Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot
rm -rf "${godot_tmp}"
godot_tmp=""

# Python tools (minimal)
pip install -q gdtoolkit

# Import project
cd /workspaces/"${PWD##*/}"
godot --headless --import --quit 2>/dev/null || true

echo "Ready. Run 'just' for commands."
