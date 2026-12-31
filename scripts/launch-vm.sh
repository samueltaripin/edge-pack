#!/usr/bin/env bash
# Launch an Ubuntu 26.04 KVM guest containing this repository and open a shell in it.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: scripts/launch-vm.sh [options]

  --cpus N          vCPUs for the VM (default: 4)
  --memory MB       RAM in MiB (default: 8192)
  --disk SIZE       Disk size, used at creation (default: 80G)
  --no-desktop      Skip ubuntu-desktop-minimal (faster, but not a supported Edge Pack target)
  --spoof-cpu SKU   Report a supported CPU model to the guest, e.g. 358H (testing only)
  --sync            Copy the repository into the VM again (overwrites matching files)
  --reset           Roll the VM back to its clean post-provisioning state and re-copy the repository
  --recreate        Delete the VM disk and provision from scratch
  --stop            Shut down the VM
  -h, --help        Show this help

Environment: EDGEPACK_VM_DIR (default ~/.local/share/edgepack-vm), EDGEPACK_VM_SSH_PORT (default 2222)
EOF
}

log()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

ORIG_ARGS=("$@")
CPUS=4 MEMORY=8192 DISK_SIZE=80G DESKTOP=1 SPOOF_SKU="" SYNC=0 RESET=0 RECREATE=0 STOP=0

while (($#)); do
    case $1 in
        --cpus)       CPUS=${2:?--cpus needs a value}; shift ;;
        --memory)     MEMORY=${2:?--memory needs a value}; shift ;;
        --disk)       DISK_SIZE=${2:?--disk needs a value}; shift ;;
        --spoof-cpu)  SPOOF_SKU=${2:?--spoof-cpu needs a value}; shift ;;
        --no-desktop) DESKTOP=0 ;;
        --sync)       SYNC=1 ;;
        --reset)      RESET=1 SYNC=1 ;;
        --recreate)   RECREATE=1 ;;
        --stop)       STOP=1 ;;
        -h|--help)    usage; exit 0 ;;
        *)            usage >&2; die "Unknown option: $1" ;;
    esac
    shift
done

[[ $CPUS =~ ^[0-9]+$ && $MEMORY =~ ^[0-9]+$ ]] || die "--cpus and --memory must be integers"
[[ $DISK_SIZE =~ ^[0-9]+[GT]$ ]] || die "--disk must look like 80G"
[[ -z $SPOOF_SKU || $SPOOF_SKU =~ ^[0-9]{3}H?$ ]] || die "--spoof-cpu must be a SKU such as 358H or 350"
[[ $(uname -m) == x86_64 ]] || die "An x86_64 host is required"
((EUID != 0)) || die "Run as a regular user; sudo is requested only when needed"

REPO_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
VM_DIR=${EDGEPACK_VM_DIR:-$HOME/.local/share/edgepack-vm}
SSH_PORT=${EDGEPACK_VM_SSH_PORT:-2222}
IMAGE_NAME=ubuntu-26.04-server-cloudimg-amd64.img
IMAGE_URL=https://cloud-images.ubuntu.com/releases/resolute/release
BASE_IMAGE=$VM_DIR/$IMAGE_NAME
DISK=$VM_DIR/disk.qcow2
SEED=$VM_DIR/seed.img
KEY=$VM_DIR/id_ed25519
PIDFILE=$VM_DIR/qemu.pid

SSH_OPTS=(-i "$KEY" -p "$SSH_PORT" -o "UserKnownHostsFile=$VM_DIR/known_hosts"
          -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes -o ConnectTimeout=5
          -o ServerAliveInterval=30 -o LogLevel=ERROR)

guest() { ssh "${SSH_OPTS[@]}" ubuntu@127.0.0.1 "$@"; }

vm_running() {
    [[ -f $PIDFILE ]] && grep -qaF "$DISK" "/proc/$(<"$PIDFILE")/cmdline" 2>/dev/null
}

stop_vm() {
    vm_running || return 0
    log "Shutting down the VM"
    guest sudo poweroff 2>/dev/null || true
    for _ in {1..60}; do
        vm_running || return 0
        sleep 2
    done
    kill "$(<"$PIDFILE")"
    while vm_running; do sleep 1; done
}

if ((STOP)); then
    stop_vm
    exit 0
fi

install_host_packages() {
    local missing=() entry
    for entry in qemu-system-x86_64:qemu-system-x86 qemu-img:qemu-utils \
                 cloud-localds:cloud-image-utils ssh:openssh-client ssh-keygen:openssh-client \
                 curl:curl openssl:openssl; do
        command -v "${entry%%:*}" >/dev/null || missing+=("${entry#*:}")
    done
    ((${#missing[@]})) || return 0
    command -v apt-get >/dev/null || die "Install these packages manually: ${missing[*]}"
    log "Installing host packages: ${missing[*]}"
    sudo apt-get update || warn "apt-get update reported errors; trying the install anyway"
    sudo apt-get install -y "${missing[@]}" ||
        die "Package install failed. If this Ubuntu release is end-of-life, point apt at old-releases.ubuntu.com"
}

ensure_kvm_access() {
    [[ -e /dev/kvm ]] || die "/dev/kvm is missing; enable virtualization in the BIOS (or nested virtualization)"
    [[ -r /dev/kvm && -w /dev/kvm ]] && return 0
    [[ -z ${EDGEPACK_KVM_REEXEC:-} ]] || die "Still no access to /dev/kvm; check its permissions"
    log "Adding $USER to the kvm group"
    sudo usermod -aG kvm "$USER"
    export EDGEPACK_KVM_REEXEC=1
    exec sg kvm -c "$(printf '%q ' "$REPO_DIR/scripts/launch-vm.sh" "${ORIG_ARGS[@]}")"
}

download_image() {
    [[ -f $BASE_IMAGE ]] && return 0
    log "Downloading the Ubuntu 26.04 cloud image"
    curl -fL --retry 3 -C - -o "$BASE_IMAGE.part" "$IMAGE_URL/$IMAGE_NAME"
    local expected
    expected=$(curl -fsSL --retry 3 "$IMAGE_URL/SHA256SUMS" |
               awk -v f="$IMAGE_NAME" '$2 == f || $2 == "*" f {print $1}')
    [[ -n $expected ]] || die "No published checksum found for $IMAGE_NAME"
    if ! echo "$expected  $BASE_IMAGE.part" | sha256sum -c --status; then
        rm -f "$BASE_IMAGE.part"
        die "Checksum mismatch; partial download removed, please run again"
    fi
    mv "$BASE_IMAGE.part" "$BASE_IMAGE"
}

# QEMU user networking exposes the host's loopback as 10.0.2.2.
guest_proxy() { sed -E 's#(//|@)(localhost|127\.0\.0\.1)([:/]|$)#\110.0.2.2\3#' <<<"$1"; }

create_seed() {
    local password hash packages="linux-generic, python3, python3-venv, python3-pip, git, curl"
    local http_p https_p no_p
    ((DESKTOP)) && packages+=", ubuntu-desktop-minimal"
    [[ -f $KEY ]] || ssh-keygen -q -t ed25519 -N '' -f "$KEY"
    password=$(openssl rand -base64 12)
    hash=$(openssl passwd -6 -stdin <<<"$password")
    printf '%s\n' "$password" >"$VM_DIR/password"

    cat >"$VM_DIR/user-data" <<EOF
#cloud-config
hostname: edgepack-vm
users:
  - name: ubuntu
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    lock_passwd: false
    hashed_passwd: '$hash'
    ssh_authorized_keys:
      - $(<"$KEY.pub")
package_update: true
package_upgrade: true
packages: [$packages]
EOF

    http_p=${http_proxy:-${HTTP_PROXY:-}}
    https_p=${https_proxy:-${HTTPS_PROXY:-}}
    no_p=${no_proxy:-${NO_PROXY:-}}
    if [[ -n $http_p$https_p ]]; then
        http_p=$(guest_proxy "$http_p")
        https_p=$(guest_proxy "$https_p")
        {
            echo "apt:"
            [[ -z $http_p ]] || echo "  http_proxy: '$http_p'"
            [[ -z $https_p ]] || echo "  https_proxy: '$https_p'"
            echo "write_files:"
            echo "  - path: /etc/environment"
            echo "    append: true"
            echo "    content: |"
            [[ -z $http_p ]] || printf '      http_proxy="%s"\n      HTTP_PROXY="%s"\n' "$http_p" "$http_p"
            [[ -z $https_p ]] || printf '      https_proxy="%s"\n      HTTPS_PROXY="%s"\n' "$https_p" "$https_p"
            [[ -z $no_p ]] || printf '      no_proxy="%s"\n' "$no_p"
        } >>"$VM_DIR/user-data"
    fi

    printf 'instance-id: edgepack-%s\nlocal-hostname: edgepack-vm\n' "$(date +%s)" >"$VM_DIR/meta-data"
    cloud-localds "$SEED" "$VM_DIR/user-data" "$VM_DIR/meta-data"
}

start_vm() {
    local cpu=host model_file=$VM_DIR/cpu_model
    if [[ -n $SPOOF_SKU ]]; then
        echo "Intel(R) Core(TM) Ultra $SPOOF_SKU" >"$model_file"
    fi
    if [[ -f $model_file ]]; then
        cpu+=",model-id=$(<"$model_file")"
        warn "Guest CPU model is spoofed as '$(<"$model_file")'; results are not a hardware validation"
    fi
    if (exec 3<>"/dev/tcp/127.0.0.1/$SSH_PORT") 2>/dev/null; then
        die "Port $SSH_PORT is in use; set EDGEPACK_VM_SSH_PORT"
    fi
    log "Starting the VM (console log: $VM_DIR/console.log)"
    qemu-system-x86_64 \
        -name edgepack-vm -machine q35,accel=kvm -cpu "$cpu" -smp "$CPUS" -m "$MEMORY" \
        -drive "file=$DISK,if=virtio,format=qcow2" \
        -drive "file=$SEED,if=virtio,format=raw,readonly=on" \
        -nic "user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22" \
        -device virtio-rng-pci \
        -display none -serial "file:$VM_DIR/console.log" \
        -daemonize -pidfile "$PIDFILE"
}

wait_for_ssh() {
    log "Waiting for SSH"
    for _ in {1..120}; do
        guest true 2>/dev/null && return 0
        vm_running || die "The VM exited; see $VM_DIR/console.log"
        sleep 5
    done
    die "Timed out waiting for SSH; see $VM_DIR/console.log"
}

provision() {
    local rc packages="linux-generic python3-venv python3-pip git curl"
    ((DESKTOP)) && packages+=" ubuntu-desktop-minimal"

    log "Installing guest packages (the first run downloads several GB)"
    while true; do
        rc=0
        guest 'sudo cloud-init status --wait' || rc=$?
        ((rc == 255)) || break
        sleep 10
        wait_for_ssh
    done
    # Exit code 2 means finished with recoverable warnings.
    ((rc == 0 || rc == 2)) || die "cloud-init failed; inspect /var/log/cloud-init-output.log in the VM"
    guest "dpkg -s $packages >/dev/null" || die "Some guest packages are missing; see /var/log/cloud-init-output.log"

    log "Rebooting into the updated kernel"
    local boot_id
    boot_id=$(guest cat /proc/sys/kernel/random/boot_id)
    guest sudo systemctl reboot || true
    for _ in {1..60}; do
        sleep 5
        [[ $(guest cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo "$boot_id") != "$boot_id" ]] && break
    done
    wait_for_ssh

    local kernel
    kernel=$(guest uname -r)
    [[ $kernel == *-generic ]] && dpkg --compare-versions "${kernel%%-*}" ge 7.0 ||
        die "Guest kernel $kernel does not meet Edge Pack's requirement (Ubuntu 7.0+ generic)"
    echo "Guest kernel: $kernel"
}

copy_repo() {
    log "Copying $REPO_DIR to the VM"
    tar -C "$REPO_DIR" -czf - . | guest 'mkdir -p ~/edge-pack && tar -xzf - -C ~/edge-pack'
    log "Installing installer Python dependencies"
    guest 'set -a; . /etc/environment; set +a
           python3 -m venv ~/.venv-edgepack &&
           ~/.venv-edgepack/bin/pip install -q -r ~/edge-pack/edgepack-installer/requirements.txt'
}

install_host_packages
ensure_kvm_access
umask 077
mkdir -p "$VM_DIR"

if ((RECREATE)); then
    stop_vm
    rm -f "$DISK" "$SEED" "$VM_DIR/known_hosts" "$VM_DIR/provisioned" "$VM_DIR/cpu_model"
fi

host_model=$(grep -m1 'model name' /proc/cpuinfo || true)
if [[ -z $SPOOF_SKU && ! -f $VM_DIR/cpu_model && ! $host_model =~ Core.*(3[0-9]{2}H?) ]]; then
    warn "Host CPU is not a supported Edge Pack SKU; the installer will reject this VM (see --spoof-cpu)"
fi

if [[ ! -f $DISK ]]; then
    download_image
    rm -f "$VM_DIR/provisioned" "$VM_DIR/known_hosts"
    create_seed
    qemu-img create -q -f qcow2 -F qcow2 -b "$BASE_IMAGE" "$DISK" "$DISK_SIZE"
fi

if ((RESET && !RECREATE)); then
    [[ -f $VM_DIR/provisioned ]] || die "No clean snapshot yet; run without --reset first"
    stop_vm
    log "Restoring the clean snapshot"
    qemu-img snapshot -a clean "$DISK" || die "Restore failed; use --recreate"
fi

if vm_running; then
    [[ -z $SPOOF_SKU ]] || warn "VM already running; run --stop first to apply --spoof-cpu"
else
    start_vm
fi
wait_for_ssh

if [[ ! -f $VM_DIR/provisioned ]]; then
    provision
    copy_repo
    log "Saving the clean snapshot used by --reset"
    stop_vm
    qemu-img snapshot -c clean "$DISK"
    touch "$VM_DIR/provisioned"
    start_vm
    wait_for_ssh
elif ((SYNC)); then
    copy_repo
fi

cat >"$VM_DIR/ssh_config" <<EOF
Host edgepack-vm
    HostName 127.0.0.1
    Port $SSH_PORT
    User ubuntu
    IdentityFile "$KEY"
    IdentitiesOnly yes
    UserKnownHostsFile "$VM_DIR/known_hosts"
    StrictHostKeyChecking accept-new
    ServerAliveInterval 30
    LogLevel ERROR
EOF

log "VM ready. Console password for 'ubuntu' is in $VM_DIR/password"
echo "Type 'exit' to leave; the VM keeps running. Stop it with: scripts/launch-vm.sh --stop"
[[ -t 0 ]] || exit 0
exec ssh -t "${SSH_OPTS[@]}" ubuntu@127.0.0.1 'cd ~/edge-pack && exec bash -l'
