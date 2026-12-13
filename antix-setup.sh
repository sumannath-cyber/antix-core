cat << 'EOF' > ~/github/antix-core/setup-mango.sh
#!/usr/bin/env bash
set -euo pipefail

# Ensure we are not running directly as root so $HOME and user configs stay intact
if [ "$(id -u)" -eq 0 ]; then
    echo "Run this script as your regular user (suman), not root. It will prompt for sudo when needed."
    exit 1
fi

SRC_DIR="$HOME/src"
mkdir -p "$SRC_DIR"

# Make sure /usr/local pkg-config and shared libraries are prioritized
export PKG_CONFIG_PATH="/usr/local/lib/pkgconfig:/usr/local/lib/x86_64-linux-gnu/pkgconfig:/usr/local/share/pkgconfig:${PKG_CONFIG_PATH:-}"
echo "/usr/local/lib" | sudo tee /etc/ld.so.conf.d/usr-local.conf >/dev/null
echo "/usr/local/lib/x86_64-linux-gnu" | sudo tee -a /etc/ld.so.conf.d/usr-local.conf >/dev/null

echo "=== [1/7] Installing system packages, compiler toolchain, and build dependencies ==="
sudo apt update
sudo apt install -y \
    build-essential \
    git \
    curl \
    wget \
    ca-certificates \
    pkg-config \
    meson \
    ninja-build \
    cmake \
    hwdata \
    glslang-tools \
    libffi-dev \
    libexpat1-dev \
    libxml2-dev \
    libdrm-dev \
    libgbm-dev \
    libegl-dev \
    libgles-dev \
    libvulkan-dev \
    libinput-dev \
    libxkbcommon-dev \
    libpixman-1-dev \
    libseat-dev \
    seatd \
    libdisplay-info-dev \
    libliftoff-dev \
    liblcms2-dev \
    libudev-dev \
    libsystemd-dev || true

# Install desktop, audio, launcher, terminal, and login manager stack
sudo apt install -y \
    sddm \
    dbus \
    dbus-x11 \
    polkitd \
    foot \
    fuzzel \
    zsh \
    neovim \
    wl-clipboard \
    grim \
    slurp \
    swaybg \
    mako-notifier \
    pipewire \
    pipewire-pulse \
    wireplumber \
    pavucontrol \
    brightnessctl \
    fonts-jetbrains-mono \
    fonts-noto-color-emoji \
    xdg-desktop-portal \
    xdg-desktop-portal-wlr

echo "=== [2/7] Enabling essential runit services (dbus, seatd, sddm) ==="
sudo mkdir -p /etc/sv /etc/runit/runsvdir/default

for svc in dbus seatd sddm; do
    if [ -d "/etc/sv/$svc" ] && [ ! -e "/etc/runit/runsvdir/default/$svc" ]; then
        sudo ln -s "/etc/sv/$svc" "/etc/runit/runsvdir/default/$svc"
    fi
done

# Add user to seat, video, input, and audio groups for rootless Wayland access
sudo usermod -aG video,input,audio "$USER"
if getent group seat >/dev/null; then
    sudo usermod -aG seat "$USER"
fi

echo "=== [3/7] Building Wayland 1.24.0 & Wayland-Protocols 1.44 into /usr/local ==="
cd "$SRC_DIR"
if [ ! -d "wayland" ]; then
    git clone --depth 1 --branch 1.24.0 https://gitlab.freedesktop.org/wayland/wayland.git
fi
rm -rf wayland/build
meson setup wayland/build wayland --prefix=/usr/local -Ddocumentation=false -Dtests=false
ninja -C wayland/build
sudo ninja -C wayland/build install
sudo ldconfig

cd "$SRC_DIR"
if [ ! -d "wayland-protocols" ]; then
    git clone --depth 1 --branch 1.44 https://gitlab.freedesktop.org/wayland/wayland-protocols.git
fi
rm -rf wayland-protocols/build
meson setup wayland-protocols/build wayland-protocols --prefix=/usr/local -Dtests=false
ninja -C wayland-protocols/build
sudo ninja -C wayland-protocols/build install

echo "=== [4/7] Building wlroots 0.20.2 ==="
cd "$SRC_DIR"
if [ ! -d "wlroots" ]; then
    git clone --depth 1 --branch 0.20.2 https://gitlab.freedesktop.org/wlroots/wlroots.git
fi
rm -rf wlroots/build
meson setup wlroots/build wlroots \
    --prefix=/usr/local \
    --buildtype=release \
    -Dxwayland=disabled \
    -Dexamples=false
ninja -C wlroots/build
sudo ninja -C wlroots/build install
sudo ldconfig

echo "=== [5/7] Building scenefx 0.5 ==="
cd "$SRC_DIR"
if [ ! -d "scenefx" ]; then
    git clone --depth 1 --branch 0.5 https://github.com/wlrfx/scenefx.git
fi
rm -rf scenefx/build
meson setup scenefx/build scenefx \
    --prefix=/usr/local \
    --buildtype=release \
    -Dexamples=false
ninja -C scenefx/build
sudo ninja -C scenefx/build install
sudo ldconfig

echo "=== [6/7] Building MangoWM (MangoWC) ==="
cd "$SRC_DIR"
if [ ! -d "mangowc" ]; then
    git clone --depth 1 https://github.com/DreamMaoMao/mangowc.git
fi
rm -rf mangowc/build
meson setup mangowc/build mangowc \
    --prefix=/usr/local \
    --buildtype=release
ninja -C mangowc/build
sudo ninja -C mangowc/build install
sudo ldconfig

# Register MangoWM Wayland session for SDDM
sudo mkdir -p /usr/share/wayland-sessions
sudo tee /usr/share/wayland-sessions/mango.desktop >/dev/null << 'DESKTOP'
[Desktop Entry]
Name=MangoWM
Comment=Minimalist Wayland Compositor
Exec=/usr/local/bin/mango
Type=Application
DesktopNames=mango
DESKTOP

echo "=== [7/7] Installing Firefox Nightly, Fresh IDE, and writing dotfiles ==="
# Firefox Nightly into /opt/firefox
if [ ! -d "/opt/firefox" ]; then
    cd /tmp
    wget -O firefox-nightly.tar.xz "https://download.mozilla.org/?product=firefox-nightly-latest-ssl&os=linux64&lang=en-US"
    sudo tar -xf firefox-nightly.tar.xz -C /opt
    sudo ln -sf /opt/firefox/firefox /usr/local/bin/firefox-nightly
    rm -f firefox-nightly.tar.xz
fi

# Fresh IDE (latest x86_64 release binary)
if [ ! -f "/usr/local/bin/fresh" ]; then
    FRESH_URL=$(curl -s https://api.github.com/repos/sinelaw/fresh/releases/latest \
        | grep "browser_download_url" \
        | grep -E "linux.*x86_64|x86_64.*linux" \
        | grep -v "\.deb" \
        | head -n 1 \
        | cut -d '"' -f 4 || true)
    if [ -n "$FRESH_URL" ]; then
        cd /tmp
        curl -L "$FRESH_URL" -o fresh-release
        if file fresh-release | grep -q "gzip\|xz\|tar"; then
            mkdir -p /tmp/fresh-extract
            tar -xf fresh-release -C /tmp/fresh-extract
            FRESH_BIN=$(find /tmp/fresh-extract -type f -name "fresh" | head -n 1)
            [ -n "$FRESH_BIN" ] && sudo install -m 755 "$FRESH_BIN" /usr/local/bin/fresh
            rm -rf /tmp/fresh-extract
        else
            sudo install -m 755 fresh-release /usr/local/bin/fresh
        fi
        rm -f fresh-release
    fi
fi

# Set Zsh as default shell
if command -v zsh >/dev/null; then
    sudo chsh -s "$(command -v zsh)" "$USER"
fi

# Foot configuration (with Sixel support enabled)
mkdir -p "$HOME/.config/foot"
cat << 'FOOT' > "$HOME/.config/foot/foot.ini"
[main]
font=JetBrains Mono:size=10
pad=8x8
term=foot

[scrollback]
lines=5000

[colors]
alpha=0.92
background=111116
foreground=d8dee9

[sixel]
enabled=yes
FOOT

# Fuzzel configuration
mkdir -p "$HOME/.config/fuzzel"
cat << 'FUZZEL' > "$HOME/.config/fuzzel/fuzzel.ini"
[main]
font=JetBrains Mono:size=10
terminal=foot
width=36
lines=10
inner-pad=8
vertical-pad=8
horizontal-pad=12

[colors]
background=111116ee
text=d8dee9ff
match=88c0d0ff
selection=2e3440ff
selection-text=eceff4ff
border=4c566aff

[border]
width=1
radius=6
FUZZEL

# MangoWM configuration (Hyprland-style dwindle + hover-to-focus + warp cursor)
mkdir -p "$HOME/.config/mango"
cat << 'MANGO' > "$HOME/.config/mango/config.conf"
# Layout & Focus
new_is_master=0
default_layout=dwindle
sloppyfocus=1
warpcursor=1

# Gaps & Borders
gappih=6
gappiv=6
gappoh=8
gappov=8
borderpx=2
focuscolor=0x88c0d0ff
bordercolor=0x3b4252ff

# Input
repeat_rate=35
repeat_delay=250
tap_to_click=1
natural_scrolling=0

# Autostart
exec-once=dbus-update-activation-environment --all
exec-once=mako
exec-once=swaybg -c '#111116'
exec-once=/usr/libexec/pipewire-launcher || (pipewire & wireplumber &)

# Core Keybinds (Super = Logo)
bind=SUPER,Return,spawn,foot
bind=SUPER,D,spawn,fuzzel
bind=SUPER,B,spawn,firefox-nightly
bind=SUPER,Q,killclient,
bind=SUPER+SHIFT,E,quit,

# Focus (WASD + Arrows)
bind=SUPER,W,focusdir,up
bind=SUPER,S,focusdir,down
bind=SUPER,A,focusdir,left
bind=SUPER,D,focusdir,right
bind=SUPER,Up,focusdir,up
bind=SUPER,Down,focusdir,down
bind=SUPER,Left,focusdir,left
bind=SUPER,Right,focusdir,right

# Move Windows (Super + Shift + WASD)
bind=SUPER+SHIFT,W,exchange_client,up
bind=SUPER+SHIFT,S,exchange_client,down
bind=SUPER+SHIFT,A,exchange_client,left
bind=SUPER+SHIFT,D,exchange_client,right

# Floating & Fullscreen
bind=SUPER,V,togglefloating,
bind=SUPER,F,togglefullscreen,

# Tags / Workspaces (1-9)
bind=SUPER,1,view,1
bind=SUPER,2,view,2
bind=SUPER,3,view,3
bind=SUPER,4,view,4
bind=SUPER,5,view,5
bind=SUPER+SHIFT,1,tag,1
bind=SUPER+SHIFT,2,tag,2
bind=SUPER+SHIFT,3,tag,3
bind=SUPER+SHIFT,4,tag,4
bind=SUPER+SHIFT,5,tag,5

# Screenshots
bind=,Print,spawn,sh -c 'grim -g "$(slurp)" - | wl-copy'

# Mouse Bindings
mousebind=SUPER,btn_left,moveresize,curmove
mousebind=SUPER,btn_right,moveresize,curresize
MANGO

# Basic Zsh config
cat << 'ZSHRC' > "$HOME/.zshrc"
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
export EDITOR="nvim"
export MOZ_ENABLE_WAYLAND=1

HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt SHARE_HISTORY

PROMPT='%F{cyan}%n@%m%f %F{blue}%~%f %# '
alias ls='ls --color=auto'
alias ll='ls -lh'
ZSHRC

echo "=== Setup complete! Reboot your system and select MangoWM in SDDM. ==="
EOF
chmod +x ~/github/antix-core/setup-mango.sh
