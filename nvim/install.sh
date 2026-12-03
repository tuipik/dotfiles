#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=../lib/distro.sh
source "$DOTFILES_DIR/lib/distro.sh"

NVIM_SOURCE="$SCRIPT_DIR"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
NVIM_TARGET="$CONFIG_DIR/nvim"

machine="$(uname -m)"
case "$machine" in
    x86_64) arch=x86_64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo "Unsupported Neovim architecture: $machine" >&2; exit 1 ;;
esac

asset="nvim-linux-$arch"
NVIM_URL="https://github.com/neovim/neovim/releases/latest/download/$asset.tar.gz"

log() {
    printf '\n==> %s\n' "$1"
}

# ---------------------------------------------------------------------------
# System dependencies
# ---------------------------------------------------------------------------

log "Installing system dependencies"

case "$DISTRO_FAMILY" in
    debian)
        install_packages \
            ca-certificates \
            curl \
            git \
            build-essential \
            unzip \
            ripgrep \
            fd-find \
            npm

        # Debian/Ubuntu provides fd as `fdfind`.
        if ! command_exists fd && command_exists fdfind; then
            sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd
        fi
        ;;

    arch)
        install_packages \
            ca-certificates \
            curl \
            git \
            base-devel \
            unzip \
            ripgrep \
            fd \
            npm \
            tree-sitter-cli
        ;;
esac

# ---------------------------------------------------------------------------
# Neovim
# ---------------------------------------------------------------------------

log "Installing latest stable Neovim"

tmp_dir="$(mktemp -d)"
stage=""
cleanup() {
    rm -rf -- "$tmp_dir"
    if [[ -n "$stage" ]]; then
        sudo rm -rf -- "$stage"
    fi
}
trap cleanup EXIT

archive="$tmp_dir/$asset.tar.gz"
curl -fL "$NVIM_URL" -o "$archive"

# Identical downloads reuse a release, even when installed concurrently.
digest="$(sha256sum < "$archive")"
release="/opt/$asset-${digest%% *}"
if [[ ! -d "$release" ]]; then
    stage="$(sudo mktemp -d /opt/.nvim-install.XXXXXXXX)"
    sudo tar --no-same-owner -xzf "$archive" -C "$stage" "$asset"
    if ! sudo mv -T "$stage/$asset" "$release"; then
        # Another installer may have published this release first.
        [[ -d "$release" ]] || exit 1
    fi
fi

"$release/bin/nvim" --version >/dev/null
sudo ln -sfT "$release/bin/nvim" /usr/local/bin/nvim

log "Installed Neovim"

/usr/local/bin/nvim --version | head -3

# ---------------------------------------------------------------------------
# Neovim configuration
# ---------------------------------------------------------------------------

log "Configuring Neovim"

mkdir -p "$CONFIG_DIR"

if [ -L "$NVIM_TARGET" ]; then
    current_target="$(readlink -f "$NVIM_TARGET")"

    if [ "$current_target" = "$NVIM_SOURCE" ]; then
        echo "Neovim symlink already configured."
    else
        echo "Replacing existing Neovim symlink:"
        echo "  $NVIM_TARGET -> $current_target"

        rm "$NVIM_TARGET"
        ln -s "$NVIM_SOURCE" "$NVIM_TARGET"
    fi

elif [ -e "$NVIM_TARGET" ]; then
    backup="${NVIM_TARGET}.backup.$(date +%Y%m%d-%H%M%S)"

    echo "Backing up existing Neovim config:"
    echo "  $NVIM_TARGET -> $backup"

    mv "$NVIM_TARGET" "$backup"
    ln -s "$NVIM_SOURCE" "$NVIM_TARGET"

else
    ln -s "$NVIM_SOURCE" "$NVIM_TARGET"
fi

echo
echo "Configured:"
ls -ld "$NVIM_TARGET"

# ---------------------------------------------------------------------------
# Plugins
# ---------------------------------------------------------------------------

log "Installing Neovim plugins"

/usr/local/bin/nvim --headless "+Lazy! sync" +qa

# ---------------------------------------------------------------------------
# Verification
# ---------------------------------------------------------------------------

log "Verifying installation"

/usr/local/bin/nvim --headless "+qa"

echo
echo "Neovim:"
/usr/local/bin/nvim --version | head -1

echo
echo "Configuration:"
ls -ld "$NVIM_TARGET"

echo
echo "If this shell previously used another Neovim installation,"
echo "run:"
echo
echo "  rehash"

echo
echo "Done."
