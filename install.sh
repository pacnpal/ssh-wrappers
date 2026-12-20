#!/bin/sh
# install.sh — install ssh-wrappers shell functions into the user's shell rc file.
#
# Usage:
#   sh install.sh                       # install all wrappers (default)
#   sh install.sh sshp sshk             # install only the named wrappers
#   sh install.sh --force               # install anyway, even if a managed
#                                       # block already exists or definitions
#                                       # would shadow your own
#   sh install.sh --uninstall           # remove the managed block
#   sh install.sh --list                # print available wrappers and exit
#
#   curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh
#   curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- sshp sshk
#   curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- --force sshp
#   curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- --uninstall
#
# Override the target rc file:
#   SSH_WRAPPERS_RC=~/.zprofile sh install.sh

set -eu

BEGIN_MARKER='# >>> ssh-wrappers >>>'
END_MARKER='# <<< ssh-wrappers <<<'

ALL_WRAPPERS="sshp sshi ssha sshcp sshq sshk sshm ssht sshc sshv sshh"

# Print a single function definition. Any change here is the source of truth.
emit_fn() {
    case "$1" in
        sshp) cat <<'EOF'
# sshp — force password authentication (disable pubkey for one connection)
sshp() {
    ssh -o PubkeyAuthentication=no "$@"
}
EOF
            ;;
        sshi) cat <<'EOF'
# sshi — use only explicitly configured identities (IdentitiesOnly=yes)
sshi() {
    ssh -o IdentitiesOnly=yes "$@"
}
EOF
            ;;
        sshq) cat <<'EOF'
# sshq — quiet/quick: skip host key prompts and don't pollute known_hosts.
# Use for ephemeral hosts (cloud VMs, CI runners, lab gear). NOT for prod —
# this disables a real protection against man-in-the-middle attacks.
sshq() {
    ssh -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o LogLevel=ERROR \
        "$@"
}
EOF
            ;;
        sshk) cat <<'EOF'
# sshk — keepalive: send a probe every 30s, drop after 4 missed probes.
# Stops "client_loop: send disconnect: Broken pipe" on idle sessions.
sshk() {
    ssh -o ServerAliveInterval=30 \
        -o ServerAliveCountMax=4 \
        -o TCPKeepAlive=yes \
        "$@"
}
EOF
            ;;
        sshm) cat <<'EOF'
# sshm — multiplex: first connection opens a master, subsequent connections
# to the same host:port:user reuse it for ~instant attach. Master persists
# 10 minutes after the last client exits.
sshm() {
    ssh -o ControlMaster=auto \
        -o ControlPath="$HOME/.ssh/cm-%r@%h:%p" \
        -o ControlPersist=10m \
        "$@"
}
EOF
            ;;
        ssht) cat <<'EOF'
# ssht — force a pseudo-terminal. Needed for interactive remote commands
# like sudo, htop, vim when run as `ssh host <cmd>`.
ssht() {
    ssh -t "$@"
}
EOF
            ;;
        ssha) cat <<'EOF'
# ssha — forward your local ssh-agent to the remote host so commands
# there (e.g. `git push`) can use your local keys without copying them.
# Only do this on hosts you trust — agent forwarding lets root on the
# remote impersonate you to anywhere your keys can reach.
ssha() {
    ssh -A "$@"
}
EOF
            ;;
        sshcp) cat <<'EOF'
# sshcp — push a key with ssh-copy-id but skip pubkey auth so the
# agent's loaded keys don't burn through MaxAuthTries before the
# password prompt. The whole reason you're running ssh-copy-id is that
# you don't have a key on the remote yet — offering ones it won't
# accept just wastes attempts.
sshcp() {
    ssh-copy-id -o PubkeyAuthentication=no "$@"
}
EOF
            ;;
        sshc) cat <<'EOF'
# sshc — enable compression. Worth it on slow / high-latency links and
# for transferring lots of text (logs, stdout from remote builds).
# Wasteful on fast LANs and for already-compressed data.
sshc() {
    ssh -C "$@"
}
EOF
            ;;
        sshv) cat <<'EOF'
# sshv — verbose debug (-vvv). Use when ssh isn't connecting and you
# need to see auth method offers, key matching, kex/cipher negotiation.
sshv() {
    ssh -vvv "$@"
}
EOF
            ;;
        sshh) cat <<'EOF'
# sshh — show what ssh-wrappers are installed, what each does, and an
# example. `sshh <name>` for one wrapper, `sshh` for everything.
sshh() {
    _sshh_data='sshp|auth|force password auth (disable pubkey)|sshp user@host
sshi|auth|use only explicit identities (IdentitiesOnly=yes)|sshi -i ~/.ssh/work_ed25519 user@host
ssha|auth|forward your local ssh-agent (-A) — trusted hosts only|ssha bastion
sshcp|auth|ssh-copy-id without pubkey auth (skip MaxAuthTries burn)|sshcp user@host
sshq|trust|quick — skip host key checks (ephemeral hosts)|sshq ec2-user@10.0.0.42
sshk|conn|keepalive — do not drop on idle|sshk prod-host
sshm|conn|multiplex — instant subsequent reconnects|sshm work-bastion
ssht|i/o|force a TTY (sudo, htop, vim over ssh)|ssht user@host sudo systemctl restart x
sshc|i/o|compression (-C) for slow links and text streams|sshc host '\''tail -f build.log'\''
sshv|debug|verbose (-vvv) — see auth attempts and KEX|sshv user@host
sshh|meta|this help (run `sshh <name>` for detail)|sshh sshp'

    _sshh_b= _sshh_a= _sshh_g= _sshh_m= _sshh_r=
    if [ -t 1 ] && command -v tput >/dev/null 2>&1 && [ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]; then
        _sshh_b=$(tput bold) _sshh_a=$(tput setaf 4) _sshh_g=$(tput setaf 2)
        _sshh_m=$(tput setaf 8) _sshh_r=$(tput sgr0)
    fi

    # Detail mode: sshh <name> [<name>...]
    if [ "$#" -gt 0 ]; then
        for _q in "$@"; do
            _line=$(printf '%s\n' "$_sshh_data" | awk -F '|' -v n="$_q" '$1==n {print; exit}')
            if [ -z "$_line" ]; then
                printf 'sshh: not a wrapper: %s (try: sshh)\n' "$_q" >&2
                continue
            fi
            _name=$(printf '%s' "$_line" | awk -F '|' '{print $1}')
            _cat=$(printf '%s' "$_line" | awk -F '|' '{print $2}')
            _desc=$(printf '%s' "$_line" | awk -F '|' '{print $3}')
            _ex=$(printf '%s' "$_line" | awk -F '|' '{print $4}')
            _status="${_sshh_m}not installed${_sshh_r}"
            if command -v "$_name" >/dev/null 2>&1; then
                _status="${_sshh_g}installed${_sshh_r}"
            fi
            printf '%s%s%s  %s[%s]%s  %s\n' \
                "$_sshh_b$_sshh_a" "$_name" "$_sshh_r" \
                "$_sshh_m" "$_cat" "$_sshh_r" "$_desc"
            printf '  status:   %s\n' "$_status"
            printf '  example:  %s%s%s\n' "$_sshh_m" "$_ex" "$_sshh_r"
            printf '  docs:     https://pacnpal.github.io/ssh-wrappers/docs/%s.md\n\n' "$_name"
        done
        unset _q _line _name _cat _desc _ex _status
        unset _sshh_data _sshh_b _sshh_a _sshh_g _sshh_m _sshh_r
        return
    fi

    # Overview mode
    printf '%sssh-wrappers%s  %ssmall POSIX shell wrappers around %sssh%s%s\n' \
        "$_sshh_b$_sshh_a" "$_sshh_r" \
        "$_sshh_m" "$_sshh_r$_sshh_m" "$_sshh_r" "$_sshh_m$_sshh_r"
    printf '%shttps://pacnpal.github.io/ssh-wrappers/%s\n\n' "$_sshh_m" "$_sshh_r"

    _yes=0; _no=0
    while IFS='|' read -r _w _cat _desc _ex; do
        [ -z "$_w" ] && continue
        if command -v "$_w" >/dev/null 2>&1; then
            _yes=$((_yes + 1))
            _mark="${_sshh_g}✓${_sshh_r}"
        else
            _no=$((_no + 1))
            _mark="${_sshh_m}·${_sshh_r}"
        fi
        printf '  %s  %s%-5s%s  %s%-8s%s  %s\n' \
            "$_mark" \
            "$_sshh_b" "$_w" "$_sshh_r" \
            "$_sshh_m" "[$_cat]" "$_sshh_r" \
            "$_desc"
    done <<EOSSHH
$_sshh_data
EOSSHH

    printf '\n  %s%d installed · %d not installed%s\n' "$_sshh_m" "$_yes" "$_no" "$_sshh_r"
    printf '\n%sDetail:%s     %ssshh <name>%s         e.g. %ssshh sshp%s\n' \
        "$_sshh_b" "$_sshh_r" "$_sshh_a" "$_sshh_r" "$_sshh_a" "$_sshh_r"
    if [ "$_no" -gt 0 ]; then
        printf '%sInstall more:%s curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- --force\n' \
            "$_sshh_b" "$_sshh_r"
    fi
    printf '%sUninstall:%s    curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- --uninstall\n' \
        "$_sshh_b" "$_sshh_r"

    unset _w _cat _desc _ex _yes _no _mark
    unset _sshh_data _sshh_b _sshh_a _sshh_g _sshh_m _sshh_r
}
EOF
            ;;
        *)
            printf 'ssh-wrappers: unknown wrapper: %s\n' "$1" >&2
            return 1
            ;;
    esac
}

# --- args ---
MODE=install
FORCE=${SSH_WRAPPERS_FORCE:-0}
SELECTED=
for arg in "$@"; do
    case "$arg" in
        --force|-f) FORCE=1 ;;
        --uninstall|-u) MODE=uninstall ;;
        --list|-l) MODE=list ;;
        --help|-h) MODE=help ;;
        --) ;;
        --*)
            printf 'ssh-wrappers: unknown flag: %s\n' "$arg" >&2
            exit 2
            ;;
        ssh*)
            # validate against the allowlist
            ok=0
            for w in $ALL_WRAPPERS; do
                if [ "$arg" = "$w" ]; then ok=1; break; fi
            done
            if [ "$ok" -ne 1 ]; then
                printf 'ssh-wrappers: not a wrapper name: %s (try --list)\n' "$arg" >&2
                exit 2
            fi
            SELECTED="${SELECTED}${arg} "
            ;;
        *)
            printf 'ssh-wrappers: unrecognized argument: %s\n' "$arg" >&2
            exit 2
            ;;
    esac
done

if [ "$MODE" = help ]; then
    sed -n '2,21p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'
    exit 0
fi

if [ "$MODE" = list ]; then
    printf 'Available wrappers (default install: all):\n'
    for w in $ALL_WRAPPERS; do
        printf '  %s\n' "$w"
    done
    exit 0
fi

# Default to "install everything" when no positional names are given.
[ -z "$SELECTED" ] && SELECTED="$ALL_WRAPPERS"

detect_rc() {
    if [ -n "${SSH_WRAPPERS_RC:-}" ]; then
        printf '%s\n' "$SSH_WRAPPERS_RC"
        return
    fi

    shell_name=$(basename "${SHELL:-/bin/sh}")
    case "$shell_name" in
        zsh)
            printf '%s\n' "${ZDOTDIR:-$HOME}/.zshrc"
            ;;
        bash)
            # macOS bash users typically use .bash_profile; Linux uses .bashrc.
            if [ "$(uname -s)" = "Darwin" ] && [ -f "$HOME/.bash_profile" ]; then
                printf '%s\n' "$HOME/.bash_profile"
            else
                printf '%s\n' "$HOME/.bashrc"
            fi
            ;;
        ksh)
            printf '%s\n' "$HOME/.kshrc"
            ;;
        fish)
            printf 'unsupported:fish\n'
            ;;
        *)
            printf '%s\n' "$HOME/.profile"
            ;;
    esac
}

RC_FILE=$(detect_rc)

case "$RC_FILE" in
    unsupported:fish)
        cat >&2 <<'EOF'
ssh-wrappers: fish shell is not supported by this installer.
Fish uses a different function syntax. Add what you need to ~/.config/fish/config.fish:

    function sshp ; ssh -o PubkeyAuthentication=no $argv ; end
    function sshi ; ssh -o IdentitiesOnly=yes $argv ; end
    function ssha ; ssh -A $argv ; end
    function sshcp ; ssh-copy-id -o PubkeyAuthentication=no $argv ; end
    function sshq ; ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR $argv ; end
    function sshk ; ssh -o ServerAliveInterval=30 -o ServerAliveCountMax=4 -o TCPKeepAlive=yes $argv ; end
    function sshm ; ssh -o ControlMaster=auto -o ControlPath=$HOME/.ssh/cm-%r@%h:%p -o ControlPersist=10m $argv ; end
    function ssht ; ssh -t $argv ; end
    function sshc ; ssh -C $argv ; end
    function sshv ; ssh -vvv $argv ; end
    # sshh — overview / help; for fish, see https://pacnpal.github.io/ssh-wrappers/
EOF
        exit 1
        ;;
esac

# Build the managed block from SELECTED.
build_block() {
    printf '%s\n' "$BEGIN_MARKER"
    printf '# https://github.com/pacnpal/ssh-wrappers\n'
    for w in $SELECTED; do
        printf '\n'
        emit_fn "$w"
    done
    printf '%s\n' "$END_MARKER"
}

# Return the unique managed block's line range, empty if absent. The range
# includes the one blank line install writes above the block, so removing
# and re-adding the block doesn't leave a blank line behind each time.
managed_range() {
    awk -v b="$BEGIN_MARKER" -v e="$END_MARKER" '
        {t = $0; sub(/\r$/, "", t); gsub(/^[ \t]+|[ \t]+$/, "", t)}
        # A marker changed by CRLF or stray spaces is malformed, not absent.
        (t == b || t == e) && $0 != t {bad=1}
        $0 == b {if (first || last) bad=1; first=NR; gap=blank}
        $0 == e {if (!first || last) bad=1; last=NR}
        {blank = ($0 == "")}
        END {
            if (bad || (first && !last)) exit 2
            if (first) print first - gap, last
        }
    ' < "$1"
}

# Stage the entire replacement beside the original, so the final move is local.
rewrite_block() (
    file=$RC_FILE
    if [ -L "$file" ]; then
        printf 'ssh-wrappers: refusing to replace symlink %s; select its target explicitly with SSH_WRAPPERS_RC.\n' "$file" >&2
        exit 1
    fi
    first=${range% *}
    last=${range#* }
    tmpdir=$(mktemp -d "$(dirname -- "$file")/.ssh-wrappers.XXXXXX") || exit 1
    trap 'rm -rf "$tmpdir"' EXIT
    trap 'exit 1' HUP INT TERM
    tmp=$tmpdir/rc
    cp -p -- "$file" "$tmp" || exit 1
    # cp -p copies a read-only mode too; open the stage for writing, then
    # put the read-only bit back once it is rebuilt.
    chmod u+w -- "$tmp" || exit 1
    {
        # BSD/macOS head rejects -n 0, so skip it when the block starts the file.
        if [ "$first" -gt 1 ]; then head -n "$((first - 1))" < "$file"; fi &&
        tail -n "+$((last + 1))" < "$file" &&
        if [ "$MODE" = install ]; then
            printf '\n' && build_block
        fi
    } > "$tmp" || exit 1
    if [ ! -w "$file" ]; then chmod u-w -- "$tmp" || exit 1; fi
    mv -- "$tmp" "$file" || exit 1
)

range=
if [ -e "$RC_FILE" ] || [ -L "$RC_FILE" ]; then
    if [ ! -f "$RC_FILE" ] || [ ! -r "$RC_FILE" ]; then
        printf 'ssh-wrappers: not a readable regular file: %s\n' "$RC_FILE" >&2
        exit 1
    fi
    if ! range=$(managed_range "$RC_FILE"); then
        printf 'ssh-wrappers: could not read one well-formed managed block in %s; left unchanged.\n' "$RC_FILE" >&2
        exit 1
    fi
fi

if [ "$MODE" = uninstall ]; then
    if [ -n "$range" ]; then
        rewrite_block || exit 1
        printf 'ssh-wrappers: removed managed block from %s\n' "$RC_FILE"
    else
        printf 'ssh-wrappers: no managed block found in %s — nothing to remove.\n' "$RC_FILE"
    fi
    exit 0
fi

if [ -n "$range" ] && [ "$FORCE" != 1 ]; then
    printf 'ssh-wrappers: already installed in %s — nothing to do.\n' "$RC_FILE"
    printf 'ssh-wrappers: use --uninstall first, or --force to replace with a different selection.\n' >&2
    exit 0
fi
if [ -n "$range" ]; then
    printf 'ssh-wrappers: --force set; replacing existing managed block in %s\n' "$RC_FILE" >&2
else
    if [ ! -e "$RC_FILE" ]; then
        printf 'ssh-wrappers: creating %s\n' "$RC_FILE"
        : > "$RC_FILE"
    fi
fi
# Detect existing wrapper definitions outside our managed block,
# only for the wrappers we are about to install.
defined_in_rc() {
    name=$1
    pattern="^[[:space:]]*(alias[[:space:]]+${name}=|${name}[[:space:]]*\(\)[[:space:]]*\{|function[[:space:]]+${name}([[:space:]]|\(|\{))"
    if [ -n "$range" ]; then
        awk -v first="${range% *}" -v last="${range#* }" 'NR < first || NR > last' < "$RC_FILE" |
            grep -Eq "$pattern"
    else
        grep -Eq "$pattern" < "$RC_FILE"
    fi
}

CONFLICTS=
for w in $SELECTED; do
    if defined_in_rc "$w"; then CONFLICTS="${CONFLICTS}${w} "; fi
done

if [ -n "$CONFLICTS" ] && [ "$FORCE" != 1 ]; then
    cat >&2 <<EOF
ssh-wrappers: aborting — already defined in $RC_FILE: ${CONFLICTS}
The installer will not silently shadow your existing definitions.

Choose one:
  • Remove the existing definitions from $RC_FILE, then re-run.
  • Install only the wrappers you don't already have, e.g.
        sh install.sh $(for w in $ALL_WRAPPERS; do
            already=0
            for c in $CONFLICTS; do [ "$w" = "$c" ] && already=1; done
            [ "$already" -eq 0 ] && printf '%s ' "$w"
        done)
  • Re-run with --force to install anyway (the new block is appended at the
    end of the file and will take precedence in zsh/bash since later
    definitions win).

  curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- --force

To remove a previously installed managed block:
  curl -fsSL https://pacnpal.github.io/ssh-wrappers/install.sh | sh -s -- --uninstall
EOF
    exit 1
fi

# Warn (but don't abort) if there's an executable on PATH with the same name.
warn_path() {
    name=$1
    if command -v "$name" >/dev/null 2>&1; then
        existing=$(command -v "$name")
        case "$existing" in
            "$name"|*function*) ;;
            *)
                printf 'ssh-wrappers: note — %s already exists at %s; the shell function will take precedence in interactive shells.\n' \
                    "$name" "$existing" >&2
                ;;
        esac
    fi
}
for w in $SELECTED; do warn_path "$w"; done

if [ -n "$CONFLICTS" ]; then
    printf 'ssh-wrappers: --force set; appending despite existing definitions: %s\n' "$CONFLICTS" >&2
fi

if [ -n "$range" ]; then
    rewrite_block || exit 1
else
    # Append a clean blank line + the block.
    {
        printf '\n'
        build_block
    } >> "$RC_FILE"
fi

# Comma-join SELECTED for the user-facing message.
joined=$(printf '%s' "$SELECTED" | tr -s ' ' | sed 's/ $//' | sed 's/ /, /g')
printf 'ssh-wrappers: installed %s into %s\n' "$joined" "$RC_FILE"
printf 'ssh-wrappers: reload your shell or run:  . %s\n' "$RC_FILE"
