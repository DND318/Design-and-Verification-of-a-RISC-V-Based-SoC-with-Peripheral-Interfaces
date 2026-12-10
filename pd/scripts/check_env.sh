#!/usr/bin/env bash
# Check that this WSL machine can run OpenLane 2 (Docker mode) for the sky130 layout
OL_VER=${OL_VER:-2.3.10}
VENV=${VENV:-$HOME/ol2-venv}
ok()   { printf "  [ OK ]  %s\n" "$*"; }
bad()  { printf "  [MISS]  %s\n" "$*"; NBAD=$((NBAD+1)); }
info() { printf "  [INFO]  %s\n" "$*"; }
NBAD=0

echo "== System =="
info "$(grep PRETTY_NAME /etc/os-release | cut -d= -f2 | tr -d '"')"
grep -qi microsoft /proc/version && info "WSL kernel: $(uname -r)" || info "Kernel: $(uname -r)"
info "CPU cores: $(nproc)"
MEM=$(awk '/MemTotal/ {printf "%.1f", $2/1048576}' /proc/meminfo)
info "RAM seen by Linux: ${MEM} GB"
awk -v m="$MEM" 'BEGIN{exit !(m>=4)}' && ok "RAM >= 4 GB" || bad "RAM < 4 GB: raise memory= in %UserProfile%\\.wslconfig"
FREE=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc 0-9)
[ "$FREE" -ge 15 ] && ok "Free disk in \$HOME: ${FREE} GB (need ~15 GB: image ~8 GB + PDK ~3 GB)" \
                   || bad "Free disk in \$HOME: ${FREE} GB (need ~15 GB)"
case "$PWD" in /mnt/[a-z]/*) info "You are on a Windows drive ($PWD): works, but runs are faster inside ~ (Linux disk)";; esac
[ "$(ps -p 1 -o comm=)" = systemd ] && ok "systemd is PID 1" || info "systemd not running (only matters for docker.io inside WSL)"

echo "== Python =="
if command -v python3 >/dev/null; then
  PV=$(python3 -c 'import sys;print("%d.%d"%sys.version_info[:2])')
  python3 -c 'import sys;exit(not(sys.version_info>=(3,8)))' && ok "python3 $PV" || bad "python3 $PV is too old (need >= 3.8)"
  python3 -c 'import venv,ensurepip' 2>/dev/null && ok "python3-venv" || bad "python3-venv: sudo apt install python3-venv python3-pip"
else bad "python3: sudo apt install python3 python3-venv python3-pip"; fi

echo "== Docker =="
if command -v docker >/dev/null; then
  ok "docker client: $(docker --version | cut -d, -f1)"
  if docker info >/dev/null 2>&1; then
    SV=$(docker info --format '{{.ServerVersion}}' 2>/dev/null)
    ok "docker daemon reachable without sudo (server $SV)"
    docker info 2>/dev/null | grep -qi "docker desktop" && info "engine: Docker Desktop (WSL integration)" || info "engine: docker inside WSL"
    docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "openlane2:$OL_VER" \
      && ok "image ghcr.io/efabless/openlane2:$OL_VER already pulled" \
      || info "image openlane2:$OL_VER not pulled yet (make smoke pulls it, ~8 GB)"
  elif sudo -n docker info >/dev/null 2>&1; then
    bad "docker works only with sudo: sudo usermod -aG docker \$USER, then wsl --shutdown and reopen"
  else
    bad "docker daemon not running: start Docker Desktop (Settings > Resources > WSL integration > Ubuntu) or sudo service docker start"
  fi
else
  bad "docker not installed: Docker Desktop for Windows with WSL integration, or sudo apt install docker.io"
fi

echo "== OpenLane 2 =="
if [ -x "$VENV/bin/openlane" ]; then
  ok "openlane $("$VENV/bin/openlane" --version 2>/dev/null | tail -1) in $VENV"
elif command -v openlane >/dev/null; then
  ok "openlane in PATH: $(command -v openlane)"
else
  bad "openlane not installed: make -C pd install"
fi
if [ -d "$HOME/.volare/sky130A" ]; then ok "sky130A PDK in ~/.volare"; else info "sky130A PDK not downloaded yet (make smoke downloads it)"; fi
command -v git >/dev/null && ok "git" || bad "git"
command -v make >/dev/null && ok "make" || bad "make"

echo
[ $NBAD -eq 0 ] && echo "RESULT: ready, next step: make -C pd smoke" || echo "RESULT: $NBAD item(s) missing, fix the [MISS] lines above"
