#!/usr/bin/env bash
set -euo pipefail

if [ "$EUID" -eq 0 ]; then
  echo "Error: Run this script as your normal user (with sudo privileges), not as root."
  exit 1
fi

echo "==> [1/6] Updating system and installing base + build packages..."
sudo apt update && sudo apt upgrade -y
sudo apt install -y \
  seatd libseat-dev dbus dbus-x11 xwayland xserver-xorg-core \
  mesa-vulkan-drivers libvulkan-dev pipewire pipewire-pulse wireplumber \
  sddm foot fuzzel zsh neovim curl wget git ca-certificates gpg \
  meson ninja-build cmake pkg-config wayland-protocols hwdata \
  libwayland-dev libdrm-dev libxkbcommon-dev libinput-dev \
  libpixman-1-dev libdisplay-info-dev libliftoff-dev \
  libxcb1-dev libxcb-icccm4-dev libxcb-randr0-dev libxcb-composite0-dev \
  libxcb-ewmh-dev libxcb-res0-dev libxcb-xinput-dev libx11-xcb-dev \
  libcjson-dev libpcre2-dev libpangocairo-1.0-0 libpango1.0-dev \
  glslang-tools spirv-tools libgbm-dev libegl-dev libgles-dev

echo "==> [2/6] Configuring groups, runit services, and Zsh..."
sudo groupadd -f seat
sudo usermod -aG seat,video,input "$USER"
sudo dbus-uuidgen --ensure=/etc/machine-id || true

for svc in dbus seatd sddm; do
  if [ -d "/etc/sv/$svc" ] && [ ! -e "/etc/runit/runsvdir/default/$svc" ]; then
    sudo ln -s "/etc/sv/$svc" /etc/runit/runsvdir/default/
  fi
done

sudo chsh -s "$(which zsh)" "$USER"

echo "==> [3/6] Installing Firefox Nightly..."
sudo install -d -m 0755 /etc/apt/keyrings
wget -q https://packages.mozilla.org/apt/repo-signing-key.gpg -O- | \
  sudo tee /etc/apt/keyrings/packages.mozilla.org.asc > /dev/null

sudo tee /etc/apt/sources.list.d/mozilla.sources > /dev/null << 'EOF'
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc
EOF

sudo apt update && sudo apt install -y firefox-nightly

echo "==> [4/6] Installing Fresh IDE (non-fatal if upstream URL changes)..."
mkdir -p "$HOME/.local/bin"
curl -fsSL https://raw.githubusercontent.com/sinelaw/fresh/refs/heads/master/scripts/install.sh | sh || \
  echo "Warning: Fresh IDE installer failed; you can install it manually later."

echo "==> [5/6] Building and installing wlroots, scenefx, and MangoWM..."
mkdir -p "$HOME/src"
cd "$HOME/src"

[ -d "wlroots" ] || git clone https://gitlab.freedesktop.org/wlroots/wlroots.git
cd wlroots
git fetch --tags
git checkout "$(git tag -l '0.20.*' | sort -V | tail -n1)"
meson setup build -Dprefix=/usr --wipe 2>/dev/null || meson setup build -Dprefix=/usr
sudo ninja -C build install
cd ..

[ -d "scenefx" ] || git clone https://github.com/wlrfx/scenefx.git
cd scenefx
git fetch --tags
git checkout "$(git tag -l '*0.5*' | sort -V | tail -n1)"
meson setup build -Dprefix=/usr --wipe 2>/dev/null || meson setup build -Dprefix=/usr
sudo ninja -C build install
cd ..

[ -d "mango" ] || git clone https://github.com/mangowm/mango.git
cd mango
meson setup build -Dprefix=/usr --buildtype=release --wipe 2>/dev/null || meson setup build -Dprefix=/usr --buildtype=release
sudo ninja -C build install
cd "$HOME"

sudo mkdir -p /usr/share/wayland-sessions
sudo tee /usr/share/wayland-sessions/mango.desktop > /dev/null << 'EOF'
[Desktop Entry]
Name=MangoWM
Comment=Lightweight wlroots Wayland compositor
Exec=mango
Type=Application
DesktopNames=MangoWM
EOF

echo "==> [6/6] Writing MangoWM, Foot, Fuzzel, and Zsh configs..."
mkdir -p "$HOME/.config/mango" "$HOME/.config/foot" "$HOME/.config/fuzzel"

cat << 'EOF' > "$HOME/.config/mango/config.conf"
# --- Layout: Hyprland-style Dwindle ---
default_layout=dwindle
dwindle_split_ratio=0.5
dwindle_smart_split=1
dwindle_preserve_split=1
dwindle_drop_simple_split=1

# --- Focus & Input ---
sloppyfocus=1
warpcursor=1
focus_cross_monitor=1
repeat_rate=35
repeat_delay=250
tap_to_click=1
natural_scrolling=0

# --- Gaps, Borders & Minimal Visuals ---
gappih=6
gappiv=6
gappoh=8
gappov=8
borderpx=2
focuscolor=0x89b4faff
bordercolor=0x313244ff
animations=1
blur=0
shadows=0

# --- Core App Keybinds ---
bind=SUPER,Return,spawn,foot
bind=SUPER,Space,spawn,fuzzel
bind=SUPER,b,spawn,firefox-nightly
bind=SUPER,q,killclient,
bind=SUPER,m,quit,
bind=SUPER+SHIFT,r,reload_config,

# --- Window State & Dwindle Controls ---
bind=SUPER,v,togglefloating,
bind=SUPER,f,togglefullscreen,
bind=SUPER,j,dwindle_toggle_split_direction,

# --- Focus Movement (WASD + Arrows) ---
bind=SUPER,a,focusdir,left
bind=SUPER,d,focusdir,right
bind=SUPER,w,focusdir,up
bind=SUPER,s,focusdir,down
bind=SUPER,Left,focusdir,left
bind=SUPER,Right,focusdir,right
bind=SUPER,Up,focusdir,up
bind=SUPER,Down,focusdir,down

# --- Swap / Move Windows ---
bind=SUPER+SHIFT,a,exchange_client,left
bind=SUPER+SHIFT,d,exchange_client,right
bind=SUPER+SHIFT,w,exchange_client,up
bind=SUPER+SHIFT,s,exchange_client,down
bind=SUPER+SHIFT,Left,exchange_client,left
bind=SUPER+SHIFT,Right,exchange_client,right
bind=SUPER+SHIFT,Up,exchange_client,up
bind=SUPER+SHIFT,Down,exchange_client,down

# --- Workspaces / Tags (1-9) ---
bind=SUPER,1,view,1
bind=SUPER,2,view,2
bind=SUPER,3,view,3
bind=SUPER,4,view,4
bind=SUPER,5,view,5
bind=SUPER,6,view,6
bind=SUPER,7,view,7
bind=SUPER,8,view,8
bind=SUPER,9,view,9

bind=SUPER+SHIFT,1,tag,1
bind=SUPER+SHIFT,2,tag,2
bind=SUPER+SHIFT,3,tag,3
bind=SUPER+SHIFT,4,tag,4
bind=SUPER+SHIFT,5,tag,5
bind=SUPER+SHIFT,6,tag,6
bind=SUPER+SHIFT,7,tag,7
bind=SUPER+SHIFT,8,tag,8
bind=SUPER+SHIFT,9,tag,9

# --- Mouse Binds ---
mousebind=SUPER,btn_left,moveresize,curmove
mousebind=SUPER,btn_right,moveresize,curresize
EOF

cat << 'EOF' > "$HOME/.config/foot/foot.ini"
[main]
font=monospace:size=11
pad=8x8

[colors]
alpha=0.95
background=1e1e2e
foreground=cdd6f4
EOF

cat << 'EOF' > "$HOME/.config/fuzzel/fuzzel.ini"
[main]
terminal=foot
width=35
lines=10
horizontal-pad=16
vertical-pad=12

[colors]
background=1e1e2eee
text=cdd6f4ff
selection=313244ff
selection-text=89b4faff
border=89b4faff
EOF

cat << 'EOF' > "$HOME/.zshrc"
export PATH="$HOME/.local/bin:$PATH"
export EDITOR="nvim"

HISTFILE="$HOME/.zsh_history"
HISTSIZE=10000
SAVEHIST=10000
setopt SHARE_HISTORY HIST_IGNORE_DUPS

autoload -Uz compinit && compinit
PS1='%F{blue}%~%f %# '
EOF

echo "Setup complete! Reboot with: sudo reboot"
