export PATH="$HOME/.pi/agent/bin:$HOME/.local/bin:$HOME/bin:$HOME/.cargo/bin:$HOME/.bun/bin:/opt/homebrew/bin:$PATH"
if [ "${skip_pi:-0}" != 1 ] && ! command -v pi >/dev/null 2>&1; then
    for node_bin in "$HOME"/.nvm/versions/node/*/bin; do
        if [ -x "$node_bin/pi" ]; then PATH="$node_bin:$PATH"; fi
    done
fi
if [ -n "$proxy" ]; then
    export http_proxy="$proxy" https_proxy="$proxy" all_proxy="$proxy"
    export HTTP_PROXY="$proxy" HTTPS_PROXY="$proxy" ALL_PROXY="$proxy"
    export no_proxy=localhost,127.0.0.1,::1 NO_PROXY=localhost,127.0.0.1,::1 NODE_USE_ENV_PROXY=1
    export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.proxy GIT_CONFIG_VALUE_0="$proxy"
fi

update_dotfiles() {
    source_dir=$(chezmoi source-path) || return
    origin=$(git -C "$source_dir" remote get-url origin) || return
    case "$origin" in
        https://github.com/jwu/dotfiles|https://github.com/jwu/dotfiles.git|git@github.com:jwu/dotfiles|git@github.com:jwu/dotfiles.git|ssh://git@github.com/jwu/dotfiles.git) ;;
        *) echo 'chezmoi source does not track jwu/dotfiles' >&2; return 1 ;;
    esac
    [ "$(git -C "$source_dir" branch --show-current)" = main ] || { echo 'chezmoi source is not on main' >&2; return 1; }
    git -C "$source_dir" fetch https://github.com/jwu/dotfiles.git refs/heads/main:refs/remotes/origin/main || return
    git -C "$source_dir" merge --ff-only refs/remotes/origin/main || return
    chezmoi diff --include=files >/dev/null || return
    chezmoi status --include=files || return
    if [ "${files_only:-0}" = 1 ]; then set -- --exclude=scripts; fi
    chezmoi apply --keep-going --error-on-conflict --no-tty "$@"
    status=$?
    chezmoi status --include=files
    return "$status"
}

update_pi() {
    (cd "$HOME" && pi update --all --no-approve) || return
    pi --version
}

update_magpie() {
    "$magpie" update --proxy "$proxy" || return
    "$magpie" --version
}

update_herdr() (
    set -e
    manifest=$(curl -fsSL --retry 2 --max-time 20 https://releases.herdr.dev/core/latest.json)
    version=$(printf '%s' "$manifest" | tr -d '[:space:]' | sed -n 's/.*"version":"\([0-9][0-9.]*\)".*/\1/p')
    [ -n "$version" ]
    installed=$(herdr-core --version)
    if [ "$installed" = "hc $version" ]; then
        printf '%s is current\n' "$installed"
        exit 0
    fi
    installer=$(mktemp)
    trap 'rm -f "$installer"' EXIT
    curl -fsSL --retry 2 --max-time 30 https://releases.herdr.dev/core/install.sh -o "$installer"
    HC_VERSION="$version" HC_INSTALL_DIR="$(dirname "$(command -v herdr-core)")" sh "$installer"
    [ "$(herdr-core --version)" = "hc $version" ]
)

find_tailscale() {
    for candidate in /Applications/Tailscale.app/Contents/MacOS/Tailscale \
        /var/packages/Tailscale/target/bin/tailscale "$(command -v tailscale)"; do
        if [ -x "$candidate" ]; then printf '%s\n' "$candidate"; return; fi
    done
    if [ -r /etc/config/qpkg.conf ] && command -v getcfg >/dev/null; then
        package_dir=$(getcfg Tailscale Install_Path -f /etc/config/qpkg.conf)
        if [ -n "$package_dir" ] && [ -x "$package_dir/tailscale" ]; then
            printf '%s\n' "$package_dir/tailscale"
        fi
    fi
}

update_tailscale_macos() (
    set -e
    plist=/Applications/Tailscale.app/Contents/Info.plist
    if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist" 2>/dev/null)" != io.tailscale.ipn.macsys ]; then
        echo 'Tailscale: update this installation through its original distribution channel'
        exit 1
    fi
    installed=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
    releases=https://pkgs.tailscale.com/stable
    manifest=$(curl -fsSL --retry 2 --max-time 20 "$releases/?mode=json")
    version=$(printf '%s' "$manifest" | plutil -extract MacZipsVersion raw -o - -)
    printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
    if ! awk -v installed="$installed" -v latest="$version" 'BEGIN {
        split(installed, have, "."); split(latest, want, ".")
        for (i = 1; i <= 3; i++) {
            if (have[i]+0 != want[i]+0) exit !(have[i]+0 < want[i]+0)
        }
        exit 1
    }'; then
        echo "Tailscale $installed is current"
        exit 0
    fi
    temp=$(mktemp -d)
    trap 'rm -rf "$temp"' EXIT
    curl -fsSL --retry 2 --max-time 120 "$releases/Tailscale-$version-macos.pkg" -o "$temp/Tailscale.pkg"
    spctl --assess --type install "$temp/Tailscale.pkg"
    sudo -n /usr/sbin/installer -pkg "$temp/Tailscale.pkg" -target /
    [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" = "$version" ]
    echo "Tailscale $version"
)

update_tailscale() {
    if [ "$(uname -s)" = Darwin ]; then
        update_tailscale_macos
        return
    fi
    if command -v pacman >/dev/null && pacman -Q tailscale >/dev/null 2>&1; then
        echo 'Tailscale: update the Arch package with the next pacman -Syu'
        return 1
    fi
    if [ "$(id -u)" -eq 0 ]; then
        "$tailscale" update --yes || return
    elif [ -n "$proxy" ]; then
        sudo -n https_proxy="$proxy" http_proxy="$proxy" "$tailscale" update --yes || return
    else
        sudo -n "$tailscale" update --yes || return
    fi
    "$tailscale" version
}

run_step() {
    step=$1
    tool=$2
    if [ -z "$tool" ]; then
        result=ABSENT
    elif [ "$mode" = check ]; then
        printf '%s: %s\n' "$step" "$tool"
        result=READY
    else
        printf 'Updating %s\n' "$step"
        "update_$step"
        status=$?
        if [ "$status" -eq 0 ]; then result=OK; else result="FAILED ($status)"; fi
    fi
    printf 'FLEET_RESULT %s %s\n' "$step" "$result"
}

if [ "$tailscale_only" = 1 ]; then
    tailscale=$(find_tailscale)
    run_step tailscale "$tailscale"
    exit 0
fi

if ! curl -fsSL --max-time 15 -o /dev/null https://registry.npmjs.org/; then
    echo 'Could not reach npm through the SSH proxy' >&2
    exit 1
fi

magpie=$(command -v magpie || true)
if [ -z "$magpie" ] && [ -x /Applications/Magpie.app/Contents/MacOS/magpie ]; then
    magpie=/Applications/Magpie.app/Contents/MacOS/magpie
fi
run_step dotfiles "$(command -v chezmoi)"
if [ "${skip_pi:-0}" = 1 ]; then
    printf 'FLEET_RESULT pi SKIPPED\n'
else
    run_step pi "$(command -v pi)"
fi
run_step magpie "$magpie"
run_step herdr "$(command -v herdr-core)"
tailscale=$(find_tailscale)
run_step tailscale "$tailscale"
