#!/usr/bin/env bash
# Set up and reach Claude Code or GitHub Copilot CLI inside the VM created by scripts/launch-vm.sh.
set -euo pipefail

VM_DIR=${EDGEPACK_VM_DIR:-$HOME/.local/share/edgepack-vm}
SSH_CONFIG=$VM_DIR/ssh_config

usage() {
    cat <<'EOF'
Usage: vm-agent.sh <command>          AGENT is 'claude' or 'copilot'

  up [launch-vm options]        Create or start the VM, adding --spoof-cpu if this CPU is unsupported
  status                        Report whether the VM is reachable
  prepare AGENT [--use-token]   Install the agent in the VM
                                --use-token forwards CLAUDE_CODE_OAUTH_TOKEN or COPILOT_GITHUB_TOKEN
  handoff AGENT SESSION_ID      Copy a local session into the VM and print how to resume it
  connect AGENT [SESSION_ID]    Open the agent in the VM, optionally resuming a handed-off session
  exec 'COMMAND'                Run a shell command in the VM
EOF
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

guest() { ssh -F "$SSH_CONFIG" edgepack-vm "$@"; }

require_vm() {
    [[ -f $SSH_CONFIG ]] && guest true 2>/dev/null || die "VM not reachable; run 'vm-agent.sh up' first"
}

check_agent() {
    [[ $1 == claude || $1 == copilot ]] || die "Agent must be 'claude' or 'copilot'"
}

check_id() {
    [[ $1 =~ ^[0-9a-fA-F-]{36}$ ]] || die "Invalid session ID"
}

up() {
    local repo=${EDGEPACK_REPO:-$PWD} arg rc=0 sku=358H spoof=()
    local launch=$repo/scripts/launch-vm.sh
    [[ -f $launch ]] || die "Run from the edge-pack repository root, or set EDGEPACK_REPO"
    for arg in "$@"; do
        case $arg in --spoof-cpu|--stop|-h|--help) exec bash "$launch" "$@" ;; esac
    done

    # Same matching as the installer; exit code 3 means unsupported.
    PYTHONDONTWRITEBYTECODE=1 python3 -c 'import sys
sys.path.insert(0, sys.argv[1])
from edgepack_shared.processor import Processor
sys.exit(0 if Processor.load().detect_platform()[0] else 3)' "$repo/edgepack-installer" || rc=$?
    ((rc == 0 || rc == 3)) || die "Could not check CPU support"

    if ((rc == 3)); then
        if [[ -f $VM_DIR/cpu_model ]]; then
            sku=$(<"$VM_DIR/cpu_model")
            sku=${sku##* }
        else
            # A VM already running without the spoof must restart to get it.
            bash "$launch" --stop
        fi
        spoof=(--spoof-cpu "$sku")
        echo "Unsupported host CPU: the VM will report SKU $sku. This does not validate hardware."
    fi
    exec bash "$launch" "${spoof[@]}" "$@"
}

install_claude() {
    guest 'bash -s' <<'EOF'
set -euo pipefail
if ! command -v claude >/dev/null; then
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    curl -fsSL https://downloads.claude.ai/keys/claude-code.asc -o "$tmp"
    fingerprint=$(gpg --show-keys --with-colons "$tmp" | awk -F: '$1=="pub"{p=1} $1=="fpr"&&p{print $10; p=0}')
    [[ $fingerprint == 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE ]] || { echo "Unexpected signing key" >&2; exit 1; }
    sudo install -D -m 0644 "$tmp" /etc/apt/keyrings/claude-code.asc
    echo "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/latest latest main" |
        sudo tee /etc/apt/sources.list.d/claude-code.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y claude-code
fi
claude --version
EOF
}

install_copilot() {
    guest 'bash -s' <<'EOF'
set -euo pipefail
if ! command -v copilot >/dev/null; then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    cd "$tmp"
    url=https://github.com/github/copilot-cli/releases/latest/download
    curl -fsSLO "$url/copilot-linux-x64.tar.gz"
    curl -fsSLO "$url/SHA256SUMS.txt"
    grep ' copilot-linux-x64\.tar\.gz$' SHA256SUMS.txt | sha256sum -c -
    tar -xzf copilot-linux-x64.tar.gz
    sudo install -m 0755 copilot /usr/local/bin/copilot
fi
copilot --version
EOF
}

write_notes() {
    local file=.claude/CLAUDE.md
    [[ $1 == claude ]] || file=.copilot/copilot-instructions.md
    guest "mkdir -p ~/${file%/*} && { [ -f ~/$file ] || cat >~/$file; }" <<EOF
# Edge Pack test VM
- You are inside a disposable VM (edgepack-vm); the repository is at ~/edge-pack, whatever paths earlier history mentions.
- No GPU, NPU, IPU, TSN or vPro hardware is present; report those as untested.
- Use the edgepack-detect, -profiles, -plan and -install skills for Edge Pack tasks.
- For the TUI wizard: cd ~/edge-pack/edgepack-installer && sudo ~/.venv-edgepack/bin/python -m tui
- A reboot ends the session; the user reconnects and runs \`$1 --continue\`.
EOF
}

prepare() {
    local agent=$1 use_token=0 token_var=CLAUDE_CODE_OAUTH_TOKEN
    check_agent "$agent"
    [[ $agent == claude ]] || token_var=COPILOT_GITHUB_TOKEN
    case ${2:-} in
        --use-token) use_token=1 ;;
        "") ;;
        *) die "Unknown option: $2" ;;
    esac
    ((!use_token)) || [[ -n ${!token_var:-} ]] || die "$token_var is not set"

    "install_$agent"
    write_notes "$agent"
    if ((use_token)); then
        printf 'export %s=%q\n' "$token_var" "${!token_var}" |
            guest "umask 077; cat >~/.$agent-token"
    fi
    echo "Ready. Connect with: bash $(realpath "$0") connect $agent"
}

handoff() {
    local agent=$1 id=$2 source
    check_agent "$agent"
    check_id "$id"
    if [[ $agent == claude ]]; then
        source=$(find "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" -maxdepth 2 -name "$id.jsonl" -print -quit)
        [[ -n $source ]] || die "No Claude transcript found for session $id"
        guest "umask 077; mkdir -p ~/handoff && cat >~/handoff/$id.jsonl" <"$source"
    else
        source=${COPILOT_HOME:-$HOME/.copilot}/session-state
        [[ -d $source/$id ]] || die "No Copilot CLI session found for $id"
        tar -C "$source" --exclude='*.lock' -cf - "$id" |
            guest "umask 077; mkdir -p ~/.copilot/session-state && tar -xf - -C ~/.copilot/session-state"
    fi
    echo "Session copied. In a terminal on this machine, run:"
    echo "  bash $(realpath "$0") connect $agent $id"
}

connect() {
    local agent=$1 command=$1
    check_agent "$agent"
    if [[ -n ${2:-} ]]; then
        check_id "$2"
        if [[ $agent == claude ]]; then
            command+=" --resume \"\$HOME/handoff/$2.jsonl\""
        else
            command+=" --resume=$2"
        fi
    fi
    [[ -t 0 ]] || die "Run this in an interactive terminal"
    exec ssh -t -F "$SSH_CONFIG" edgepack-vm \
        "[ -f ~/.$agent-token ] && . ~/.$agent-token; cd ~/edge-pack && exec $command"
}

case ${1:-} in
    up)      shift; up "$@" ;;
    status)
        if [[ -f $SSH_CONFIG ]] && guest true 2>/dev/null; then echo running; else echo "not running"; fi ;;
    prepare) require_vm; prepare "${2:?agent required}" "${3:-}" ;;
    handoff) require_vm; handoff "${2:?agent required}" "${3:?session ID required}" ;;
    connect) require_vm; connect "${2:?agent required}" "${3:-}" ;;
    exec)    require_vm; guest "${2:?command required}" ;;
    -h|--help) usage ;;
    *) usage >&2; exit 1 ;;
esac
