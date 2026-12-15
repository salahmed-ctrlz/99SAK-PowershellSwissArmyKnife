#!/usr/bin/env bash
# =============================================================================
#  99SAK v3 - Swiss Army Knife for IT (Linux / bash edition)
#
#  Portable, single file, no dependencies beyond bash 4+, coreutils and
#  iproute2. Optional tools (nmcli, resolvectl, smartctl, ...) are detected
#  at runtime and used when present.
#
#  Usage:
#    ./99SAK.sh                      interactive menu (asks for root via sudo)
#    ./99SAK.sh flow dns             run a fix flow in its own terminal window
#    ./99SAK.sh run A7,G3            run commands by code, then exit
#    ./99SAK.sh run G6,G7 --save     same, and save each command's output to a file
#    ./99SAK.sh report               write the HTML system report
#    ./99SAK.sh download brave       install one program by id
#    ./99SAK.sh status               exit 0 when online, 1 when offline
#    ./99SAK.sh list                 print every command code
#    ./99SAK.sh selftest             non-destructive self test
#
#  Developer: Salah Eddine Medkour - https://salaheddinemedkour.me
#  Source:    https://github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife
#  License:   MIT
# =============================================================================

VERSION="3.0.0"
SELF="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || echo "$0")"
ROOT_DIR="$(cd "$(dirname "$SELF")" && pwd)"
SESSION_ID="$(head -c 4 /dev/urandom 2>/dev/null | od -An -tx1 | tr -d ' \n' | tr 'a-f' 'A-F')"
SESSION_START=$(date +%s)
ACTIONS=0
ERRORS=0
INVALID_STREAK=0
TASKS=0
LAST_CODE=""
LAST_INDEX=""
declare -a HISTORY=()
declare -a ACHIEVEMENTS=()
declare -A VISITED=()
set -o pipefail

if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ]; then
    echo "99SAK needs bash 4 or newer." >&2
    exit 1
fi

# -----------------------------------------------------------------------------
# Colors and layout
# -----------------------------------------------------------------------------

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    C_RESET=$'\e[0m'; C_DIM=$'\e[90m'; C_TEXT=$'\e[37m'; C_WHITE=$'\e[97m'
    C_CYAN=$'\e[36m'; C_YELLOW=$'\e[33m'; C_GREEN=$'\e[32m'; C_RED=$'\e[31m'
    C_MAGENTA=$'\e[35m'; C_INV=$'\e[30;46m'
else
    C_RESET=''; C_DIM=''; C_TEXT=''; C_WHITE=''; C_CYAN=''; C_YELLOW=''
    C_GREEN=''; C_RED=''; C_MAGENTA=''; C_INV=''
fi

have() { command -v "$1" >/dev/null 2>&1; }

term_width() {
    local w
    w=$(tput cols 2>/dev/null || echo 80)
    [ "$w" -gt 118 ] && w=118
    echo "$w"
}

divider() {
    local w; w=$(term_width)
    printf ' %s%s%s\n' "$C_DIM" "$(printf '%*s' $((w - 1)) '' | tr ' ' '-')" "$C_RESET"
}

section() { printf '\n  %s%s%s\n' "$C_CYAN" "${1^^}" "$C_RESET"; }

option() { printf '  %s[%s%3s%s]%s %s%s%s\n' "$C_DIM" "$C_YELLOW" "$1" "$C_DIM" "$C_RESET" "$C_TEXT" "$2" "$C_RESET"; }

status() {
    # status OK|WARN|FAIL|INFO|STEP message
    local tag color
    case "$1" in
        OK)   tag=' OK  '; color=$C_GREEN ;;
        WARN) tag='WARN '; color=$C_YELLOW ;;
        FAIL) tag='FAIL '; color=$C_RED ;;
        STEP) tag=' ... '; color=$C_DIM ;;
        *)    tag='INFO '; color=$C_CYAN ;;
    esac
    shift
    printf '  %s[%s%s%s]%s %s\n' "$C_DIM" "$color" "$tag" "$C_DIM" "$C_RESET" "$*"
}

kv() { printf '  %s%-22s%s %s\n' "$C_DIM" "$1" "$C_RESET" "$2"; }

bar() {
    # bar <percent> [width] [warn] [crit]
    local p=${1%%.*} w=${2:-10} warn=${3:-70} crit=${4:-90} filled color
    [ -z "$p" ] && p=0
    [ "$p" -lt 0 ] && p=0
    [ "$p" -gt 100 ] && p=100
    filled=$(( p * w / 100 ))
    if [ "$p" -ge "$crit" ]; then color=$C_RED; elif [ "$p" -ge "$warn" ]; then color=$C_YELLOW; else color=$C_GREEN; fi
    printf '%s[%s%s%s%s%s]%s %s%3d%%%s' "$C_DIM" "$color" "$(printf '%*s' "$filled" '' | tr ' ' '#')" \
        "$C_DIM" "$(printf '%*s' $((w - filled)) '' | tr ' ' '-')" "$C_DIM" "$C_RESET" "$color" "$p" "$C_RESET"
}

chip() { printf ' %s[%s%s%s]%s' "$C_DIM" "$2" "$1" "$C_DIM" "$C_RESET"; }

hints() {
    divider
    printf '  '
    local h
    for h in "$@"; do printf '%s%s%s %s%s%s   ' "$C_YELLOW" "${h%% *}" "$C_RESET" "$C_DIM" "${h#* }" "$C_RESET"; done
    printf '\n'
}

ask() {
    # ask "Prompt" -> REPLY (trimmed)
    printf '  %s%s%s %s>%s ' "$C_DIM" "$1" "$C_RESET" "$C_CYAN" "$C_RESET"
    IFS= read -r REPLY || { echo; exit 0; }
    REPLY="${REPLY#"${REPLY%%[![:space:]]*}"}"
    REPLY="${REPLY%"${REPLY##*[![:space:]]}"}"
}

confirm() {
    printf '\n  %s! %s%s\n' "$C_YELLOW" "$1" "$C_RESET"
    ask "Type YES to confirm"
    if [ "${REPLY^^}" = "YES" ]; then return 0; fi
    printf '  %sCancelled.%s\n' "$C_DIM" "$C_RESET"
    return 1
}

yesno() {
    # yesno "Question" default(y|n)
    local def=${2:-n}
    ask "$1 $( [ "$def" = y ] && echo '(Y/n)' || echo '(y/N)')"
    [ -z "$REPLY" ] && REPLY=$def
    [[ "${REPLY,,}" =~ ^y(es)?$ ]]
}

pause() { echo; ask "Press Enter to continue"; }

# -----------------------------------------------------------------------------
# Logging and output folders
# -----------------------------------------------------------------------------

LOG_DIR="$ROOT_DIR/Logs"
mkdir -p "$LOG_DIR" 2>/dev/null || LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/99sak"
mkdir -p "$LOG_DIR" 2>/dev/null
LOG_FILE="$LOG_DIR/$(date +%F).log"

log() {
    # log LEVEL message
    printf '%s  [%-8s]  [%s]  %s  (user:%s host:%s)\n' "$(date '+%F %T')" "$1" "$SESSION_ID" "$2" \
        "${SUDO_USER:-$USER}" "$(hostname 2>/dev/null)" >> "$LOG_FILE" 2>/dev/null
}

track() {
    ACTIONS=$((ACTIONS + 1))
    HISTORY=("$(date +%T)  $1" "${HISTORY[@]}")
    [ "${#HISTORY[@]}" -gt 25 ] && HISTORY=("${HISTORY[@]:0:25}")
    log ACTION "$1"
}

track_err() { ERRORS=$((ERRORS + 1)); log ERROR "$1"; }

real_user() { echo "${SUDO_USER:-${USER:-$(id -un)}}"; }
real_home() { getent passwd "$(real_user)" | cut -d: -f6; }

out_dir() {
    local d
    d="$(real_home)/99SAK-Reports"
    mkdir -p "$d" 2>/dev/null || d="/tmp/99SAK-Reports"
    mkdir -p "$d"
    echo "$d"
}

dl_dir() {
    local d
    d="$(real_home)/Downloads/99SAK"
    mkdir -p "$d" 2>/dev/null || d="/tmp/99SAK-Downloads"
    mkdir -p "$d"
    echo "$d"
}

as_user() {
    # Run a command as the invoking desktop user (for user services, caches).
    local u; u=$(real_user)
    if [ "$EUID" -eq 0 ] && [ "$u" != "root" ]; then
        sudo -u "$u" XDG_RUNTIME_DIR="/run/user/$(id -u "$u")" "$@"
    else
        "$@"
    fi
}

# -----------------------------------------------------------------------------
# Distro and package manager detection
# -----------------------------------------------------------------------------

OS_NAME="Linux"; PKG=""
if [ -r /etc/os-release ]; then
    # Subshell: os-release defines VERSION, NAME, ID... which must not leak here
    # shellcheck disable=SC1091
    OS_NAME=$(. /etc/os-release && echo "${PRETTY_NAME:-${NAME:-Linux}}")
fi
if have apt-get; then PKG=apt
elif have dnf; then PKG=dnf
elif have yum; then PKG=yum
elif have pacman; then PKG=pacman
elif have zypper; then PKG=zypper
elif have apk; then PKG=apk
fi

pkg_install() {
    case "$PKG" in
        apt)    DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
        dnf)    dnf install -y "$@" ;;
        yum)    yum install -y "$@" ;;
        pacman) pacman -S --noconfirm --needed "$@" ;;
        zypper) zypper --non-interactive install "$@" ;;
        apk)    apk add "$@" ;;
        *)      echo "No supported package manager found"; return 1 ;;
    esac
}

pkg_install_file() {
    case "$1" in
        *.deb) apt-get install -y "$1" 2>/dev/null || { dpkg -i "$1"; apt-get -f install -y; } ;;
        *.rpm) if have dnf; then dnf install -y "$1"; elif have zypper; then zypper --non-interactive install "$1"; else rpm -Uvh "$1"; fi ;;
        *)     echo "Unsupported package file: $1"; return 1 ;;
    esac
}

pkg_refresh() {
    case "$PKG" in
        apt) apt-get update ;; dnf) dnf makecache ;; yum) yum makecache ;;
        pacman) pacman -Sy ;; zypper) zypper refresh ;; apk) apk update ;;
    esac
}

# -----------------------------------------------------------------------------
# Connectivity detection
# -----------------------------------------------------------------------------

NET_CACHE="/tmp/.99sak-net-${EUID}"

tcp_probe() {
    # tcp_probe host port timeout_s -> prints latency ms, returns 1 on failure
    local start end
    start=$(date +%s%N)
    if timeout "${3:-2}" bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null; then
        end=$(date +%s%N)
        echo $(( (end - start) / 1000000 ))
        return 0
    fi
    return 1
}

net_state() {
    # Prints "State|LatencyMs|Reason" (cached 30 s). State: Online|Limited|Offline
    local now age lat
    now=$(date +%s)
    if [ "${1:-}" != "force" ] && [ -f "$NET_CACHE" ]; then
        age=$(( now - $(stat -c %Y "$NET_CACHE" 2>/dev/null || echo 0) ))
        if [ "$age" -lt 30 ]; then cat "$NET_CACHE"; return; fi
    fi
    local result
    if ! ip route show default 2>/dev/null | grep -q .; then
        result="Offline|-1|No default route"
    elif lat=$(tcp_probe 1.1.1.1 443 2) || lat=$(tcp_probe 8.8.8.8 53 2); then
        if getent hosts www.example.com >/dev/null 2>&1; then
            result="Online|$lat|"
        else
            result="Limited|$lat|DNS failing"
        fi
    else
        result="Offline|-1|No internet route"
    fi
    echo "$result" > "$NET_CACHE" 2>/dev/null
    echo "$result"
}

# -----------------------------------------------------------------------------
# Header stats
# -----------------------------------------------------------------------------

cpu_percent() {
    local a b idle1 total1 idle2 total2
    read -r -a a < <(grep '^cpu ' /proc/stat)
    sleep 0.25
    read -r -a b < <(grep '^cpu ' /proc/stat)
    idle1=$(( a[4] + a[5] )); total1=0; for v in "${a[@]:1}"; do total1=$((total1 + v)); done
    idle2=$(( b[4] + b[5] )); total2=0; for v in "${b[@]:1}"; do total2=$((total2 + v)); done
    local dt=$((total2 - total1)) di=$((idle2 - idle1))
    [ "$dt" -le 0 ] && { echo 0; return; }
    echo $(( (100 * (dt - di)) / dt ))
}

mem_percent() {
    awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{ if (t>0) printf "%d %.1f %.1f", (t-a)*100/t, (t-a)/1048576, t/1048576; else print "0 0 0" }' /proc/meminfo
}

disk_percent() { df -P / 2>/dev/null | awk 'NR==2{gsub("%","",$5); printf "%d %s", $5, $4}'; }

primary_ip() { ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}'; }

uptime_str() { awk '{d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60); printf "%dd %dh %dm", d, h, m}' /proc/uptime; }

date_greeting() {
    local md dow dom
    md=$(date +%m-%d); dow=$(date +%u); dom=$(date +%d)
    case "$md" in
        01-01) echo "Happy New Year. Remember to renew those certificates." ;;
        03-14) echo "Pi Day: 3.14159 tools and counting." ;;
        03-31) echo "World Backup Day. When did you last test a restore?" ;;
        04-01) echo "April 1st: all fixes today are 100% real. Probably." ;;
        05-04) echo "May the --force be with you." ;;
        10-31) echo "Boo. 3 zombie processes detected (not really)." ;;
        12-24|12-25|12-26) echo "Season's greetings. Change freeze is in effect." ;;
        *)
            if [ "$(date +%j)" = "256" ]; then echo "Day 256: Happy Programmers' Day."
            elif [ "$dow" = 5 ] && [ "$dom" = 13 ]; then echo "Friday the 13th. No deploys today."
            elif [ "$(date +%m)" = 07 ] && [ "$dow" = 5 ] && [ "$dom" -gt 24 ]; then echo "Last Friday of July: Happy SysAdmin Day."
            fi ;;
    esac
}

show_header() {
    clear
    local net state lat reason cpu mem disk g
    net=$(net_state); IFS='|' read -r state lat reason <<< "$net"
    cpu=$(cpu_percent)
    read -r -a mem <<< "$(mem_percent)"
    read -r -a disk <<< "$(disk_percent)"
    echo
    printf ' %s 99SAK %s %sv%s  Swiss Army Knife for IT (Linux)%s' "$C_INV" "$C_RESET" "$C_CYAN" "$VERSION" "$C_RESET"
    if [ "$EUID" -eq 0 ]; then chip ROOT "$C_GREEN"; else chip 'STANDARD USER' "$C_YELLOW"; fi
    case "$state" in
        Online)  chip "ONLINE ${lat}ms" "$C_GREEN" ;;
        Limited) chip "LIMITED: $reason" "$C_YELLOW" ;;
        *)       chip "OFFLINE" "$C_RED" ;;
    esac
    g=$(date_greeting); [ -n "$g" ] && printf '  %s%s%s' "$C_MAGENTA" "$g" "$C_RESET"
    echo
    divider
    printf '  %sHost%s   %s%-28s%s %sOS%s     %s%s%s\n' "$C_DIM" "$C_RESET" "$C_GREEN" "$(hostname)" "$C_RESET" "$C_DIM" "$C_RESET" "$C_GREEN" "$OS_NAME" "$C_RESET"
    printf '  %sUser%s   %s%-28s%s %sUptime%s %s%-14s%s %sIP%s %s%s%s\n' "$C_DIM" "$C_RESET" "$C_GREEN" "$(real_user)" "$C_RESET" "$C_DIM" "$C_RESET" "$C_GREEN" "$(uptime_str)" "$C_RESET" "$C_DIM" "$C_RESET" "$C_GREEN" "$(primary_ip)" "$C_RESET"
    printf '  %sCPU%s    ' "$C_DIM" "$C_RESET"; bar "$cpu"
    printf '        %sRAM%s    ' "$C_DIM" "$C_RESET"; bar "${mem[0]:-0}" 10 80 92
    printf '  %s%-15s%s' "$C_DIM" "${mem[1]:-0}/${mem[2]:-0} GB" "$C_RESET"
    printf '%s/%s ' "$C_DIM" "$C_RESET"; bar "${disk[0]:-0}" 10 80 92
    printf '  %s%s free%s\n' "$C_DIM" "$(numfmt --to=iec --from-unit=1024 "${disk[1]:-0}" 2>/dev/null)" "$C_RESET"
    divider
}

mini_header() {
    clear
    local state
    state=$(net_state | cut -d'|' -f1)
    echo
    printf ' %s 99SAK %s %sv%s%s   %s%s%s' "$C_INV" "$C_RESET" "$C_CYAN" "$VERSION" "$C_RESET" "$C_TEXT" "$*" "$C_RESET"
    case "$state" in Online) chip ONLINE "$C_GREEN" ;; Limited) chip LIMITED "$C_YELLOW" ;; *) chip OFFLINE "$C_RED" ;; esac
    echo
    divider
}

# -----------------------------------------------------------------------------
# Command registry
# -----------------------------------------------------------------------------

declare -a R_CAT=() R_NUM=() R_GRP=() R_DESC=() R_FN=()
declare -A CAT_COUNT=()

reg() {
    # reg CAT GROUP "Description" function [args...]
    local cat=$1 grp=$2 desc=$3; shift 3
    CAT_COUNT[$cat]=$(( ${CAT_COUNT[$cat]:-0} + 1 ))
    R_CAT+=("$cat"); R_NUM+=("${CAT_COUNT[$cat]}"); R_GRP+=("$grp"); R_DESC+=("$desc"); R_FN+=("$*")
}

declare -A CAT_NAME=(
    [A]="Networking" [B]="System Maintenance" [C]="Security and Privacy" [D]="Utilities"
    [E]="Shares, Drives, Time" [F]="Debloat and Tweaks" [G]="Diagnostics and Stats"
    [K]="Fix Flows" [S]="Software Install" [W]="Safety Workflows"
)
declare -A CAT_HINT=(
    [A]="interfaces, DNS, ports, speed, Wi-Fi" [B]="cleanup, updates, services, power"
    [C]="audit, firewall, users, SSH" [D]="users, tools, devices, journal"
    [E]="SMB/NFS, mounts, time sync" [F]="snaps, flatpaks, telemetry, tuning"
    [G]="live stats, hardware, health score" [K]="one-click repair batches"
    [S]="browsers and tools, official sources" [W]="guided checks with reports"
)
CAT_ORDER=(A B C D E F G K S W)

find_code() {
    # find_code A7 -> index in registry, or empty
    local code=${1^^} c n i
    code=${code//[ .-]/}
    [[ "$code" =~ ^([A-Z])([0-9]{1,3})$ ]] || return 1
    c=${BASH_REMATCH[1]}; n=$((10#${BASH_REMATCH[2]}))
    for i in "${!R_CAT[@]}"; do
        if [ "${R_CAT[$i]}" = "$c" ] && [ "${R_NUM[$i]}" = "$n" ]; then echo "$i"; return 0; fi
    done
    return 1
}

LAST_OUTPUT="/tmp/.99sak-output-$$"
LAST_STARTED=""

run_captured() {
    # Runs registry entry $1 in the current shell (so counters persist) while
    # tee-ing everything it prints to $LAST_OUTPUT for "save output".
    local i=$1 rc
    LAST_STARTED=$(date '+%F %T')
    exec 4>&1 5>&2
    exec > >(tee "$LAST_OUTPUT") 2>&1
    eval "${R_FN[$i]}"; rc=$?
    exec 1>&4 2>&5 4>&- 5>&-
    sleep 0.1
    return $rc
}

save_output() {
    # save_output [dest] -> prints saved path
    local i=$1 dest=${2:-} slug
    [ -s "$LAST_OUTPUT" ] || { status WARN "No command output to save yet."; return 1; }
    if [ -z "$dest" ]; then
        slug=$(echo "${R_DESC[$i]}" | tr -cs 'A-Za-z0-9' '_' | sed 's/^_//; s/_$//' | cut -c1-40)
        dest="$(out_dir)/${R_CAT[$i]}${R_NUM[$i]}_${slug}_$(date +%Y%m%d_%H%M%S).txt"
    fi
    {
        echo "99SAK command output"
        echo "Command:  ${R_CAT[$i]}${R_NUM[$i]}  ${R_DESC[$i]}"
        echo "Category: ${CAT_NAME[${R_CAT[$i]}]}"
        echo "Run at:   $LAST_STARTED"
        echo "Host:     $(hostname)   User: $(real_user)   99SAK v$VERSION (Linux)"
        printf '%78s\n' '' | tr ' ' '-'
        # strip colors, keep only the final state of carriage-return redraws
        sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/.*\r//' "$LAST_OUTPUT"
    } > "$dest"
    [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER" "$dest" 2>/dev/null
    log ACTION "Saved output of ${R_CAT[$i]}${R_NUM[$i]} to $dest"
    echo "$dest"
}

run_index() {
    local i=$1
    LAST_CODE="${R_CAT[$i]}${R_NUM[$i]}"
    LAST_INDEX=$i
    mini_header "Main  >  ${CAT_NAME[${R_CAT[$i]}]}  >  $LAST_CODE  ${R_DESC[$i]}"
    echo
    run_captured "$i" || track_err "$LAST_CODE ${R_DESC[$i]} returned non-zero"
    TASKS=$((TASKS + 1)); INVALID_STREAK=0
    [ $((TASKS % 3)) -eq 0 ] && random_quote
    VISITED[${R_CAT[$i]}]=1
    check_achievements
}

after_cmd() {
    local f
    while true; do
        echo
        hints "Enter continue" "S save-output-to-file" "R run-again" "B back-to-main"
        ask ""
        AFTER="${REPLY^^}"
        [ "$AFTER" = S ] || return 0
        if f=$(save_output "$LAST_INDEX"); then status OK "Output saved: $f"; fi
    done
}

# =============================================================================
# A - NETWORKING
# =============================================================================

pick_iface() {
    local def
    def=$(ip route show default 2>/dev/null | awk '{print $5; exit}')
    ip -br link 2>/dev/null | awk '{printf "    %-16s %s\n", $1, $2}'
    ask "Interface (Enter for ${def:-none})"
    IFACE=${REPLY:-$def}
    [ -n "$IFACE" ]
}

net_ifaces()     { ip -br -c addr 2>/dev/null || ip -br addr; track "Listed interfaces"; }
net_link_up()    { pick_iface || return; ip link set "$IFACE" up && status OK "$IFACE up"; track "Link up $IFACE"; }
net_link_down()  { pick_iface || return; confirm "Bring $IFACE down?" || return; ip link set "$IFACE" down && status OK "$IFACE down"; track "Link down $IFACE"; }
net_link_restart() {
    pick_iface || return
    if have nmcli && nmcli -t -f DEVICE dev 2>/dev/null | grep -qx "$IFACE"; then nmcli dev disconnect "$IFACE"; sleep 1; nmcli dev connect "$IFACE"
    else ip link set "$IFACE" down; sleep 1; ip link set "$IFACE" up; fi
    status OK "Restarted $IFACE"; track "Restarted $IFACE"
}
net_ipconfig() {
    section "Addresses"; ip addr
    section "Routes"; ip route
    section "DNS"; dns_servers
    track "Full IP configuration"
}
dns_servers() {
    if have resolvectl; then resolvectl dns 2>/dev/null; else grep -E '^nameserver' /etc/resolv.conf; fi
}
net_renew() {
    confirm "Release and renew the DHCP lease?" || return
    if have nmcli; then
        local con; con=$(nmcli -t -f NAME,DEVICE con show --active | grep -v ':lo$' | head -1 | cut -d: -f1)
        [ -n "$con" ] && nmcli con down "$con" && nmcli con up "$con"
    elif have networkctl; then networkctl renew "$(ip route show default | awk '{print $5; exit}')"
    elif have dhclient; then dhclient -r && dhclient
    else status WARN "No DHCP client tool found (nmcli, networkctl, dhclient)"; fi
    track "DHCP renew"
}
net_flush_dns() {
    if have resolvectl; then resolvectl flush-caches && status OK "systemd-resolved cache flushed"
    elif have systemd-resolve; then systemd-resolve --flush-caches && status OK "Cache flushed"
    elif have nscd; then nscd -i hosts && status OK "nscd hosts cache flushed"
    else status INFO "No local DNS cache service found (nothing to flush)"; fi
    have dnsmasq && pkill -HUP dnsmasq 2>/dev/null
    track "Flushed DNS cache"
}
net_dns_cache() {
    if have resolvectl; then resolvectl statistics 2>/dev/null; else status INFO "Cache inspection needs systemd-resolved"; fi
    track "DNS cache stats"
}
net_set_dns() {
    local label=$1; shift
    pick_iface || return
    confirm "Set DNS on $IFACE to $label ($*)?" || return
    if have nmcli && nmcli -t -f DEVICE dev | grep -qx "$IFACE"; then
        local con; con=$(nmcli -t -f GENERAL.CONNECTION dev show "$IFACE" | cut -d: -f2)
        nmcli con mod "$con" ipv4.dns "$*" ipv4.ignore-auto-dns yes && nmcli con up "$con" >/dev/null && status OK "Saved on connection '$con'"
    elif have resolvectl; then resolvectl dns "$IFACE" "$@" && status OK "Runtime DNS set (until reboot)"
    else status WARN "Edit /etc/resolv.conf manually: no nmcli or resolvectl"; fi
    track "Set DNS $label on $IFACE"
}
net_custom_dns() { ask "DNS servers (space separated)"; [ -n "$REPLY" ] || return; read -r -a s <<< "$REPLY"; net_set_dns custom "${s[@]}"; }
net_reset_dns() {
    pick_iface || return
    confirm "Reset DNS on $IFACE to automatic (DHCP)?" || return
    if have nmcli && nmcli -t -f DEVICE dev | grep -qx "$IFACE"; then
        local con; con=$(nmcli -t -f GENERAL.CONNECTION dev show "$IFACE" | cut -d: -f2)
        nmcli con mod "$con" ipv4.dns "" ipv4.ignore-auto-dns no && nmcli con up "$con" >/dev/null
    elif have resolvectl; then resolvectl revert "$IFACE"; fi
    net_flush_dns >/dev/null
    status OK "DNS on $IFACE back to DHCP"; track "Reset DNS $IFACE"
}
net_dns_bench() {
    local s t0 t1
    for s in 1.1.1.1 8.8.8.8 9.9.9.9 208.67.222.222 system; do
        t0=$(date +%s%N)
        if [ "$s" = system ]; then getent hosts www.wikipedia.org >/dev/null 2>&1 && t1=$(date +%s%N) || t1=0
        elif have dig; then dig +time=2 +tries=1 @"$s" www.wikipedia.org >/dev/null 2>&1 && t1=$(date +%s%N) || t1=0
        elif have nslookup; then nslookup www.wikipedia.org "$s" >/dev/null 2>&1 && t1=$(date +%s%N) || t1=0
        else status WARN "Install dig (dnsutils/bind-utils) for per-server timing"; break; fi
        if [ "$t1" -gt 0 ]; then printf '  %-16s %5d ms\n' "$s" $(( (t1 - t0) / 1000000 )); else printf '  %-16s %sFAILED%s\n' "$s" "$C_RED" "$C_RESET"; fi
    done
    track "DNS benchmark"
}
net_ping()   { ask "Host"; [ -n "$REPLY" ] && ping -c 4 "$REPLY"; track "Ping $REPLY"; }
net_ping_monitor() {
    ask "Target (Enter for 1.1.1.1)"; local t=${REPLY:-1.1.1.1}
    ask "Count (Enter for 30)"; local n=${REPLY:-30}
    ping -c "$n" -i 0.7 "$t" | tail -n +2
    track "Ping monitor $t"
}
net_trace()  { ask "Host"; [ -n "$REPLY" ] || return; if have mtr; then mtr -rwc 5 "$REPLY"; elif have traceroute; then traceroute "$REPLY"; else tracepath "$REPLY"; fi; track "Traceroute $REPLY"; }
net_port_test() {
    ask "Host"; local h=$REPLY; ask "TCP port"; local p=$REPLY
    [[ "$p" =~ ^[0-9]+$ ]] || return
    local ms; if ms=$(tcp_probe "$h" "$p" 3); then status OK "$h:$p is OPEN ($ms ms)"; else status WARN "$h:$p closed, filtered or unreachable"; fi
    track "Port test $h:$p"
}
net_speedtest() {
    have curl || { status FAIL "curl is required"; return 1; }
    status STEP "Testing against speed.cloudflare.com (25 MB down, 5 MB up)"
    local down up
    down=$(curl -s -o /dev/null -w '%{speed_download}' --max-time 60 'https://speed.cloudflare.com/__down?bytes=25000000')
    up=$(head -c 5000000 /dev/zero | curl -s -o /dev/null -w '%{speed_upload}' --max-time 60 --data-binary @- 'https://speed.cloudflare.com/__up')
    kv "Download" "$(awk -v b="$down" 'BEGIN{printf "%.1f Mbps", b*8/1e6}')"
    kv "Upload" "$(awk -v b="$up" 'BEGIN{printf "%.1f Mbps", b*8/1e6}')"
    track "Speed test"
}
net_public_ip() {
    kv "Public IPv4" "$(curl -4 -s --max-time 6 https://api.ipify.org || echo unavailable)"
    local v6; v6=$(curl -6 -s --max-time 6 https://api64.ipify.org 2>/dev/null); [ -n "$v6" ] && kv "Public IPv6" "$v6"
    track "Public IP"
}
net_mtu() {
    ask "Target (Enter for 1.1.1.1)"; local t=${REPLY:-1.1.1.1} lo=500 hi=1472 best=0 mid
    while [ $lo -le $hi ]; do
        mid=$(( (lo + hi) / 2 ))
        if ping -c 1 -W 2 -M "do" -s "$mid" "$t" >/dev/null 2>&1; then best=$mid; lo=$((mid + 1)); else hi=$((mid - 1)); fi
    done
    if [ $best -gt 0 ]; then status OK "Max payload $best -> path MTU $((best + 28))"; else status WARN "No ICMP reply"; fi
    track "MTU discovery $t"
}
net_lookup() { ask "Name or IP"; [ -n "$REPLY" ] || return; if have dig; then dig +short "$REPLY" ANY; dig +short -x "$REPLY" 2>/dev/null; else getent hosts "$REPLY"; fi; track "DNS lookup $REPLY"; }
net_lan_scan() {
    local base; base=$(primary_ip | cut -d. -f1-3)
    [ -n "$base" ] || { status WARN "No IPv4 address"; return; }
    status STEP "Sweeping $base.0/24"
    local i
    for i in $(seq 1 254); do ( ping -c 1 -W 1 "$base.$i" >/dev/null 2>&1 && printf '  %-16s %s\n' "$base.$i" "$(getent hosts "$base.$i" | awk '{print $2}')" ) & done
    wait
    track "LAN scan"
}
net_connections() { ss -tunap 2>/dev/null | head -80; track "Connections"; }
net_listening()   { ss -tulpn 2>/dev/null; track "Listening ports"; }
net_scan_ports() {
    ask "Host"; local h=$REPLY p
    [ -n "$h" ] || return
    for p in 21 22 23 25 53 80 110 139 143 443 445 3306 3389 5432 5900 8080 8443; do
        if tcp_probe "$h" "$p" 1 >/dev/null; then printf '  %s%-6s OPEN%s\n' "$C_YELLOW" "$p" "$C_RESET"; else printf '  %s%-6s closed%s\n' "$C_DIM" "$p" "$C_RESET"; fi
    done
    track "Port scan $h"
}
net_bad_ports() {
    local f="$ROOT_DIR/data/bad_ports.json" found=0 port desc
    [ -r "$f" ] || { status WARN "data/bad_ports.json not found"; return; }
    local listening; listening=$(ss -tulnH 2>/dev/null | awk '{n=split($5,a,":"); print a[n]}' | sort -u)
    while IFS='|' read -r port desc; do
        if grep -qx "$port" <<< "$listening"; then status FAIL "Port $port listening: $desc"; found=1; fi
    done < <(grep -oE '"[0-9]+": *"[^"]*"' "$f" | sed -E 's/"([0-9]+)": *"([^"]*)"/\1|\2/')
    [ $found -eq 0 ] && status OK "No risky ports from the list are listening"
    track "Bad port check"
}
net_proxy() {
    kv "http_proxy" "${http_proxy:-${HTTP_PROXY:-none}}"
    kv "https_proxy" "${https_proxy:-${HTTPS_PROXY:-none}}"
    kv "no_proxy" "${no_proxy:-${NO_PROXY:-none}}"
    have gsettings && kv "GNOME proxy mode" "$(as_user gsettings get org.gnome.system.proxy mode 2>/dev/null)"
    grep -Hi proxy /etc/environment /etc/apt/apt.conf.d/* 2>/dev/null | head
    track "Proxy settings"
}
net_arp()    { ip neigh; track "Neighbor table"; }
net_routes() { ip route; ip -6 route 2>/dev/null; track "Routes"; }
net_add_route() { ask "Destination (CIDR)"; local d=$REPLY; ask "Gateway"; [ -n "$d" ] && [ -n "$REPLY" ] && ip route add "$d" via "$REPLY" && status OK "Added"; track "Route add $d"; }
net_del_route() { ask "Destination (CIDR)"; [ -n "$REPLY" ] && ip route del "$REPLY" && status OK "Removed"; track "Route del $REPLY"; }
net_wifi_profiles() { if have nmcli; then nmcli -f NAME,TYPE,DEVICE con show; else status WARN "nmcli not available"; fi; track "Wi-Fi profiles"; }
net_wifi_passwords() {
    have nmcli || { status WARN "nmcli not available"; return; }
    confirm "Display saved Wi-Fi passwords?" || return
    local c
    while IFS= read -r c; do
        printf '  %-32s %s\n' "$c" "$(nmcli -s -g 802-11-wireless-security.psk con show "$c" 2>/dev/null)"
    done < <(nmcli -t -f NAME,TYPE con show | awk -F: '$2 ~ /wireless/ {print $1}')
    track "Wi-Fi passwords"
}
net_wifi_signal() { if have nmcli; then nmcli -f IN-USE,SSID,CHAN,RATE,SIGNAL,SECURITY dev wifi list; else iw dev 2>/dev/null; fi; track "Wi-Fi signal"; }
net_export() {
    local f; f="$(out_dir)/network_info_$(date +%Y%m%d_%H%M%S).txt"
    { echo "== ip addr"; ip addr; echo; echo "== routes"; ip route; echo; echo "== dns"; dns_servers; echo; echo "== neighbors"; ip neigh; echo; echo "== sockets"; ss -tunap; } > "$f" 2>&1
    status OK "Saved $f"; track "Exported network info"
}

# =============================================================================
# B - SYSTEM
# =============================================================================

sys_info() { if have hostnamectl; then hostnamectl; else uname -a; fi; kv "Kernel" "$(uname -r)"; kv "CPU" "$(lscpu 2>/dev/null | awk -F: '/Model name/{gsub(/^ +/,"",$2); print $2; exit}')"; track "System info"; }
sys_disk()  { df -hT -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null || df -h; track "Disk usage"; }
sys_mem()   { kv "Uptime" "$(uptime_str)"; kv "Load" "$(cut -d' ' -f1-3 /proc/loadavg)"; free -h; track "Uptime and memory"; }
sys_largest() {
    ask "Folder (Enter for /)"; local p=${REPLY:-/}
    status STEP "Scanning $p (other filesystems excluded)"
    du -xah "$p" 2>/dev/null | sort -rh | head -25
    track "Largest in $p"
}
sys_tmp_sizes() { du -sh /tmp /var/tmp "$(real_home)/.cache" /var/log /var/cache 2>/dev/null; track "Temp sizes"; }
sys_clean_tmp() {
    confirm "Delete files older than 7 days in /tmp and /var/tmp?" || return
    find /tmp /var/tmp -xdev -mindepth 1 -mtime +7 -delete 2>/dev/null
    status OK "Old temp files removed"; track "Cleaned temp"
}
sys_clean_pkg_cache() {
    confirm "Clean the package manager cache?" || return
    case "$PKG" in apt) apt-get clean ;; dnf) dnf clean all ;; yum) yum clean all ;; pacman) pacman -Sc --noconfirm ;; zypper) zypper clean -a ;; apk) apk cache clean ;; esac
    status OK "Package cache cleaned"; track "Cleaned package cache"
}
sys_vacuum_journal() { confirm "Shrink systemd journal to the last 7 days?" || return; journalctl --vacuum-time=7d; track "Journal vacuum"; }
sys_trash() { confirm "Empty $(real_user)'s Trash?" || return; rm -rf "$(real_home)/.local/share/Trash/"{files,info}/* 2>/dev/null; status OK "Trash emptied"; track "Emptied trash"; }
sys_thumbs() { rm -rf "$(real_home)/.cache/thumbnails/"* 2>/dev/null; status OK "Thumbnail cache cleared"; track "Thumbnail cache"; }
sys_autoremove() {
    confirm "Remove orphaned / no-longer-needed packages?" || return
    case "$PKG" in
        apt) apt-get autoremove -y ;; dnf) dnf autoremove -y ;; yum) yum autoremove -y ;;
        pacman) local o; o=$(pacman -Qtdq 2>/dev/null); if [ -n "$o" ]; then echo "$o" | pacman -Rns --noconfirm -; else status OK "No orphans"; fi ;;
        zypper) zypper packages --unneeded ;; *) status WARN "Unsupported package manager" ;;
    esac
    track "Autoremove"
}
sys_failed_units() { systemctl --failed --no-pager; track "Failed units"; }
sys_services()     { systemctl list-units --type=service --state=running --no-pager; track "Running services"; }
svc_action() { ask "Service name"; [ -n "$REPLY" ] || return; [ "$1" != start ] && [ "$1" != status ] && { confirm "$1 $REPLY?" || return; }; systemctl "$1" "$REPLY" && status OK "$1 $REPLY"; systemctl --no-pager status "$REPLY" | head -5; track "systemctl $1 $REPLY"; }
sys_enabled() { systemctl list-unit-files --state=enabled --no-pager; ls "$(real_home)/.config/autostart" 2>/dev/null; track "Enabled units"; }
sys_timers()  { systemctl list-timers --no-pager; echo; crontab -l -u "$(real_user)" 2>/dev/null; ls /etc/cron.d 2>/dev/null; track "Timers and cron"; }
sys_updates_check() {
    case "$PKG" in
        apt) apt-get update -qq && apt list --upgradable 2>/dev/null ;; dnf) dnf check-update ;; yum) yum check-update ;;
        pacman) have checkupdates && checkupdates || pacman -Qu ;; zypper) zypper list-updates ;; apk) apk update && apk version -l '<' ;;
    esac
    track "Checked updates"
}
sys_update() {
    confirm "Install all package updates now?" || return
    case "$PKG" in
        apt) apt-get update && DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade ;; dnf) dnf -y upgrade ;; yum) yum -y update ;;
        pacman) pacman -Syu --noconfirm ;; zypper) zypper --non-interactive update ;; apk) apk upgrade ;;
    esac
    have flatpak && flatpak update -y
    track "Installed updates"
}
sys_power() { if have powerprofilesctl; then powerprofilesctl; ask "Profile (performance/balanced/power-saver, Enter skips)"; [ -n "$REPLY" ] && powerprofilesctl set "$REPLY"; elif have tuned-adm; then tuned-adm active; else status INFO "No power profile daemon"; fi; track "Power profile"; }
sys_trim()  { have fstrim || return; fstrim -av; track "fstrim"; }
sys_export() { local f; f="$(out_dir)/sysinfo_$(date +%Y%m%d_%H%M%S).txt"; { sys_info; lscpu; free -h; lsblk; df -h; } > "$f" 2>&1; status OK "Saved $f"; track "Exported system info"; }
sys_fw_reboot() { confirm "Reboot into UEFI firmware setup?" || return; systemctl reboot --firmware-setup; }
sys_reboot()    { confirm "Reboot NOW?" || return; systemctl reboot; }
sys_shutdown()  { confirm "Shut down NOW?" || return; systemctl poweroff; }

# =============================================================================
# C - SECURITY
# =============================================================================

firewall_kind() { if have ufw; then echo ufw; elif have firewall-cmd; then echo firewalld; elif have nft; then echo nft; else echo none; fi; }
fw_status() {
    case "$(firewall_kind)" in
        ufw) ufw status verbose ;; firewalld) firewall-cmd --state; firewall-cmd --list-all ;;
        nft) nft list ruleset | head -60 ;; *) status WARN "No firewall tool found" ;;
    esac
    track "Firewall status"
}
fw_enable()  { case "$(firewall_kind)" in ufw) ufw --force enable ;; firewalld) systemctl enable --now firewalld ;; *) status WARN "Install ufw or firewalld" ;; esac; track "Firewall enable"; }
fw_disable() { confirm "Disable the firewall?" || return; case "$(firewall_kind)" in ufw) ufw disable ;; firewalld) systemctl disable --now firewalld ;; *) status WARN "Nothing to disable" ;; esac; track "Firewall disable"; }

sec_audit() {
    local score=100 issues=()
    section "Security audit"; echo
    local fw; fw=$(firewall_kind)
    if { [ "$fw" = ufw ] && ufw status 2>/dev/null | grep -q 'Status: active'; } || { [ "$fw" = firewalld ] && firewall-cmd --state >/dev/null 2>&1; }; then status OK "Firewall active ($fw)"
    else status FAIL "Firewall inactive or missing"; score=$((score - 20)); issues+=("Firewall inactive"); fi
    local uid0; uid0=$(awk -F: '$3==0 && $1!="root"{print $1}' /etc/passwd)
    if [ -n "$uid0" ]; then status FAIL "Extra UID 0 accounts: $uid0"; score=$((score - 25)); issues+=("UID 0: $uid0"); else status OK "Only root has UID 0"; fi
    local empty; empty=$(awk -F: '($2==""){print $1}' /etc/shadow 2>/dev/null)
    if [ -n "$empty" ]; then status FAIL "Accounts with empty password: $empty"; score=$((score - 20)); issues+=("Empty passwords"); else status OK "No empty passwords"; fi
    if [ -r /etc/ssh/sshd_config ]; then
        local prl pa
        prl=$(sshd -T 2>/dev/null | awk '/^permitrootlogin/{print $2}'); pa=$(sshd -T 2>/dev/null | awk '/^passwordauthentication/{print $2}')
        if [ "$prl" = yes ]; then status WARN "SSH permits root login"; score=$((score - 10)); issues+=("SSH root login"); else status OK "SSH root login: ${prl:-unknown}"; fi
        if [ "$pa" = yes ]; then status WARN "SSH password authentication enabled"; score=$((score - 5)); issues+=("SSH password auth"); else status OK "SSH password auth: ${pa:-unknown}"; fi
    fi
    if [ -f /var/run/reboot-required ]; then status WARN "Reboot required for updates"; score=$((score - 5)); fi
    if have aa-status && aa-status --enabled 2>/dev/null; then status OK "AppArmor enabled"
    elif have getenforce; then local se; se=$(getenforce); [ "$se" = Enforcing ] && status OK "SELinux enforcing" || { status WARN "SELinux $se"; score=$((score - 5)); }
    else status INFO "No MAC framework detected"; fi
    if [ -f /etc/apt/apt.conf.d/20auto-upgrades ] || systemctl is-enabled dnf-automatic.timer >/dev/null 2>&1; then status OK "Automatic security updates configured"
    else status WARN "Automatic updates not configured"; score=$((score - 5)); fi
    [ $score -lt 0 ] && score=0
    echo; divider
    printf '  Security score  '; bar "$score" 30 101 101; echo
    track "Security audit ($score)"
}
sec_admins()   { getent group sudo wheel admin 2>/dev/null; track "Admin groups"; }
sec_users()    { awk -F: '$3>=1000 && $3<65534 {printf "  %-20s uid %-6s %s\n", $1, $3, $7}' /etc/passwd; track "Users"; }
sec_failed()   {
    if have journalctl; then journalctl -q --since "24 hours ago" -g 'Failed password|authentication failure|Invalid user' --no-pager 2>/dev/null | tail -40
    else grep -hE 'Failed password|authentication failure' /var/log/auth.log /var/log/secure 2>/dev/null | tail -40; fi
    track "Failed logins"
}
sec_last()     { last -n 20 2>/dev/null; track "Last logins"; }
sec_recent_pkgs() {
    case "$PKG" in
        apt) grep -h ' install ' /var/log/dpkg.log* 2>/dev/null | sort | tail -30 ;;
        dnf|yum) rpm -qa --last | head -30 ;; pacman) grep -h 'installed' /var/log/pacman.log | tail -30 ;;
        *) status INFO "Not supported for $PKG" ;;
    esac
    track "Recent packages"
}
sec_suid()     { status STEP "SUID binaries outside standard paths"; find / -xdev -perm -4000 -type f 2>/dev/null | grep -vE '^/(usr/)?(s?bin|lib|libexec)/' ; track "SUID scan"; }
sec_cron()     { for f in /etc/crontab /etc/cron.d/* /var/spool/cron/crontabs/* /var/spool/cron/*; do [ -f "$f" ] && { echo "== $f"; grep -vE '^\s*(#|$)' "$f"; }; done 2>/dev/null; track "Cron review"; }
sec_ssh_audit() { if have sshd; then sshd -T 2>/dev/null | grep -E '^(permitrootlogin|passwordauthentication|pubkeyauthentication|port|x11forwarding|maxauthtries) '; else status INFO "OpenSSH server not installed"; fi; track "SSH config"; }
sec_rootkit() {
    if have rkhunter; then rkhunter --check --sk --rwo
    elif have chkrootkit; then chkrootkit -q
    else status INFO "Install rkhunter or chkrootkit (Software menu)"; fi
    track "Rootkit scan"
}
sec_clamscan() { have clamscan || { status INFO "Install clamav (Software menu)"; return; }; ask "Path (Enter for home)"; clamscan -ri "${REPLY:-$(real_home)}"; track "ClamAV scan"; }
hosts_block()   { ask "Host to block"; [ -n "$REPLY" ] || return; grep -q "0.0.0.0 $REPLY\$" /etc/hosts || echo "0.0.0.0 $REPLY" >> /etc/hosts; status OK "Blocked $REPLY"; track "Blocked $REPLY"; }
hosts_unblock() { ask "Host to unblock"; [ -n "$REPLY" ] || return; sed -i "/^0\.0\.0\.0 ${REPLY//./\\.}\$/d" /etc/hosts; status OK "Unblocked $REPLY"; track "Unblocked $REPLY"; }
hosts_view()    { grep -vE '^\s*(#|$)' /etc/hosts; track "Viewed hosts"; }
sec_lock()      { loginctl lock-sessions && status OK "Sessions locked"; track "Lock sessions"; }
sec_clear_recent() { rm -f "$(real_home)/.local/share/recently-used.xbel"; status OK "Recent files list cleared"; track "Cleared recent files"; }
sec_top()       { ps -eo pid,user,%cpu,%mem,comm --sort=-%cpu | head -25; track "Top processes"; }

# =============================================================================
# D - UTILITIES
# =============================================================================

util_packages() { case "$PKG" in apt) dpkg-query -W -f='${Package}\t${Version}\n' ;; dnf|yum|zypper) rpm -qa | sort ;; pacman) pacman -Q ;; apk) apk info -v ;; esac | less -FRX; track "Installed packages"; }
util_kill()     { ask "Process name"; [ -n "$REPLY" ] || return; pgrep -a "$REPLY" || return; confirm "Kill all '$REPLY'?" && pkill "$REPLY" && status OK "Killed"; track "Kill $REPLY"; }
util_add_admin() {
    ask "New username"; local u=$REPLY; [ -n "$u" ] || return
    local grp=sudo; getent group sudo >/dev/null || grp=wheel
    useradd -m -s /bin/bash -G "$grp" "$u" && passwd "$u" && status OK "Created $u in $grp"
    track "Created admin $u"
}
util_del_user() { ask "Username to remove"; [ -n "$REPLY" ] || return; confirm "Remove $REPLY (home directory is kept)?" && userdel "$REPLY" && status OK "Removed"; track "Removed user $REPLY"; }
util_passwd()   { ask "Username"; [ -n "$REPLY" ] && passwd "$REPLY"; track "Password change $REPLY"; }
util_pwgen() {
    ask "Length (Enter for 20)"; local n=${REPLY:-20}
    [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 8 ] || n=20
    local pw; pw=$(LC_ALL=C tr -dc 'A-HJ-NP-Za-km-z2-9!@#$%^&*_=+?-' < /dev/urandom | head -c "$n")
    printf '\n  %s%s%s\n' "$C_GREEN" "$pw" "$C_RESET"
    track "Generated password"
}
util_hash() { ask "File"; [ -f "$REPLY" ] || return; sha256sum "$REPLY"; sha1sum "$REPLY"; md5sum "$REPLY"; track "Hash $REPLY"; }
util_screenshot() {
    local f; f="$(out_dir)/screenshot_$(date +%Y%m%d_%H%M%S).png"
    if have grim; then as_user grim "$f"; elif have gnome-screenshot; then as_user gnome-screenshot -f "$f"; elif have scrot; then as_user scrot "$f"; elif have import; then as_user import -window root "$f"; else status WARN "No screenshot tool (grim, gnome-screenshot, scrot)"; return; fi
    status OK "Saved $f"; track "Screenshot"
}
util_tz() { timedatectl list-timezones | column 2>/dev/null | head -40; ask "Time zone (e.g. Europe/Paris)"; [ -n "$REPLY" ] && timedatectl set-timezone "$REPLY" && status OK "Set"; track "Timezone $REPLY"; }
util_journal_errors() { journalctl -p 3 -b --no-pager | tail -50; track "Journal errors"; }
util_blk()  { lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,MODEL; track "Block devices"; }
util_usb()  { have lsusb && lsusb; have lspci && lspci; track "USB and PCI"; }
util_mount_iso() { ask "Path to ISO"; [ -f "$REPLY" ] || return; local m="/mnt/99sak-iso"; mkdir -p "$m"; mount -o loop,ro "$REPLY" "$m" && status OK "Mounted at $m"; track "Mount ISO"; }
util_umount_iso() { umount /mnt/99sak-iso && status OK "Unmounted"; track "Unmount ISO"; }
util_reports() { status INFO "$(out_dir)"; ls -la "$(out_dir)"; track "Reports folder"; }

# =============================================================================
# E - SHARES, DRIVES, TIME
# =============================================================================

share_smb()   { if have smbclient; then smbclient -N -L localhost 2>/dev/null; elif have testparm; then testparm -s 2>/dev/null; else status INFO "Samba not installed"; fi; track "SMB shares"; }
share_nfs()   { cat /etc/exports 2>/dev/null; have showmount && showmount -e localhost 2>/dev/null; track "NFS exports"; }
share_mount() {
    ask "Share (//server/share)"; local s=$REPLY; ask "Mount point (e.g. /mnt/share)"; local m=$REPLY; ask "Username"; local u=$REPLY
    [ -n "$s" ] && [ -n "$m" ] || return
    mkdir -p "$m"; mount -t cifs "$s" "$m" -o "username=$u,uid=$(id -u "$(real_user)")" && status OK "Mounted $s on $m"
    track "Mounted $s"
}
share_umount() { ask "Mount point"; [ -n "$REPLY" ] && umount "$REPLY" && status OK "Unmounted"; track "Unmount $REPLY"; }
share_mounts() { findmnt -D 2>/dev/null || mount; track "Mounts"; }
time_status()  { timedatectl; have chronyc && chronyc tracking; track "Time status"; }
time_sync()    { timedatectl set-ntp true; systemctl restart systemd-timesyncd 2>/dev/null || systemctl restart chronyd 2>/dev/null; sleep 2; timedatectl | grep -E 'synchronized|NTP'; track "Time sync"; }
swap_status()  { swapon --show; free -h | grep -i swap; track "Swap status"; }
backup_self()  { local f; f="$(out_dir)/99SAK_backup_$(date +%Y%m%d_%H%M%S).tar.gz"; tar -czf "$f" -C "$(dirname "$ROOT_DIR")" "$(basename "$ROOT_DIR")" && status OK "Saved $f"; track "Backup 99SAK"; }

# =============================================================================
# F - DEBLOAT AND TWEAKS
# =============================================================================

tw_snaps()     { if have snap; then snap list; else status INFO "snapd not installed"; fi; track "Snap list"; }
tw_flatpaks()  { if have flatpak; then flatpak list --app; else status INFO "flatpak not installed"; fi; track "Flatpak list"; }
tw_flatpak_unused() { have flatpak || return; flatpak uninstall --unused -y; track "Flatpak unused runtimes"; }
tw_snap_old() {
    have snap || { status INFO "snapd not installed"; return; }
    confirm "Remove disabled (old) snap revisions?" || return
    snap list --all | awk '/disabled/{print $1, $3}' | while read -r n r; do snap remove "$n" --revision="$r"; done
    track "Snap old revisions"
}
tw_telemetry() {
    confirm "Disable distro telemetry and crash reporting (apport, ubuntu-report, popcon, whoopsie)?" || return
    have ubuntu-report && as_user ubuntu-report -f send no
    systemctl disable --now apport.service whoopsie.service 2>/dev/null
    [ -f /etc/default/apport ] && sed -i 's/^enabled=1/enabled=0/' /etc/default/apport
    case "$PKG" in apt) apt-get purge -y popularity-contest 2>/dev/null ;; esac
    status OK "Telemetry and crash reporting disabled where present"; track "Disabled telemetry"
}
tw_swappiness() {
    kv "Current vm.swappiness" "$(cat /proc/sys/vm/swappiness)"
    confirm "Set vm.swappiness=10 (keeps apps in RAM longer, good for desktops)?" || return
    sysctl -w vm.swappiness=10 && echo 'vm.swappiness=10' > /etc/sysctl.d/99-99sak-swappiness.conf
    track "Swappiness 10"
}
tw_trim_timer() { systemctl enable --now fstrim.timer && status OK "Weekly TRIM enabled"; track "fstrim.timer"; }
tw_autostart()  { ls -la "$(real_home)/.config/autostart" /etc/xdg/autostart 2>/dev/null; track "Autostart entries"; }
tw_indexer() {
    confirm "Stop and disable desktop file indexers (tracker / baloo) for this user?" || return
    have tracker3 && as_user tracker3 daemon -k 2>/dev/null
    have balooctl && as_user balooctl disable 2>/dev/null
    have balooctl6 && as_user balooctl6 disable 2>/dev/null
    status OK "Indexers stopped where present"; track "Disabled indexers"
}

# =============================================================================
# G - DIAGNOSTICS AND STATS
# =============================================================================

diag_connectivity() {
    section "Connectivity check"; echo
    local verdict=Online advice="" gw ip lat
    if ip -br link | awk '$2=="UP" && $1!="lo"' | grep -q .; then status OK "Link up: $(ip -br link | awk '$2=="UP" && $1!="lo"{print $1}' | xargs)"
    else status FAIL "No interface is up"; verdict=Offline; advice="Check cable / Wi-Fi, then run: flow network"; fi
    ip=$(primary_ip)
    if [ -n "$ip" ]; then status OK "IPv4 address: $ip"; else status FAIL "No IPv4 address"; [ $verdict = Online ] && verdict=Offline && advice="DHCP failed: run flow network"; fi
    gw=$(ip route show default | awk '{print $3; exit}')
    if [ -n "$gw" ]; then
        if ping -c 2 -W 1 "$gw" >/dev/null 2>&1; then status OK "Gateway $gw responds"; else status WARN "Gateway $gw does not answer ping (may be filtered)"; fi
    else status FAIL "No default gateway"; [ $verdict = Online ] && verdict=Offline; fi
    if lat=$(tcp_probe 1.1.1.1 443 3); then status OK "Internet by IP: $lat ms"; else status FAIL "Internet by IP unreachable"; [ $verdict = Online ] && verdict=Offline && advice="Router/ISP or firewall: run flow network"; fi
    if getent hosts www.example.com >/dev/null 2>&1; then status OK "DNS resolution works"; else status FAIL "DNS resolution failed"; [ $verdict = Online ] && verdict=Limited && advice="Run flow dns"; fi
    if have curl; then
        local code; code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://connectivitycheck.gstatic.com/generate_204)
        if [ "$code" = 204 ]; then status OK "No captive portal"
        elif [ -n "$code" ] && [ "$code" != 000 ]; then status WARN "HTTP intercepted ($code): captive portal likely"; [ $verdict = Online ] && verdict=Limited && advice="Sign in to the network portal"; fi
    fi
    [ -n "${http_proxy:-}${https_proxy:-}" ] && status WARN "Proxy variables are set"
    echo; divider
    printf '  Verdict: %s\n' "$verdict"; [ -n "$advice" ] && printf '  Suggested: %s\n' "$advice"
    net_state force >/dev/null
    track "Connectivity: $verdict"
}

diag_dashboard() {
    status INFO "Live dashboard, refreshes every 2 s. Press any key to stop."
    sleep 0.7
    local rx1 tx1 rx2 tx2 k
    declare -A prx ptx
    while true; do
        clear
        printf '\n %s99SAK LIVE  %s   (any key to exit)%s\n' "$C_CYAN" "$(date +%T)" "$C_RESET"; divider
        printf '  CPU   '; bar "$(cpu_percent)" 40; echo
        read -r -a m <<< "$(mem_percent)"
        printf '  RAM   '; bar "${m[0]}" 40 80 92; printf '  %s/%s GB\n' "${m[1]}" "${m[2]}"
        df -P -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null | awk 'NR>1{gsub("%","",$5); print $5, $6}' | while read -r p mp; do printf '  %-6s' "${mp:0:6}"; bar "$p" 40 80 92; echo; done
        printf '\n  %sNETWORK%s\n' "$C_WHITE" "$C_RESET"
        for k in /sys/class/net/*; do
            k=${k##*/}; [ "$k" = lo ] && continue
            rx2=$(cat "/sys/class/net/$k/statistics/rx_bytes"); tx2=$(cat "/sys/class/net/$k/statistics/tx_bytes")
            rx1=${prx[$k]:-$rx2}; tx1=${ptx[$k]:-$tx2}; prx[$k]=$rx2; ptx[$k]=$tx2
            printf '  %-16s down %10s/s   up %10s/s\n' "$k" "$(numfmt --to=iec $(( (rx2 - rx1) / 2 )))" "$(numfmt --to=iec $(( (tx2 - tx1) / 2 )))"
        done
        printf '\n  %sTOP PROCESSES%s\n' "$C_WHITE" "$C_RESET"
        ps -eo comm,%cpu,%mem --sort=-%cpu | sed -n '2,7p' | awk '{printf "  %-24s cpu %5s%%  mem %5s%%\n", $1, $2, $3}'
        printf '\n  Internet: %s\n' "$(net_state | cut -d'|' -f1)"
        if read -r -s -n 1 -t 1.7 _; then break; fi
    done
    track "Live dashboard"
}

diag_hardware() {
    section "Hardware inventory"; echo
    local d=/sys/class/dmi/id
    kv "Manufacturer" "$(cat $d/sys_vendor 2>/dev/null)"
    kv "Model" "$(cat $d/product_name 2>/dev/null) $(cat $d/product_version 2>/dev/null)"
    kv "Serial number" "$(cat $d/product_serial 2>/dev/null || echo 'n/a (not exposed, or needs root)')"
    kv "BIOS" "$(cat $d/bios_vendor 2>/dev/null) $(cat $d/bios_version 2>/dev/null) ($(cat $d/bios_date 2>/dev/null))"
    kv "Motherboard" "$(cat $d/board_vendor 2>/dev/null) $(cat $d/board_name 2>/dev/null)"
    kv "CPU" "$(lscpu 2>/dev/null | awk -F: '/Model name/{gsub(/^ +/,"",$2); print $2; exit}')"
    kv "Cores/Threads" "$(lscpu -p=CORE 2>/dev/null | grep -v '^#' | sort -u | wc -l) / $(nproc)"
    kv "RAM" "$(free -h | awk '/Mem:/{print $2}')"
    have dmidecode && kv "RAM modules" "$(dmidecode -t memory 2>/dev/null | awk -F: '/^\s*Size: [0-9]/{s=$2} /^\s*Speed: [0-9]/{print s" @"$2}' | xargs | sed 's/ @/@/g')"
    have lspci && kv "GPU" "$(lspci 2>/dev/null | grep -Ei 'vga|3d|display' | cut -d: -f3 | xargs)"
    kv "Kernel" "$(uname -r) $(uname -m)"
    kv "Firmware" "$([ -d /sys/firmware/efi ] && echo UEFI || echo 'Legacy BIOS')"
    if have mokutil; then kv "Secure Boot" "$(mokutil --sb-state 2>/dev/null)"; fi
    kv "TPM" "$([ -e /dev/tpm0 ] || [ -e /dev/tpmrm0 ] && echo present || echo 'not found')"
    kv "Virtualization" "$(systemd-detect-virt 2>/dev/null || echo unknown)"
    track "Hardware inventory"
}

diag_storage() {
    section "Storage health"; echo
    lsblk -d -o NAME,SIZE,ROTA,TRAN,MODEL 2>/dev/null
    echo
    if have smartctl; then
        local dev
        for dev in $(lsblk -dn -o NAME,TYPE | awk '$2=="disk"{print "/dev/"$1}'); do
            local h; h=$(smartctl -H "$dev" 2>/dev/null | grep -Ei 'overall-health|SMART Health Status' | awk -F: '{print $2}' | xargs)
            case "$h" in PASSED|OK) status OK "$dev SMART: $h" ;; "") status INFO "$dev SMART not available" ;; *) status FAIL "$dev SMART: $h" ;; esac
            smartctl -A "$dev" 2>/dev/null | grep -Ei 'Temperature|Percentage Used|Reallocated_Sector|Power_On_Hours|Media and Data Integrity' | head -5 | sed 's/^/           /'
        done
    else
        status INFO "Install smartmontools for SMART data (Software menu)"
    fi
    dmesg 2>/dev/null | grep -Ei 'I/O error|ata[0-9].*(error|failed)|nvme.*(error|timeout)' | tail -5 | while read -r l; do status WARN "$l"; done
    track "Storage health"
}

diag_battery() {
    section "Battery"; echo
    local b found=0
    for b in /sys/class/power_supply/BAT*; do
        [ -d "$b" ] || continue; found=1
        local full design
        full=$(cat "$b/energy_full" 2>/dev/null || cat "$b/charge_full" 2>/dev/null)
        design=$(cat "$b/energy_full_design" 2>/dev/null || cat "$b/charge_full_design" 2>/dev/null)
        kv "Battery" "${b##*/} $(cat "$b/model_name" 2>/dev/null)"
        kv "Charge" "$(cat "$b/capacity" 2>/dev/null)% ($(cat "$b/status" 2>/dev/null))"
        kv "Cycle count" "$(cat "$b/cycle_count" 2>/dev/null || echo n/a)"
        if [ -n "$full" ] && [ -n "$design" ] && [ "$design" -gt 0 ]; then
            printf '  %-22s ' "Health"; bar $(( full * 100 / design )) 20 101 101; echo
        fi
    done
    [ $found -eq 0 ] && status INFO "No battery (desktop or VM)"
    track "Battery"
}

diag_thermal() {
    if have sensors; then sensors
    else
        local z
        for z in /sys/class/thermal/thermal_zone*; do
            [ -r "$z/temp" ] && printf '  %-24s %s C\n' "$(cat "$z/type")" "$(( $(cat "$z/temp") / 1000 ))"
        done
        status INFO "Install lm-sensors for full sensor data"
    fi
    track "Thermal"
}

diag_top() { section "Top CPU"; ps -eo pid,user,%cpu,comm --sort=-%cpu | head -9; section "Top memory"; ps -eo pid,user,%mem,rss,comm --sort=-rss | head -9; track "Top consumers"; }

diag_throughput() {
    local k a b
    declare -A r1 t1
    for k in /sys/class/net/*; do k=${k##*/}; r1[$k]=$(cat "/sys/class/net/$k/statistics/rx_bytes"); t1[$k]=$(cat "/sys/class/net/$k/statistics/tx_bytes"); done
    status STEP "Sampling 5 seconds"; sleep 5
    for k in "${!r1[@]}"; do
        a=$(( ($(cat "/sys/class/net/$k/statistics/rx_bytes") - r1[$k]) / 5 )); b=$(( ($(cat "/sys/class/net/$k/statistics/tx_bytes") - t1[$k]) / 5 ))
        printf '  %-16s down %10s/s   up %10s/s\n' "$k" "$(numfmt --to=iec "$a")" "$(numfmt --to=iec "$b")"
    done
    track "Throughput"
}

diag_crashes() {
    section "Errors and crashes"
    kv "Kernel errors this boot" "$(journalctl -k -p 3 -b --no-pager -q 2>/dev/null | wc -l)"
    kv "Errors previous boot" "$(journalctl -p 3 -b -1 --no-pager -q 2>/dev/null | wc -l)"
    kv "OOM kills (7 days)" "$(journalctl -k --since '7 days ago' -q --no-pager 2>/dev/null | grep -ci 'out of memory')"
    journalctl --list-boots --no-pager 2>/dev/null | tail -5
    have coredumpctl && { section "Core dumps"; coredumpctl list --no-pager 2>/dev/null | tail -10; }
    track "Crash history"
}

diag_boot() { have systemd-analyze || return; systemd-analyze; systemd-analyze blame --no-pager | head -12; track "Boot performance"; }

diag_reboot_needed() {
    if [ -f /var/run/reboot-required ]; then status WARN "Reboot required: $(cat /var/run/reboot-required.pkgs 2>/dev/null | xargs)"
    elif have needs-restarting; then needs-restarting -r >/dev/null 2>&1 && status OK "No reboot needed" || status WARN "Reboot needed (needs-restarting)"
    else
        local running installed
        running=$(uname -r); installed=$(find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' 2>/dev/null | sed 's/vmlinuz-//' | sort -V | tail -1)
        if [ -n "$installed" ] && [ "$installed" != "$running" ]; then status WARN "Newer kernel installed ($installed), running $running"; else status OK "No reboot pending detected"; fi
    fi
    track "Pending reboot"
}

health_score() {
    # prints lines "STATUS|message" then "SCORE|n"
    local score=100 p
    p=$(disk_percent | awk '{print $1}')
    if [ "$p" -ge 90 ]; then echo "FAIL|Root filesystem ${p}% full"; score=$((score - 15)); elif [ "$p" -ge 80 ]; then echo "WARN|Root filesystem ${p}% full"; score=$((score - 5)); else echo "OK|Root filesystem ${p}% used"; fi
    p=$(mem_percent | awk '{print $1}')
    if [ "$p" -ge 90 ]; then echo "WARN|Memory ${p}% used"; score=$((score - 10)); else echo "OK|Memory ${p}% used"; fi
    local up; up=$(awk '{print int($1/86400)}' /proc/uptime)
    if [ "$up" -gt 30 ]; then echo "WARN|Uptime $up days (patch and reboot)"; score=$((score - 5)); else echo "OK|Uptime $up days"; fi
    local failed; failed=$(systemctl --failed --no-legend 2>/dev/null | wc -l)
    if [ "$failed" -gt 0 ]; then echo "WARN|$failed failed systemd unit(s)"; score=$((score - 10)); else echo "OK|No failed units"; fi
    if [ -f /var/run/reboot-required ]; then echo "WARN|Reboot required"; score=$((score - 5)); fi
    local oom; oom=$(journalctl -k --since '7 days ago' -q --no-pager 2>/dev/null | grep -ci 'out of memory')
    if [ "${oom:-0}" -gt 0 ]; then echo "WARN|$oom OOM event(s) in 7 days"; score=$((score - 10)); else echo "OK|No OOM kills in 7 days"; fi
    local load cores; load=$(cut -d' ' -f2 /proc/loadavg | cut -d. -f1); cores=$(nproc)
    if [ "$load" -gt "$cores" ]; then echo "WARN|5-min load $load exceeds $cores cores"; score=$((score - 5)); else echo "OK|Load within capacity"; fi
    local st; st=$(net_state force | cut -d'|' -f1)
    if [ "$st" != Online ]; then echo "WARN|Internet: $st"; score=$((score - 5)); else echo "OK|Internet reachable"; fi
    [ $score -lt 0 ] && score=0
    echo "SCORE|$score"
}

diag_health() {
    section "Quick health score"; echo
    local s m score=0
    while IFS='|' read -r s m; do
        if [ "$s" = SCORE ]; then score=$m; else status "$s" "$m"; fi
    done < <(health_score)
    echo; printf '  Score  '; bar "$score" 30 101 101; echo
    track "Health score $score"
}

html_escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

html_report() {
    local f; f="$(out_dir)/99SAK_report_$(hostname)_$(date +%Y%m%d_%H%M%S).html"
    local score=0 rows="" s m
    while IFS='|' read -r s m; do
        if [ "$s" = SCORE ]; then score=$m; else rows+="<tr><td class=\"$s\">$s</td><td>$(echo "$m" | html_escape)</td></tr>"; fi
    done < <(health_score)
    {
        cat <<EOF
<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>99SAK report - $(hostname)</title>
<style>
:root{--bg:#0f1419;--card:#171d24;--text:#d8dee6;--muted:#8a96a3;--line:#26303b;--ok:#3fb950;--warn:#d29922;--err:#f85149;--accent:#39c5cf}
@media (prefers-color-scheme: light){:root{--bg:#f6f8fa;--card:#fff;--text:#1f2328;--muted:#59636e;--line:#d0d7de;--accent:#0969da}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:14px/1.5 system-ui,sans-serif}
main{max-width:1100px;margin:0 auto;padding:24px 16px}h1{margin:0;font-size:22px}h2{font-size:15px;text-transform:uppercase;letter-spacing:.06em;color:var(--accent);margin:28px 0 8px}
.sub{color:var(--muted)}.card{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:12px 16px;overflow-x:auto}
table{border-collapse:collapse;width:100%}td,th{padding:6px 8px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}
pre{margin:0;white-space:pre-wrap;font:12px/1.45 ui-monospace,monospace}.OK{color:var(--ok)}.WARN{color:var(--warn)}.FAIL{color:var(--err)}
.score{font-size:40px;font-weight:700}footer{margin-top:32px;color:var(--muted);font-size:12px}
</style></head><body><main>
<h1>System report: $(hostname)</h1>
<div class="sub">Generated $(date '+%F %R') by 99SAK v$VERSION (Linux) as $(real_user)</div>
<h2>Health</h2><div class="card"><div class="score">$score/100</div><table>$rows</table></div>
EOF
        local title cmd
        for title in "Hardware" "Operating system" "Filesystems" "Block devices" "Network" "Listening sockets" "Failed units" "Recent errors"; do
            case "$title" in
                Hardware) cmd="diag_hardware" ;; "Operating system") cmd="hostnamectl 2>/dev/null || uname -a" ;;
                Filesystems) cmd="df -hT -x tmpfs -x devtmpfs -x squashfs" ;; "Block devices") cmd="lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,MODEL" ;;
                Network) cmd="ip -br addr; echo; ip route; echo; dns_servers" ;; "Listening sockets") cmd="ss -tulpn" ;;
                "Failed units") cmd="systemctl --failed --no-pager" ;; "Recent errors") cmd="journalctl -p 3 -b --no-pager -q | tail -40" ;;
            esac
            printf '<h2>%s</h2><div class="card"><pre>' "$title"
            NO_TRACK=1 eval "$cmd" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | html_escape
            printf '</pre></div>\n'
        done
        echo '<footer>99SAK - Swiss Army Knife for IT. Developed by Salah Eddine Medkour (salaheddinemedkour.me).</footer></main></body></html>'
    } > "$f"
    [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER" "$f" 2>/dev/null
    echo "$f"
}

diag_report() {
    status STEP "Building HTML report"
    local f; f=$(html_report)
    status OK "Saved $f"
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && have xdg-open && yesno "Open it now?" y; then as_user xdg-open "$f" >/dev/null 2>&1 & fi
    track "HTML report"
}

# =============================================================================
# K - FIX FLOWS
# =============================================================================

# id|name|risk|reboot|description
FLOWS=(
    "network|Network connectivity repair|Moderate|no|No internet, no IP, stack broken after VPN changes."
    "dns|DNS resolution repair|Low|no|Sites do not load but IPs work, stale records."
    "slow|Slow system tune-up|Low|no|Low disk space, bloated caches and journals."
    "graphics|Graphics and gaming repair|Low|no|Game crashes, shader stutter, wrong GPU driver."
    "packages|Package manager repair|Moderate|no|Broken installs, locked or interrupted updates."
    "printer|Printer and CUPS repair|Low|no|Jobs stuck, printer paused or offline."
    "audio|Audio repair|Low|no|No sound, devices missing after suspend."
    "bluetooth|Bluetooth repair|Low|no|Adapter blocked, devices will not pair."
    "time|Time sync repair|Low|no|Clock drift, TLS and Kerberos failures."
    "disk|Disk health check|Low|no|I/O errors, read-only remounts, failing drive."
    "integrity|Package file integrity check|Low|no|Modified or corrupted system files."
    "desktop|Desktop caches repair|Low|no|Wrong icons, missing fonts, menu entries gone."
    "search|File search index rebuild|Low|no|locate/desktop search misses files."
)

flow_steps() {
    # Prints "label|command" lines for a flow id
    case "$1" in
        network) cat <<'EOF'
Snapshot network config|{ ip addr; ip route; cat /etc/resolv.conf; } > "$(out_dir)/network_before_$(date +%s).txt"; echo saved
Restart NetworkManager / networkd|systemctl restart NetworkManager 2>/dev/null || systemctl restart systemd-networkd 2>/dev/null || systemctl restart networking 2>/dev/null; sleep 4; echo restarted
Restart systemd-resolved|systemctl restart systemd-resolved 2>/dev/null || echo "resolved not in use"
Flush DNS cache|resolvectl flush-caches 2>/dev/null || nscd -i hosts 2>/dev/null || echo "no cache service"
Renew DHCP on default interface|i=$(ip route show default | awk '{print $5; exit}'); [ -n "$i" ] && { networkctl renew "$i" 2>/dev/null || dhclient -v "$i" 2>/dev/null || nmcli dev reapply "$i" 2>/dev/null; }; echo "iface ${i:-none}"
Unblock radios|rfkill unblock all 2>/dev/null; rfkill list 2>/dev/null | grep -c 'blocked: yes' | xargs echo "still blocked:"
Test connectivity|net_state force
EOF
        ;;
        dns) cat <<'EOF'
Show DNS servers|dns_servers
Flush resolver cache|resolvectl flush-caches 2>/dev/null || nscd -i hosts 2>/dev/null || echo "no cache service"
Restart systemd-resolved|systemctl restart systemd-resolved 2>/dev/null || echo "resolved not in use"
Compare resolvers|net_dns_bench
Check /etc/hosts overrides|grep -vE '^\s*(#|$)' /etc/hosts
Check nsswitch hosts order|grep '^hosts' /etc/nsswitch.conf
EOF
        ;;
        slow) cat <<'EOF'
Top consumers|ps -eo comm,%cpu,%mem --sort=-%cpu | head -6
Clean old temp files|find /tmp /var/tmp -xdev -mindepth 1 -mtime +7 -delete 2>/dev/null; echo done
Clean package cache|case "$PKG" in apt) apt-get clean;; dnf) dnf clean all;; yum) yum clean all;; pacman) pacman -Sc --noconfirm;; zypper) zypper clean -a;; esac
Vacuum journal to 7 days|journalctl --vacuum-time=7d 2>&1 | tail -1
Clear user thumbnail cache|rm -rf "$(real_home)/.cache/thumbnails/"*; echo done
Remove unused flatpak runtimes|command -v flatpak >/dev/null && flatpak uninstall --unused -y || echo "flatpak not installed"
TRIM SSDs|fstrim -av 2>/dev/null || echo "fstrim unavailable"
Free space on /|df -h /
EOF
        ;;
        graphics) cat <<'EOF'
GPU and driver in use|lspci -k 2>/dev/null | grep -A3 -Ei 'vga|3d|display'
OpenGL renderer|command -v glxinfo >/dev/null && glxinfo -B 2>/dev/null | grep -E 'renderer|version' || echo "install mesa-utils for details"
Vulkan devices|command -v vulkaninfo >/dev/null && vulkaninfo --summary 2>/dev/null | grep -E 'deviceName|driverName' || echo "install vulkan-tools for details"
Clear shader caches|h=$(real_home); rm -rf "$h/.cache/mesa_shader_cache" "$h/.cache/mesa_shader_cache_db" "$h/.nv/GLCache" "$h/.cache/nvidia/GLCache" "$h/.cache/radv_builtin_shaders64"; echo cleared
Check 32-bit support (Steam/Wine)|case "$PKG" in apt) dpkg --print-foreign-architectures | grep -q i386 && echo "i386 enabled" || echo "i386 NOT enabled: dpkg --add-architecture i386";; pacman) grep -q '^\[multilib\]' /etc/pacman.conf && echo "multilib enabled" || echo "multilib NOT enabled";; *) echo "check your distro docs";; esac
Recent GPU errors|journalctl -k -b --no-pager -q 2>/dev/null | grep -Ei 'nvidia|amdgpu|i915|drm' | grep -Ei 'error|fail|hang' | tail -5; echo checked
EOF
        ;;
        packages) cat <<'EOF'
Remove stale locks (only if no package manager is running)|if pgrep -x 'apt|apt-get|dpkg|dnf|yum|pacman|zypper' >/dev/null; then echo "package manager running, skipped"; else rm -f /var/lib/dpkg/lock /var/lib/dpkg/lock-frontend /var/cache/apt/archives/lock /var/lib/pacman/db.lck 2>/dev/null; echo checked; fi
Finish interrupted installs|case "$PKG" in apt) dpkg --configure -a && apt-get -f install -y;; dnf) dnf distro-sync -y --refresh 2>&1 | tail -3;; pacman) pacman -Dk;; zypper) zypper verify -y;; *) echo n/a;; esac
Clean and refresh metadata|case "$PKG" in apt) apt-get clean && apt-get update;; dnf) dnf clean all && dnf makecache;; yum) yum clean all && yum makecache;; pacman) pacman -Syy;; zypper) zypper clean -a && zypper refresh;; esac
Check for broken packages|case "$PKG" in apt) apt-get check;; dnf|yum) rpm -Va --nofiles --nodigest 2>&1 | head -10; echo checked;; pacman) pacman -Qk 2>&1 | grep -v ' 0 missing' | head -10; echo checked;; *) echo n/a;; esac
EOF
        ;;
        printer) cat <<'EOF'
Cancel all queued jobs|cancel -a 2>/dev/null && echo cancelled || echo "no CUPS client"
Restart CUPS|systemctl restart cups && systemctl is-active cups
Enable printers and accept jobs|for p in $(lpstat -p 2>/dev/null | awk '{print $2}'); do cupsenable "$p"; cupsaccept "$p"; done; echo done
Printer status|lpstat -t 2>/dev/null | head -20
EOF
        ;;
        audio) cat <<'EOF'
Restart PipeWire / PulseAudio (user)|as_user systemctl --user restart pipewire pipewire-pulse wireplumber 2>/dev/null || as_user pulseaudio -k 2>/dev/null; echo restarted
Reload ALSA|alsactl init 2>/dev/null; echo done
Sound cards|aplay -l 2>/dev/null || cat /proc/asound/cards
Default sink|as_user pactl info 2>/dev/null | grep -E 'Server Name|Default Sink' || echo "pactl not available"
EOF
        ;;
        bluetooth) cat <<'EOF'
Unblock Bluetooth radio|rfkill unblock bluetooth 2>/dev/null; rfkill list bluetooth 2>/dev/null
Reload btusb driver|modprobe -r btusb 2>/dev/null; sleep 1; modprobe btusb 2>/dev/null; echo reloaded
Restart bluetooth service|systemctl restart bluetooth && systemctl is-active bluetooth
Controller status|bluetoothctl show 2>/dev/null | grep -E 'Controller|Powered|Pairable' || echo "bluetoothctl not available"
EOF
        ;;
        time) cat <<'EOF'
Enable NTP|timedatectl set-ntp true && echo enabled
Restart time service|systemctl restart systemd-timesyncd 2>/dev/null || systemctl restart chronyd 2>/dev/null || systemctl restart chrony 2>/dev/null; echo restarted
Force step if chrony|command -v chronyc >/dev/null && chronyc makestep || echo "timesyncd in use"
Status|sleep 2; timedatectl | grep -E 'Local time|synchronized|NTP service'
EOF
        ;;
        disk) cat <<'EOF'
Filesystem usage|df -hT -x tmpfs -x devtmpfs -x squashfs
SMART overall health|command -v smartctl >/dev/null && for d in $(lsblk -dn -o NAME,TYPE | awk '$2=="disk"{print "/dev/"$1}'); do echo "$d: $(smartctl -H "$d" 2>/dev/null | grep -Ei 'overall|Health Status' | cut -d: -f2)"; done || echo "install smartmontools"
Kernel I/O errors this boot|journalctl -k -b --no-pager -q 2>/dev/null | grep -Ei 'I/O error|EXT4-fs error|BTRFS error|XFS.*error|remount.*read-only' | tail -10; echo checked
Read-only mounts|findmnt -rno TARGET,OPTIONS | awk '$2 ~ /(^|,)ro(,|$)/' | grep -vE '^/(snap|sys|proc)' || echo "none unexpected"
Btrfs scrub status|command -v btrfs >/dev/null && btrfs scrub status / 2>/dev/null || echo "not btrfs"
EOF
        ;;
        integrity) cat <<'EOF'
Verify package files|case "$PKG" in apt) command -v debsums >/dev/null && debsums -s 2>&1 | head -20 || dpkg --verify 2>&1 | head -20;; dnf|yum|zypper) rpm -Va 2>/dev/null | grep -v '^\.\.\.\.\.\.\.\.\.' | head -20;; pacman) pacman -Qkk 2>/dev/null | grep -v ' 0 altered' | head -20;; *) echo n/a;; esac; echo verified
Check for orphaned shared libraries|command -v ldconfig >/dev/null && ldconfig -p | wc -l | xargs echo "libraries in cache:"
EOF
        ;;
        desktop) cat <<'EOF'
Clear thumbnail and icon caches|h=$(real_home); rm -rf "$h/.cache/thumbnails" "$h/.cache/icon-cache.kcache"; echo cleared
Rebuild font cache|fc-cache -f 2>/dev/null && echo rebuilt || echo "fontconfig not installed"
Update desktop menu database|update-desktop-database 2>/dev/null; as_user update-desktop-database "$(real_home)/.local/share/applications" 2>/dev/null; echo updated
Refresh icon theme caches|for d in /usr/share/icons/*/; do gtk-update-icon-cache -q -f "$d" 2>/dev/null; done; echo refreshed
EOF
        ;;
        search) cat <<'EOF'
Rebuild locate database|command -v updatedb >/dev/null && updatedb && echo rebuilt || echo "locate/plocate not installed"
Reset GNOME tracker index|command -v tracker3 >/dev/null && as_user tracker3 reset -s -r 2>/dev/null; echo done
Restart KDE baloo index|command -v balooctl >/dev/null && { as_user balooctl purge 2>/dev/null; as_user balooctl enable 2>/dev/null; }; echo done
EOF
        ;;
    esac
}

flow_run_here() {
    # Runs a flow in the current terminal with per-step status and a summary.
    local id=$1 line name ok=0 fail=0 n=0 total label cmd start
    line=$(printf '%s\n' "${FLOWS[@]}" | grep "^$id|") || { echo "Unknown flow: $id"; return 2; }
    IFS='|' read -r _ name _ _ _ <<< "$line"
    total=$(flow_steps "$id" | grep -c .)
    printf '\n  %s99SAK FIX FLOW  %s%s\n' "$C_CYAN" "${name^^}" "$C_RESET"; divider
    log FLOW "[$id] started"
    while IFS='|' read -r label cmd; do
        [ -z "$label" ] && continue
        n=$((n + 1))
        printf '\n  %s[%d/%d] %s%s\n' "$C_WHITE" "$n" "$total" "$label" "$C_RESET"
        start=$(date +%s)
        if out=$(eval "$cmd" 2>&1 < /dev/null); then
            [ -n "$out" ] && printf '%s\n' "$out" | sed 's/^/         /' | head -25
            printf '         %sOK  (%ss)%s\n' "$C_GREEN" $(( $(date +%s) - start )) "$C_RESET"; ok=$((ok + 1)); log FLOW "[$id] OK    $label"
        else
            [ -n "$out" ] && printf '%s\n' "$out" | sed 's/^/         /' | head -25
            printf '         %sFAILED%s\n' "$C_RED" "$C_RESET"; fail=$((fail + 1)); log FLOW "[$id] FAIL  $label"
        fi
    done < <(flow_steps "$id")
    echo; divider
    printf '  Finished: %s%d OK%s, %s%d failed%s\n' "$C_GREEN" "$ok" "$C_RESET" "$( [ $fail -gt 0 ] && echo "$C_YELLOW" )" "$fail" "$C_RESET"
    log FLOW "[$id] finished ok=$ok fail=$fail"
    [ "$fail" -eq 0 ]
}

flow_launch() {
    # Opens the flow in a separate terminal window when possible.
    local id=$1 inner t
    inner="bash '$SELF' __flowrun '$id'; echo; read -r -p '  Press Enter to close this window ' _"
    if [ -n "${TMUX:-}" ] && have tmux; then
        tmux new-window -n "99sak-$id" "$inner" && { status OK "Flow opened in tmux window 99sak-$id"; return 0; }
    fi
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        for t in x-terminal-emulator gnome-terminal konsole xfce4-terminal mate-terminal tilix kitty alacritty xterm; do
            have "$t" || continue
            case "$t" in
                gnome-terminal|mate-terminal|tilix) "$t" -- bash -c "$inner" >/dev/null 2>&1 & ;;
                konsole|kitty|alacritty|xterm|x-terminal-emulator|xfce4-terminal) "$t" -e bash -c "$inner" >/dev/null 2>&1 & ;;
            esac
            local pid=$!; sleep 1.5
            if kill -0 "$pid" 2>/dev/null || wait "$pid"; then status OK "Flow opened in a new $t window"; return 0; fi
        done
    fi
    status INFO "No separate window available (headless/SSH). Running here."
    flow_run_here "$id"
}

flow_menu() {
    while true; do
        mini_header "Main  >  Fix Flows"
        section "One-click fix flows"
        printf '  %sEach flow runs a batch of related fixes in a separate window. CLI: ./99SAK.sh flow <id>%s\n\n' "$C_DIM" "$C_RESET"
        local i=1 f id name risk
        for f in "${FLOWS[@]}"; do
            IFS='|' read -r id name risk _ _ <<< "$f"
            printf '  %s[%s%3d%s]%s %-40s %s%-10s%s %s\n' "$C_DIM" "$C_YELLOW" "$i" "$C_DIM" "$C_RESET" "$name" "$C_CYAN" "$id" "$C_RESET" "$( [ "$risk" != Low ] && echo "[$risk risk]")"
            i=$((i + 1))
        done
        hints "# preview-and-run" "B back"
        ask "Flow"
        [ -z "$REPLY" ] || [ "${REPLY^^}" = B ] && return
        local sel=""
        if [[ "$REPLY" =~ ^[0-9]+$ ]] && [ "$REPLY" -ge 1 ] && [ "$REPLY" -le "${#FLOWS[@]}" ]; then sel=${FLOWS[$((REPLY - 1))]}
        else sel=$(printf '%s\n' "${FLOWS[@]}" | grep "^${REPLY,,}|"); fi
        [ -n "$sel" ] || continue
        flow_preview "${sel%%|*}"
    done
}

flow_preview() {
    local id=$1 f name risk desc n=1 label
    f=$(printf '%s\n' "${FLOWS[@]}" | grep "^$id|")
    IFS='|' read -r _ name risk _ desc <<< "$f"
    mini_header "Main  >  Fix Flows  >  $name"
    printf '\n  %s%s%s\n  %s%s%s\n  %sRisk: %s%s\n\n' "$C_WHITE" "$name" "$C_RESET" "$C_DIM" "$desc" "$C_RESET" "$C_DIM" "$risk" "$C_RESET"
    while IFS='|' read -r label _; do printf '    %2d. %s\n' "$n" "$label"; n=$((n + 1)); done < <(flow_steps "$id")
    echo
    if yesno "Run this flow?" y; then flow_launch "$id"; track "Fix flow: $id"; pause; fi
}

# =============================================================================
# S - SOFTWARE INSTALL (official sources)
# =============================================================================

# id|name|category|apt|dnf|pacman|zypper|flatpak|deb_url|rpm_url|github(repo~debregex~rpmregex)|script_url
SOFTWARE=(
    "firefox|Mozilla Firefox|Browsers|firefox|firefox|firefox|MozillaFirefox|org.mozilla.firefox||||"
    "chrome|Google Chrome|Browsers||||||https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb|https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm||"
    "brave|Brave Browser|Browsers|||||com.brave.Browser||||https://dl.brave.com/install.sh"
    "chromium|Chromium|Browsers|chromium|chromium|chromium|chromium|org.chromium.Chromium||||"
    "clamav|ClamAV antivirus|Security|clamav|clamav|clamav|clamav|||||"
    "rkhunter|rkhunter rootkit scanner|Security|rkhunter|rkhunter|rkhunter|rkhunter|||||"
    "chkrootkit|chkrootkit|Security|chkrootkit|chkrootkit||chkrootkit|||||"
    "lynis|Lynis security auditor|Security|lynis|lynis|lynis|lynis|||||"
    "rustdesk|RustDesk remote desktop|Remote support||||||||rustdesk/rustdesk~x86_64\\.deb\$~x86_64\\.rpm\$|"
    "teamviewer|TeamViewer|Remote support||||||https://download.teamviewer.com/download/linux/teamviewer_amd64.deb|https://download.teamviewer.com/download/linux/teamviewer.x86_64.rpm||"
    "remmina|Remmina RDP/VNC client|Remote support|remmina|remmina|remmina|remmina|org.remmina.Remmina||||"
    "htop|htop|Sysadmin tools|htop|htop|htop|htop|||||"
    "btop|btop|Sysadmin tools|btop|btop|btop|btop|||||"
    "ncdu|ncdu disk usage|Sysadmin tools|ncdu|ncdu|ncdu|ncdu|||||"
    "nmap|nmap|Sysadmin tools|nmap|nmap|nmap|nmap|||||"
    "mtr|mtr|Sysadmin tools|mtr-tiny|mtr|mtr|mtr|||||"
    "iperf3|iperf3|Sysadmin tools|iperf3|iperf3|iperf3|iperf3|||||"
    "tcpdump|tcpdump|Sysadmin tools|tcpdump|tcpdump|tcpdump|tcpdump|||||"
    "wireshark|Wireshark|Sysadmin tools|wireshark|wireshark|wireshark-qt|wireshark|org.wireshark.Wireshark||||"
    "dnsutils|dig / nslookup|Sysadmin tools|dnsutils|bind-utils|bind|bind-utils|||||"
    "smartmontools|smartmontools (SMART)|Sysadmin tools|smartmontools|smartmontools|smartmontools|smartmontools|||||"
    "sensors|lm-sensors|Sysadmin tools|lm-sensors|lm_sensors|lm_sensors|sensors|||||"
    "tmux|tmux|Sysadmin tools|tmux|tmux|tmux|tmux|||||"
    "git|Git|Sysadmin tools|git|git|git|git|||||"
    "vscode|Visual Studio Code|Sysadmin tools||||||https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-x64|https://code.visualstudio.com/sha/download?build=stable&os=linux-rpm-x64||"
    "pwsh|PowerShell 7|Sysadmin tools||||||||PowerShell/PowerShell~powershell_[0-9.]+-1\\.deb_amd64\\.deb\$~powershell-[0-9.]+-1\\.rh\\.x86_64\\.rpm\$|"
    "timeshift|Timeshift snapshots|Sysadmin tools|timeshift|timeshift|timeshift|timeshift|||||"
    "gparted|GParted|Sysadmin tools|gparted|gparted|gparted|gparted|||||"
    "p7zip|7-Zip (p7zip)|Sysadmin tools|p7zip-full|p7zip|p7zip|p7zip-full|||||"
    "java|Java runtime (OpenJDK)|Runtimes|default-jre|java-latest-openjdk|jre-openjdk|java-21-openjdk|||||"
    "wine|Wine (run Windows apps)|Runtimes|wine|wine|wine|wine|||||"
    "vlc|VLC media player|Media and communication|vlc|vlc|vlc|vlc|org.videolan.VLC||||"
    "libreoffice|LibreOffice|Media and communication|libreoffice|libreoffice|libreoffice-fresh|libreoffice|org.libreoffice.LibreOffice||||"
    "keepassxc|KeePassXC|Media and communication|keepassxc|keepassxc|keepassxc|keepassxc|org.keepassxc.KeePassXC||||"
    "zoom|Zoom|Media and communication||||||https://zoom.us/client/latest/zoom_amd64.deb|https://zoom.us/client/latest/zoom_x86_64.rpm||"
    "discord|Discord|Media and communication|||||com.discordapp.Discord|https://discord.com/api/download?platform=linux&format=deb|||"
    "steam|Steam|Media and communication|steam-installer|steam|steam|steam|com.valvesoftware.Steam||||"
    "spotify|Spotify|Media and communication|||||com.spotify.Client||||"
)

sw_field() { local IFS='|'; read -r -a _f <<< "$1"; echo "${_f[$2]}"; }

download_file() {
    # download_file URL DEST
    if have curl; then curl -fL --retry 2 --progress-bar -A "99SAK/$VERSION" -o "$2" "$1"
    elif have wget; then wget -q --show-progress -O "$2" "$1"
    else echo "curl or wget is required"; return 1; fi
}

github_asset() {
    # github_asset owner/repo regex -> download URL of latest stable asset
    have curl || return 1
    curl -fsSL -A "99SAK/$VERSION" "https://api.github.com/repos/$1/releases/latest" |
        grep -oE '"browser_download_url": *"[^"]+"' | cut -d'"' -f4 | grep -E "$2" | head -1
}

verify_pkg_file() {
    local f=$1
    status INFO "SHA256 $(sha256sum "$f" | cut -d' ' -f1)"
    case "$f" in
        *.deb) have dpkg-deb && status INFO "Package: $(dpkg-deb -f "$f" Package Version Maintainer | xargs)" ;;
        *.rpm) have rpm && { rpm -K "$f" 2>&1 | grep -qiE 'signatures OK|pgp.*OK|digests signatures OK' && status OK "RPM signature OK" || status WARN "RPM signature not verified (vendor key not imported yet)"; } ;;
    esac
}

sw_install() {
    # sw_install <entry> [download-only]
    local e=$1 dlonly=${2:-} name apt dnf pac zyp flat deb rpm gh script col dest url family
    name=$(sw_field "$e" 1); apt=$(sw_field "$e" 3); dnf=$(sw_field "$e" 4); pac=$(sw_field "$e" 5); zyp=$(sw_field "$e" 6)
    flat=$(sw_field "$e" 7); deb=$(sw_field "$e" 8); rpm=$(sw_field "$e" 9); gh=$(sw_field "$e" 10); script=$(sw_field "$e" 11)
    printf '\n  %s%s%s\n' "$C_WHITE" "$name" "$C_RESET"
    case "$PKG" in apt) family=deb; col=$apt ;; dnf|yum) family=rpm; col=$dnf ;; zypper) family=rpm; col=$zyp ;; pacman) family=arch; col=$pac ;; *) family=other; col="" ;; esac

    if [ -z "$dlonly" ] && [ -n "$col" ]; then
        status STEP "Installing from distro repositories: $col"
        pkg_install "$col" && { status OK "Installed $name"; log ACTION "Installed $name via $PKG"; return 0; }
        status WARN "Repository install failed, trying vendor sources"
    fi
    url=""
    if [ "$family" = deb ] && [ -n "$deb" ]; then url=$deb; dest="$(dl_dir)/${e%%|*}.deb"
    elif [ "$family" = rpm ] && [ -n "$rpm" ]; then url=$rpm; dest="$(dl_dir)/${e%%|*}.rpm"
    elif [ -n "$gh" ] && { [ "$family" = deb ] || [ "$family" = rpm ]; }; then
        local repo dre rre re
        IFS='~' read -r repo dre rre <<< "$gh"
        re=$([ "$family" = deb ] && echo "$dre" || echo "$rre")
        status STEP "Resolving latest release of $repo"
        url=$(github_asset "$repo" "$re")
        dest="$(dl_dir)/${url##*/}"
    fi
    if [ -n "$url" ]; then
        status STEP "Downloading from vendor: $url"
        if download_file "$url" "$dest"; then
            verify_pkg_file "$dest"
            [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER" "$dest" 2>/dev/null
            if [ -n "$dlonly" ]; then status OK "Saved $dest"; return 0; fi
            pkg_install_file "$dest" && { status OK "Installed $name"; log ACTION "Installed $name from $url"; return 0; }
        fi
        status WARN "Vendor package failed"
    fi
    if [ -z "$dlonly" ] && [ -n "$script" ]; then
        status STEP "Using the vendor's official install script: $script"
        if confirm "Run $script as root?"; then
            curl -fsSL "$script" | sh && { status OK "Installed $name"; log ACTION "Installed $name via vendor script"; return 0; }
        fi
    fi
    if [ -z "$dlonly" ] && [ -n "$flat" ] && have flatpak; then
        status STEP "Installing from Flathub: $flat"
        flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
        flatpak install -y flathub "$flat" && { status OK "Installed $name (Flatpak)"; log ACTION "Installed $name via flatpak"; return 0; }
    fi
    status FAIL "No working source for $name on this distro ($PKG)"
    track_err "Install failed: $name"
    return 1
}

sw_batch() {
    local st; st=$(net_state force | cut -d'|' -f1)
    if [ "$st" = Offline ]; then status FAIL "This machine is OFFLINE. Run Diagnostics > Connectivity or flow network first."; return 1; fi
    [ "$PKG" = apt ] && apt-get update -qq
    local e
    for e in "$@"; do sw_install "$e"; done
    track "Software install: $(for e in "$@"; do printf '%s ' "${e%%|*}"; done)"
}

sw_menu() {
    while true; do
        mini_header "Main  >  Software Install"
        printf '  %sDistro repositories first, then the vendor'"'"'s own .deb/.rpm, GitHub release or Flathub.%s\n' "$C_DIM" "$C_RESET"
        printf '  %sPackage manager: %s   Download folder: %s%s\n' "$C_DIM" "${PKG:-none}" "$(dl_dir)" "$C_RESET"
        local i=1 cat="" e c n
        for e in "${SOFTWARE[@]}"; do
            c=$(sw_field "$e" 2); n=$(sw_field "$e" 1)
            if [ "$c" != "$cat" ]; then [ -n "$cat" ] && echo; section "$c"; cat=$c; fi
            printf '  %s[%s%3d%s]%s %-30s' "$C_DIM" "$C_YELLOW" "$i" "$C_DIM" "$C_RESET" "$n"
            [ $((i % 2)) -eq 0 ] && echo
            i=$((i + 1))
        done
        echo
        hints "# install" "1,4,9 batch" "D# download-only" "B back"
        ask "Choice"
        [ -z "$REPLY" ] || [ "${REPLY^^}" = B ] && return
        if [[ "${REPLY^^}" =~ ^D([0-9]+)$ ]]; then sw_install "${SOFTWARE[$((BASH_REMATCH[1] - 1))]}" dl; pause; continue; fi
        local picks=() x
        for x in ${REPLY//,/ }; do
            if [[ "$x" =~ ^[0-9]+$ ]] && [ "$x" -ge 1 ] && [ "$x" -le "${#SOFTWARE[@]}" ]; then picks+=("${SOFTWARE[$((x - 1))]}")
            else for e in "${SOFTWARE[@]}"; do [ "${e%%|*}" = "${x,,}" ] && picks+=("$e"); done; fi
        done
        [ ${#picks[@]} -eq 0 ] && continue
        confirm "Install ${#picks[@]} program(s)?" && sw_batch "${picks[@]}"
        pause
    done
}

# =============================================================================
# W - SAFETY WORKFLOWS
# =============================================================================

wf_menu() {
    while true; do
        mini_header "Main  >  Safety Workflows"
        section "Guided workflows"
        option 1 "Health check            (read-only)"
        option 2 "Security triage         (read-only audit + rootkit scan if installed)"
        option 3 "Pre-maintenance backup  (configs to a tar.gz in your reports folder)"
        hints "# run" "B back"
        ask "Workflow"
        case "${REPLY^^}" in
            1) mini_header "Health check"; diag_health; diag_reboot_needed; sys_failed_units; diag_storage; diag_crashes; pause ;;
            2) mini_header "Security triage"; sec_audit; sec_admins; sec_suid; net_listening; sec_cron; sec_rootkit; pause ;;
            3) local f; f="$(out_dir)/99SAK_config_backup_$(date +%Y%m%d_%H%M%S).tar.gz"
               tar -czf "$f" /etc/hosts /etc/fstab /etc/resolv.conf /etc/ssh /etc/NetworkManager/system-connections /etc/netplan /etc/sysctl.d /etc/crontab 2>/dev/null
               status OK "Saved $f"; track "Config backup"; pause ;;
            B|"") return ;;
        esac
    done
}

# =============================================================================
# EASTER EGGS
# =============================================================================

QUOTES=(
    "There is no place like 127.0.0.1."
    "It is always DNS. Even when it is not, check DNS."
    "Have you tried turning it off and on again?"
    "A backup you have not restored is a rumor."
    "Works on my machine. Shipping my machine."
    "Every temporary fix has a five year warranty."
    "chmod 777 is not a security strategy."
    "Layer 8 issue detected."
)
EXCUSES=(
    "Solar flares are flipping bits in the RAID controller."
    "The DHCP server has entered a period of self-reflection."
    "Somebody unplugged the switch to charge a phone."
    "Duplicate IP address. The other one is the printer. It always wins."
    "systemd decided this was a feature."
    "The cloud is currently experiencing weather."
    "The certificate expired at exactly the worst possible moment."
    "The hamster powering the backup server is on strike."
)

random_quote() { printf '\n  %s"%s"%s\n' "$C_CYAN" "${QUOTES[RANDOM % ${#QUOTES[@]}]}" "$C_RESET"; }

achievement() {
    local a
    for a in "${ACHIEVEMENTS[@]}"; do [ "$a" = "$1" ] && return; done
    ACHIEVEMENTS+=("$1")
    printf '\n  %s+---------------------------------------------+\n' "$C_MAGENTA"
    printf '  | ACHIEVEMENT UNLOCKED: %-22s|\n  | %-44s|\n' "$1" "$2"
    printf '  +---------------------------------------------+%s\n' "$C_RESET"
    log DEBUG "Achievement: $1"
}

check_achievements() {
    case "$ACTIONS" in 1) achievement "First Blood" "Ran your first command." ;; 10) achievement "Power User" "Ten commands in one session." ;;
        25) achievement "Sysadmin Mode" "Twenty-five commands. Coffee break?" ;; 50) achievement "Do You Sleep?" "Fifty commands." ;; esac
    [ "${#VISITED[@]}" -ge 7 ] && achievement "Cartographer" "Visited every command category."
    local h; h=$((10#$(date +%H)))
    [ "$h" -lt 5 ] && achievement "Night Owl" "Fixing things between midnight and 5 AM."
}

egg_matrix() {
    local w h end x
    w=$(tput cols 2>/dev/null || echo 80); h=$(tput lines 2>/dev/null || echo 24)
    local chars="01ABCDEF<>/=+*#99SAK"
    declare -a drops
    for ((x = 0; x < w; x += 2)); do drops[x]=$((RANDOM % h - h)); done
    tput civis 2>/dev/null; clear
    end=$(( $(date +%s) + 6 ))
    while [ "$(date +%s)" -lt "$end" ]; do
        for ((x = 0; x < w; x += 2)); do
            local y=${drops[x]}
            [ "$y" -ge 0 ] && [ "$y" -lt "$h" ] && printf '\e[%d;%dH%s%s' $((y + 1)) $((x + 1)) "$C_GREEN" "${chars:RANDOM % ${#chars}:1}"
            [ $((y - 6)) -ge 0 ] && [ $((y - 6)) -lt "$h" ] && printf '\e[%d;%dH ' $((y - 5)) $((x + 1))
            if [ "$y" -gt $((h + 6)) ]; then drops[x]=$((RANDOM % 10 - 10)); else drops[x]=$((y + 1)); fi
        done
        read -r -s -n 1 -t 0.05 _ && break
    done
    tput cnorm 2>/dev/null; printf '%s' "$C_RESET"; clear
    printf '\n  %sWake up, admin...\n  The ticket queue has you.%s\n' "$C_GREEN" "$C_RESET"
}

egg_panic() {
    clear
    printf '%s' "$C_WHITE"
    cat <<'EOF'
[    0.000000] Kernel panic - not syncing: Attempted to kill coffee!
[    0.000001] CPU: 0 PID: 1 Comm: user.sys Tainted: P  PEBKAC
[    0.000002] Call Trace:
[    0.000003]  monday_morning+0x99/0x5ak
[    0.000004]  meeting_that_could_have_been_an_email+0x42/0x42
[    0.000005] ---[ end Kernel panic - not syncing ]---
EOF
    printf '%s' "$C_RESET"; sleep 3; clear
    printf '\n  %sJust kidding. Nothing crashed. Your blood pressure, however...%s\n' "$C_GREEN" "$C_RESET"
}

egg_konami() {
    clear
    local colors=("$C_RED" "$C_YELLOW" "$C_GREEN" "$C_CYAN" "$C_MAGENTA") r l i
    local art=('   ___  ___  ____    _    _  __' '  / _ \/ _ \/ ___|  / \  | |/ /' ' | (_) \_, /\___ \ / _ \ | '"'"' / ' '  \__, |/ /  ___) / ___ \| . \ ' '    /_//_/  |____/_/   \_\_|\_\')
    for r in 0 1 2; do
        clear; echo; i=$r
        for l in "${art[@]}"; do printf '  %s%s%s\n' "${colors[i % 5]}" "$l" "$C_RESET"; i=$((i + 1)); done
        sleep 0.3
    done
    printf '\n  %s+30 lives. God mode enabled.%s\n' "$C_YELLOW" "$C_RESET"
    achievement "Up Up Down Down" "You know the code."
}

egg_credits() {
    clear
    local l w; w=$(tput cols 2>/dev/null || echo 80)
    for l in "" "99SAK - Swiss Army Knife for IT" "" "Designed and developed by" "Salah Eddine Medkour" "salaheddinemedkour.me" "" "Special thanks to every help desk tech" "who ever asked \"did you restart it?\"" "" "No printers were harmed in the making of this tool." "(That is a lie.)"; do
        printf '%*s%s%s%s\n' $(( (w - ${#l}) / 2 )) '' "$C_CYAN" "$l" "$C_RESET"; sleep 0.2
    done
}

easter_egg() {
    # Returns 0 when handled.
    local t=${1,,}
    case "$t" in
        *$'\e[A\e[A\e[B\e[B\e[D\e[C\e[D\e[C'ba*) egg_konami ;;
        konami|uuddlrlrba) printf '\n  %sClose. Try it with the arrow keys, then b a, then Enter.%s\n' "$C_DIM" "$C_RESET" ;;
        matrix|neo|redpill) egg_matrix ;;
        coffee|brew|tea|teapot|418) printf '\n%s        ) )\n       ( (\n     ........\n    |        |]\n    \\  TEA   /\n     `------'"'"'%s\n\n  %sHTTP 418: I'"'"'m a teapot. This toolkit refuses to brew coffee (RFC 2324).%s\n' "$C_YELLOW" "$C_RESET" "$C_CYAN" "$C_RESET" ;;
        sudo*) printf '\n  %sYou are already root. With great power comes great responsibility.%s\n' "$C_YELLOW" "$C_RESET" ;;
        42) printf '\n  %sThe answer is 42. The question was "how many tabs do you have open?"%s\n' "$C_CYAN" "$C_RESET" ;;
        xyzzy) printf '\n  %sNothing happens.%s\n' "$C_DIM" "$C_RESET" ;;
        hello|hi|hey) printf '\n  %sHello, %s. What are we fixing today?%s\n' "$C_CYAN" "$(real_user)" "$C_RESET" ;;
        panic|bsod) egg_panic ;;
        excuse|fortune|why) printf '\n  %sOfficial root cause analysis:%s\n  %s%s%s\n' "$C_DIM" "$C_RESET" "$C_YELLOW" "${EXCUSES[RANDOM % ${#EXCUSES[@]}]}" "$C_RESET" ;;
        "rm -rf /"|"rm -rf /*"|"format c:"|":(){ :|:& };:") printf '\n  %sNice try. This knife only cuts problems.%s\n' "$C_RED" "$C_RESET" ;;
        ping) printf '\n  %spong (0 ms, TTL=99)%s\n' "$C_GREEN" "$C_RESET" ;;
        hack|hacker) for l in "Bypassing mainframe firewall" "Reticulating splines" "Downloading more RAM" "Accessing the Gibson"; do printf '  %s> %s...%s' "$C_GREEN" "$l" "$C_RESET"; sleep 0.35; printf ' %s[OK]%s\n' "$C_CYAN" "$C_RESET"; done; printf '\n  ACCESS GRANTED %s(you are exactly as hacked as before)%s\n' "$C_DIM" "$C_RESET" ;;
        credits) egg_credits ;;
        flip|coin) printf '\n  Coin says: %s\n' "$( [ $((RANDOM % 2)) -eq 0 ] && echo 'heads (reboot it)' || echo 'tails (reinstall it)')" ;;
        roll|dice|d20) local r=$((RANDOM % 20 + 1)); printf '\n  d20: %d%s\n' "$r" "$( [ "$r" = 20 ] && echo '  CRITICAL FIX!'; [ "$r" = 1 ] && echo '  critical failure. It was DNS.')" ;;
        quote|wisdom) random_quote ;;
        achievements|trophies) echo; if [ ${#ACHIEVEMENTS[@]} -eq 0 ]; then printf '  %sNo achievements yet. Go fix something.%s\n' "$C_DIM" "$C_RESET"; else printf '  * %s\n' "${ACHIEVEMENTS[@]}"; fi ;;
        *) return 1 ;;
    esac
    log DEBUG "Easter egg: $t"
    case "$t" in *$'\e'*) ;; *) achievement "Curious Mind" "Found a hidden command." ;; esac
    return 0
}

invalid_choice() {
    INVALID_STREAK=$((INVALID_STREAK + 1))
    if [ "$INVALID_STREAK" -ge 3 ]; then
        INVALID_STREAK=0
        clear; printf '\n  %sToo many invalid inputs. Initiating self-defense protocol.\n  Deleting /usr/bin ...%s\n\n' "$C_RED" "$C_RESET"
        local i f
        for i in $(seq 0 9 100); do f=$(printf '%s\n' bash ls systemd regrets.so printer.ko | shuf -n1 2>/dev/null || echo bash); printf '\r  [%-25s] %3d%%  %-14s' "$(printf '%*s' $((i / 4)) '' | tr ' ' '#')" "$i" "$f"; sleep 0.15; done
        printf '\n\n  %sJust kidding. Nothing was deleted. Please use the menu keys.%s\n' "$C_GREEN" "$C_RESET"; sleep 2
    elif [ "$INVALID_STREAK" -eq 2 ]; then
        printf '\n  %s+--------------------------------+\n  |     Achievement Unlocked!      |\n  |  You found 99 ways to break    |\n  |  ...I mean, fix your system.   |\n  +--------------------------------+%s\n' "$C_YELLOW" "$C_RESET"
        sleep 1.5
    else
        printf '  %sNot a menu option. Type ? for help or / to search.%s\n' "$C_DIM" "$C_RESET"; sleep 0.9
    fi
}

# =============================================================================
# REGISTRY
# =============================================================================

register_all() {
    reg A "Interfaces"        "Show network interfaces"            net_ifaces
    reg A "Interfaces"        "Bring an interface up"              net_link_up
    reg A "Interfaces"        "Bring an interface down"            net_link_down
    reg A "Interfaces"        "Restart an interface"               net_link_restart
    reg A "IP and DNS"        "Full IP configuration"              net_ipconfig
    reg A "IP and DNS"        "Release and renew DHCP lease"       net_renew
    reg A "IP and DNS"        "Flush DNS cache"                    net_flush_dns
    reg A "IP and DNS"        "DNS cache statistics"               net_dns_cache
    reg A "IP and DNS"        "Set DNS: Cloudflare 1.1.1.1"        net_set_dns Cloudflare 1.1.1.1 1.0.0.1
    reg A "IP and DNS"        "Set DNS: Google 8.8.8.8"            net_set_dns Google 8.8.8.8 8.8.4.4
    reg A "IP and DNS"        "Set DNS: Quad9 9.9.9.9"             net_set_dns Quad9 9.9.9.9 149.112.112.112
    reg A "IP and DNS"        "Set custom DNS servers"             net_custom_dns
    reg A "IP and DNS"        "Reset DNS to automatic (DHCP)"      net_reset_dns
    reg A "IP and DNS"        "DNS latency benchmark"              net_dns_bench
    reg A "Testing"           "Ping a host"                        net_ping
    reg A "Testing"           "Ping monitor (loss and stats)"      net_ping_monitor
    reg A "Testing"           "Traceroute / mtr"                   net_trace
    reg A "Testing"           "Test a TCP port"                    net_port_test
    reg A "Testing"           "Internet speed test"                net_speedtest
    reg A "Testing"           "Public IP address"                  net_public_ip
    reg A "Testing"           "Path MTU discovery"                 net_mtu
    reg A "Testing"           "DNS lookup"                         net_lookup
    reg A "Testing"           "LAN device scanner (/24)"           net_lan_scan
    reg A "Connections and ports" "Active connections"             net_connections
    reg A "Connections and ports" "Listening ports with process"   net_listening
    reg A "Connections and ports" "Scan common ports on a host"    net_scan_ports
    reg A "Connections and ports" "Check listening vs risky list"  net_bad_ports
    reg A "Routing and proxy" "Proxy settings"                     net_proxy
    reg A "Routing and proxy" "Neighbor (ARP) table"               net_arp
    reg A "Routing and proxy" "Routing table"                      net_routes
    reg A "Routing and proxy" "Add a static route"                 net_add_route
    reg A "Routing and proxy" "Remove a static route"              net_del_route
    reg A "Wi-Fi and export"  "Saved Wi-Fi profiles"               net_wifi_profiles
    reg A "Wi-Fi and export"  "Saved Wi-Fi passwords"              net_wifi_passwords
    reg A "Wi-Fi and export"  "Wi-Fi networks and signal"          net_wifi_signal
    reg A "Wi-Fi and export"  "Export network info to .txt"        net_export

    reg B "Information"       "System info"                        sys_info
    reg B "Information"       "Disk usage"                         sys_disk
    reg B "Information"       "Uptime, load and memory"            sys_mem
    reg B "Information"       "Largest files and folders"          sys_largest
    reg B "Information"       "Temp, cache and log sizes"          sys_tmp_sizes
    reg B "Cleanup"           "Clean old temp files"               sys_clean_tmp
    reg B "Cleanup"           "Clean package cache"                sys_clean_pkg_cache
    reg B "Cleanup"           "Shrink systemd journal"             sys_vacuum_journal
    reg B "Cleanup"           "Empty Trash"                        sys_trash
    reg B "Cleanup"           "Clear thumbnail cache"              sys_thumbs
    reg B "Cleanup"           "Remove orphaned packages"           sys_autoremove
    reg B "Services"          "Failed systemd units"               sys_failed_units
    reg B "Services"          "Running services"                   sys_services
    reg B "Services"          "Start a service"                    svc_action start
    reg B "Services"          "Stop a service"                     svc_action stop
    reg B "Services"          "Restart a service"                  svc_action restart
    reg B "Services"          "Enable a service at boot"           svc_action enable
    reg B "Services"          "Disable a service at boot"          svc_action disable
    reg B "Startup and updates" "Enabled units and autostart"      sys_enabled
    reg B "Startup and updates" "Timers and cron jobs"             sys_timers
    reg B "Startup and updates" "Check for updates"                sys_updates_check
    reg B "Startup and updates" "Install all updates"              sys_update
    reg B "Power and storage" "Power profile"                      sys_power
    reg B "Power and storage" "TRIM all SSDs now"                  sys_trim
    reg B "System control"    "Export system info to .txt"         sys_export
    reg B "System control"    "Reboot into UEFI setup"             sys_fw_reboot
    reg B "System control"    "Reboot now"                         sys_reboot
    reg B "System control"    "Shut down now"                      sys_shutdown

    reg C "Audit"             "Security audit (scored)"            sec_audit
    reg C "Audit"             "Admin (sudo/wheel) members"         sec_admins
    reg C "Audit"             "Human user accounts"                sec_users
    reg C "Audit"             "Failed logins (24 h)"               sec_failed
    reg C "Audit"             "Last logins"                        sec_last
    reg C "Audit"             "Recently installed packages"        sec_recent_pkgs
    reg C "Audit"             "Unusual SUID binaries"              sec_suid
    reg C "Audit"             "Cron persistence review"            sec_cron
    reg C "Audit"             "SSH server hardening"               sec_ssh_audit
    reg C "Audit"             "Top processes"                      sec_top
    reg C "Malware"           "Rootkit scan (rkhunter/chkrootkit)" sec_rootkit
    reg C "Malware"           "ClamAV scan a folder"               sec_clamscan
    reg C "Firewall"          "Firewall status"                    fw_status
    reg C "Firewall"          "Enable firewall"                    fw_enable
    reg C "Firewall"          "Disable firewall"                   fw_disable
    reg C "Hosts file"        "Block a host"                       hosts_block
    reg C "Hosts file"        "Unblock a host"                     hosts_unblock
    reg C "Hosts file"        "View hosts entries"                 hosts_view
    reg C "Privacy"           "Lock all sessions"                  sec_lock
    reg C "Privacy"           "Clear recent files list"            sec_clear_recent

    reg D "Programs and processes" "Installed packages"            util_packages
    reg D "Programs and processes" "Kill a process by name"        util_kill
    reg D "Users"             "Create an admin user"               util_add_admin
    reg D "Users"             "Remove a user"                      util_del_user
    reg D "Users"             "Change a password"                  util_passwd
    reg D "Tools"             "Generate a strong password"         util_pwgen
    reg D "Tools"             "Hash a file"                        util_hash
    reg D "Tools"             "Screenshot to reports folder"       util_screenshot
    reg D "Tools"             "Set time zone"                      util_tz
    reg D "Tools"             "Journal errors this boot"           util_journal_errors
    reg D "Tools"             "Open reports folder"                util_reports
    reg D "Devices"           "Block devices"                      util_blk
    reg D "Devices"           "USB and PCI devices"                util_usb
    reg D "Devices"           "Mount an ISO"                       util_mount_iso
    reg D "Devices"           "Unmount the ISO"                    util_umount_iso

    reg E "Shares and drives" "Samba shares"                       share_smb
    reg E "Shares and drives" "NFS exports"                        share_nfs
    reg E "Shares and drives" "Mount an SMB share"                 share_mount
    reg E "Shares and drives" "Unmount a share"                    share_umount
    reg E "Shares and drives" "All mounts"                         share_mounts
    reg E "Time and backup"   "Time and NTP status"                time_status
    reg E "Time and backup"   "Sync time now"                      time_sync
    reg E "Time and backup"   "Swap status"                        swap_status
    reg E "Time and backup"   "Back up the 99SAK folder"           backup_self

    reg F "Packages"          "List snaps"                         tw_snaps
    reg F "Packages"          "List flatpaks"                      tw_flatpaks
    reg F "Packages"          "Remove unused flatpak runtimes"     tw_flatpak_unused
    reg F "Packages"          "Remove old snap revisions"          tw_snap_old
    reg F "Privacy and tuning" "Disable telemetry and crash reports" tw_telemetry
    reg F "Privacy and tuning" "Desktop swappiness to 10"          tw_swappiness
    reg F "Privacy and tuning" "Enable weekly SSD TRIM"            tw_trim_timer
    reg F "Privacy and tuning" "Autostart entries"                 tw_autostart
    reg F "Privacy and tuning" "Stop desktop file indexers"        tw_indexer

    reg G "Live"              "Live performance dashboard"         diag_dashboard
    reg G "Live"              "Online / offline connectivity check" diag_connectivity
    reg G "Live"              "Quick health score"                 diag_health
    reg G "Live"              "Top CPU and memory consumers"       diag_top
    reg G "Live"              "Network throughput sample"          diag_throughput
    reg G "Hardware"          "Hardware inventory and serial"      diag_hardware
    reg G "Hardware"          "Storage health (SMART)"             diag_storage
    reg G "Hardware"          "Battery health and wear"            diag_battery
    reg G "Hardware"          "Temperatures"                       diag_thermal
    reg G "History"           "Errors, crashes and OOM history"    diag_crashes
    reg G "History"           "Boot performance"                   diag_boot
    reg G "History"           "Pending reboot check"               diag_reboot_needed
    reg G "Reports"           "Full HTML system report"            diag_report

    local f id name e
    for f in "${FLOWS[@]}"; do IFS='|' read -r id name _ _ _ <<< "$f"; reg K "Fix flows" "Fix flow: $name" flow_preview "$id"; done
    for e in "${SOFTWARE[@]}"; do reg S "$(sw_field "$e" 2)" "Install $(sw_field "$e" 1)" sw_index_install "${e%%|*}"; done
}

sw_index_install() {
    local e
    for e in "${SOFTWARE[@]}"; do
        if [ "${e%%|*}" = "$1" ]; then confirm "Install $(sw_field "$e" 1)?" && sw_batch "$e"; return; fi
    done
}

# =============================================================================
# MENUS
# =============================================================================

category_menu() {
    local cat=$1 i choice idx grp
    case "$cat" in K) flow_menu; return ;; S) sw_menu; return ;; W) wf_menu; return ;; esac
    VISITED[$cat]=1
    while true; do
        mini_header "Main  >  ${CAT_NAME[$cat]}"
        grp=""
        for i in "${!R_CAT[@]}"; do
            [ "${R_CAT[$i]}" = "$cat" ] || continue
            if [ "${R_GRP[$i]}" != "$grp" ]; then grp=${R_GRP[$i]}; section "$grp"; fi
            option "${R_NUM[$i]}" "${R_DESC[$i]}"
        done
        echo
        hints "# run" "A7 jump" "/ search" "R repeat" "? help" "B back"
        ask "${CAT_NAME[$cat]}"; choice=$REPLY
        case "${choice^^}" in
            B|"") return ;;
            "?") show_help; continue ;;
            Q) return ;;
            /*) search_mode "${choice:1}"; continue ;;
            R) [ -n "$LAST_CODE" ] && idx=$(find_code "$LAST_CODE") ;;
            *)
                if [[ "$choice" =~ ^[0-9]+$ ]]; then idx=$(find_code "$cat$choice")
                else idx=$(find_code "$choice"); fi ;;
        esac
        if [ -z "${idx:-}" ]; then
            if easter_egg "$choice"; then pause; else invalid_choice; fi
            continue
        fi
        while true; do run_index "$idx"; after_cmd; [ "$AFTER" = R ] || break; done
        idx=""
        [ "$AFTER" = B ] && return
    done
}

search_mode() {
    local q=$1 i n=0 hits=() w hay ok
    if [ -z "$q" ]; then mini_header "Main  >  Search"; ask "Search (dns, wifi, firewall, chrome...)"; q=$REPLY; [ -n "$q" ] || return; fi
    mini_header "Main  >  Search  >  $q"
    for i in "${!R_CAT[@]}"; do
        hay="${R_DESC[$i],,} ${R_GRP[$i],,} ${CAT_NAME[${R_CAT[$i]}],,}"; ok=1
        for w in ${q,,}; do [[ "$hay" == *"$w"* ]] || { ok=0; break; }; done
        [ $ok -eq 1 ] && hits+=("$i")
    done
    if [ ${#hits[@]} -eq 0 ]; then printf '  %sNo results for %s.%s\n' "$C_YELLOW" "$q" "$C_RESET"; pause; return; fi
    printf '  %s%d result(s)%s\n\n' "$C_DIM" "${#hits[@]}" "$C_RESET"
    for i in "${hits[@]:0:40}"; do n=$((n + 1)); printf '  %s[%s%3d%s]%s %-5s %-44s %s%s%s\n' "$C_DIM" "$C_YELLOW" "$n" "$C_DIM" "$C_RESET" "${R_CAT[$i]}${R_NUM[$i]}" "${R_DESC[$i]}" "$C_DIM" "${CAT_NAME[${R_CAT[$i]}]}" "$C_RESET"; done
    hints "# run" "Enter cancel"
    ask "Run"
    if [[ "$REPLY" =~ ^[0-9]+$ ]] && [ "$REPLY" -ge 1 ] && [ "$REPLY" -le ${#hits[@]} ]; then run_index "${hits[$((REPLY - 1))]}"; after_cmd; fi
}

show_help() {
    mini_header "Main  >  Help"
    section "Navigation"
    kv "A..G, K, S, W" "Open a category"
    kv "A7  or  a 7" "Run command 7 of category A directly, from any menu"
    kv "/  or  /dns" "Search all commands, flows and software"
    kv "any word" "Typing a word that is not a menu key searches for it"
    kv "R" "Repeat the last command"
    kv "S (after a command)" "Save that command's full output to a .txt file"
    kv "H / L" "Session history / today's log"
    kv "B  or  Enter" "Back"
    kv "Q" "Quit with session summary"
    kv "Ctrl+C" "Exit immediately from anywhere"
    section "Command line"
    kv "./99SAK.sh flow dns" "Run a fix flow in its own window"
    kv "./99SAK.sh run A7,G3" "Run commands by code, then exit"
    kv "./99SAK.sh run G6 --save" "Same, and save each output to a .txt file"
    kv "./99SAK.sh report" "Write the HTML system report"
    kv "./99SAK.sh download brave" "Install one program by id"
    kv "./99SAK.sh status" "Exit 0 when online"
    kv "./99SAK.sh list | selftest" "List commands / run the self test"
    pause
}

show_history() {
    mini_header "Main  >  History"; echo
    if [ ${#HISTORY[@]} -eq 0 ]; then printf '  %s(no commands run this session)%s\n' "$C_DIM" "$C_RESET"; else printf '  %s\n' "${HISTORY[@]}"; fi
    pause
}

show_log() { mini_header "Main  >  Log"; tail -n 40 "$LOG_FILE" 2>/dev/null | sed 's/^/  /'; printf '\n  %s%s%s\n' "$C_DIM" "$LOG_FILE" "$C_RESET"; pause; }

session_summary() {
    local dur=$(( $(date +%s) - SESSION_START ))
    clear; echo; divider
    printf '  %sSession complete%s\n' "$C_CYAN" "$C_RESET"; divider
    kv "Session ID" "$SESSION_ID"; kv "Duration" "$((dur / 60))m $((dur % 60))s"; kv "Actions" "$ACTIONS"; kv "Errors" "$ERRORS"; kv "Log" "$LOG_FILE"
    [ ${#ACHIEVEMENTS[@]} -gt 0 ] && kv "Achievements" "$(IFS=,; echo "${ACHIEVEMENTS[*]}")"
    divider; echo
    log INFO "Session ended actions:$ACTIONS errors:$ERRORS duration:${dur}s"
}

main_menu() {
    local k choice idx
    while true; do
        show_header
        for k in "${CAT_ORDER[@]}"; do
            printf '  %s[%s%3s%s]%s %-22s %s%-38s%s %s[%s]%s\n' "$C_DIM" "$C_YELLOW" "$k" "$C_DIM" "$C_RESET" "${CAT_NAME[$k]}" "$C_TEXT" "${CAT_HINT[$k]}" "$C_RESET" "$C_CYAN" "$( [ "$k" = W ] && echo guided || printf '%2d' "${CAT_COUNT[$k]:-0}")" "$C_RESET"
        done
        echo
        option L "Logs";  option H "Command history"; option / "Search"; option "?" "Help and shortcuts"
        option R "Repeat: ${LAST_CODE:-none}"; printf '  %s[%s  Q%s]%s Quit\n' "$C_DIM" "$C_RED" "$C_DIM" "$C_RESET"
        echo; divider
        printf '  %sSalah Eddine Medkour  |  salaheddinemedkour.me  |  github.com/salahmed-ctrlz/99SAK-PowershellSwissArmyKnife%s\n' "$C_DIM" "$C_RESET"
        printf '  %s%d commands  |  %s  |  session %s  |  Ctrl+C exits%s\n\n' "$C_DIM" "${#R_CAT[@]}" "${PKG:-no package manager}" "$SESSION_ID" "$C_RESET"
        ask "Choice"; choice=$REPLY
        case "${choice^^}" in
            A|B|C|D|E|F|G|K|S|W) category_menu "${choice^^}"; continue ;;
            L) show_log; continue ;;
            H) show_history; continue ;;
            "?") show_help; continue ;;
            Q) session_summary; return ;;
            R) if [ -n "$LAST_CODE" ]; then idx=$(find_code "$LAST_CODE"); while true; do run_index "$idx"; after_cmd; [ "$AFTER" = R ] || break; done; fi; continue ;;
            "") continue ;;
            /*) search_mode "${choice:1}"; continue ;;
        esac
        if idx=$(find_code "$choice"); then
            while true; do run_index "$idx"; after_cmd; [ "$AFTER" = R ] || break; done
            continue
        fi
        if easter_egg "$choice"; then pause; continue; fi
        if [ ${#choice} -ge 3 ]; then search_mode "$choice"; continue; fi
        invalid_choice
    done
}

# =============================================================================
# SELF-TEST AND CLI
# =============================================================================

selftest() {
    local fail=0 i fn
    printf '\n %s99SAK v%s self-test (bash %s)%s\n' "$C_CYAN" "$VERSION" "$BASH_VERSION" "$C_RESET"; divider
    for i in "${!R_FN[@]}"; do
        fn=${R_FN[$i]%% *}
        if ! declare -F "$fn" >/dev/null; then status FAIL "${R_CAT[$i]}${R_NUM[$i]}: handler $fn missing"; fail=$((fail + 1)); fi
    done
    [ $fail -eq 0 ] && status OK "Command registry: ${#R_CAT[@]} commands, all handlers defined"
    local f id n bad=0
    for f in "${FLOWS[@]}"; do
        id=${f%%|*}; n=$(flow_steps "$id" | grep -c '|')
        if [ "$n" -eq 0 ]; then status FAIL "Flow $id has no steps"; bad=1; fi
        while IFS='|' read -r _ cmd; do bash -n <(printf '%s\n' "$cmd") 2>/dev/null || { status FAIL "Flow $id step does not parse: $cmd"; bad=1; }; done < <(flow_steps "$id")
    done
    [ $bad -eq 0 ] && status OK "Fix flows: ${#FLOWS[@]} flows, every step parses" || fail=$((fail + 1))
    bad=0
    local e u
    for e in "${SOFTWARE[@]}"; do
        [ "$(awk -F'|' '{print NF}' <<< "$e")" -eq 12 ] || { status FAIL "Software entry malformed: ${e%%|*}"; bad=1; }
        for u in "$(sw_field "$e" 8)" "$(sw_field "$e" 9)" "$(sw_field "$e" 11)"; do [ -z "$u" ] || [[ "$u" == https://* ]] || { status FAIL "Non-HTTPS URL in ${e%%|*}"; bad=1; }; done
    done
    [ $bad -eq 0 ] && status OK "Software catalog: ${#SOFTWARE[@]} programs, well-formed, HTTPS only" || fail=$((fail + 1))
    [ -r "$ROOT_DIR/data/bad_ports.json" ] && status OK "Data file: bad_ports.json" || status WARN "data/bad_ports.json missing (port check degraded)"
    log DEBUG "Self-test" && status OK "Log write: $LOG_FILE" || { status FAIL "Cannot write log"; fail=$((fail + 1)); }
    easter_egg xyzzy >/dev/null && status OK "Easter egg dispatcher" || { status FAIL "Easter egg dispatcher"; fail=$((fail + 1)); }
    divider
    if [ $fail -eq 0 ]; then printf '  %sPASS - all checks passed.%s\n' "$C_GREEN" "$C_RESET"; return 0; fi
    printf '  %sFAIL - %d check(s) failed.%s\n' "$C_RED" "$fail" "$C_RESET"; return 1
}

list_commands() {
    local k i
    for k in "${CAT_ORDER[@]}"; do
        [ "$k" = W ] && continue
        printf '\n%s  %s\n' "$k" "${CAT_NAME[$k]}"
        for i in "${!R_CAT[@]}"; do [ "${R_CAT[$i]}" = "$k" ] && printf '  %-5s %s\n' "$k${R_NUM[$i]}" "${R_DESC[$i]}"; done
    done
}

ensure_root() {
    [ "$EUID" -eq 0 ] && return
    echo "  Root rights are required. Requesting elevation..."
    if have sudo; then exec sudo -E bash "$SELF" "$@"
    elif have pkexec; then exec pkexec env DISPLAY="${DISPLAY:-}" XAUTHORITY="${XAUTHORITY:-}" bash "$SELF" "$@"
    else echo "  Neither sudo nor pkexec is available. Run as root."; exit 1; fi
}

trap 'echo; printf "  %sExiting.%s\n" "$C_DIM" "$C_RESET"; tput cnorm 2>/dev/null; exit 130' INT
trap 'rm -f "$LAST_OUTPUT"' EXIT

register_all

case "${1:-}" in
    selftest) selftest; exit $? ;;
    list)     list_commands; exit 0 ;;
    help|-h|--help) sed -n '2,22p' "$SELF" | sed 's/^#  \{0,1\}//'; exit 0 ;;
    status)   IFS='|' read -r st lat reason <<< "$(net_state force)"; echo "  $st ${lat}ms $reason"; [ "$st" = Online ]; exit $? ;;
esac

ensure_root "$@"
log INFO "Session started ($OS_NAME, $PKG)"

case "${1:-}" in
    "") main_menu ;;
    flow)
        if [ -z "${2:-}" ]; then printf '%s\n' "${FLOWS[@]}" | awk -F'|' '{printf "  %-10s %s\n", $1, $2}'; exit 0; fi
        flow_launch "$2" ;;
    __flowrun) flow_run_here "$2"; exit $? ;;
    run)
        rc=0; save=0
        case " $* " in *" --save "*|*" -save "*|*" -Save "*) save=1 ;; esac
        for code in ${2//,/ }; do
            if idx=$(find_code "$code"); then
                printf '%s== %s  %s%s\n' "$C_CYAN" "$code" "${R_DESC[$idx]}" "$C_RESET"
                run_captured "$idx" || rc=1
                if [ $save -eq 1 ] && f=$(save_output "$idx"); then echo "  Output saved: $f"; fi
            else echo "  Unknown command code: $code"; rc=2; fi
        done
        exit $rc ;;
    report)   f=$(html_report); echo "  Report: $f" ;;
    download)
        for e in "${SOFTWARE[@]}"; do [ "${e%%|*}" = "${2:-}" ] && { sw_batch "$e"; exit $?; }; done
        printf '%s\n' "${SOFTWARE[@]}" | awk -F'|' '{printf "  %-14s %s\n", $1, $2}'; exit 2 ;;
    *) echo "  Unknown command '$1'. Use: list, flow <id>, run <codes>, report, download <id>, status, selftest"; exit 2 ;;
esac
