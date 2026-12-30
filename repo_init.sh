#!/bin/bash
#
# repo_init.sh - interactively generate manifests/demo.xml
#
# Usage:
#   ./repo_init.sh                              # interactive selection
#   ./repo_init.sh evb7608 preempt ubuntu24     # pass args directly (board kernel-rt ubuntu), skip menus
#   ./repo_init.sh ... --init                   # after generation, run repo init
#                                               # directly with the local demo.xml
#
# Options:
#   board     : Purple Pi OH2 / EVB7608 / EVB7606
#   kernel rt : normal / preempt
#   ubuntu    : ubuntu22 / ubuntu24
#   --init    : initialize the workspace with the local demo.xml right away
#               (standalone-manifest mode, no commit/push needed)
#
# After the selection, manifests/demo.xml is generated.
# Please manually adjust the revision branch names of each <project>
# node according to the selected options.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST_DIR="${SCRIPT_DIR}/manifests"
OUT_XML="${MANIFEST_DIR}/demo.xml"

# Filter out the --init flag: it requests running repo init with the
# local demo.xml right after generation.
AUTO_INIT=0
filtered_args=()
for _a in "$@"; do
    if [[ "$_a" == "--init" ]]; then
        AUTO_INIT=1
    else
        filtered_args+=("$_a")
    fi
done
set -- "${filtered_args[@]}"

# Board options: each entry is "id|display name"
BOARDS=(
    "purple-pi-oh2|Purple Pi OH2"
    "evb7608|EVB7608"
    "evb7606|EVB7606"
)

# Kernel real-time options: each entry is "id|display name"
RT_KINDS=(
    "normal|normal (standard kernel)"
    "preempt|preempt (realtime preempt kernel)"
)

# Ubuntu version options: each entry is "id|display name"
UBUNTU_KINDS=(
    "ubuntu22|ubuntu22 (Ubuntu 22.04)"
    "ubuntu24|ubuntu24 (Ubuntu 24.04)"
)

# ---------------- Interactive menu ----------------

# run_local_init: run repo init directly with the local demo.xml
# (standalone-manifest mode: -u points at the xml file itself, no commit needed).
# The repo launcher downloads its own source from gerrit on first init, which
# is unreachable from this machine, so pre-seed .repo/repo with the local copy.
run_local_init() {
    cd "$SCRIPT_DIR" || exit 1
    [ ! -d sdk ] && mkdir -p sdk
    cd sdk
    #if [[ ! -f .repo/repo/main.py ]]; then
    #    echo "Pre-seeding repo tool into .repo/repo ..."
    #	echo "========== $(pwd) ========="
    #    mkdir -p .repo
    #    cp -a "${SCRIPT_DIR}/git-repo" .repo/repo
    #fi
    echo ""
    echo "Running: repo init --standalone-manifest -u file://${MANIFEST_DIR}/demo.xml"
    #"${SCRIPT_DIR}/git-repo/repo" init --standalone-manifest -u "file://${MANIFEST_DIR}/demo.xml"
    repo init --standalone-manifest -u "file://${MANIFEST_DIR}/demo.xml"
    echo ""
    echo "Done. The manifest is stored as .repo/manifests/default.xml."
    echo "Next: ${SCRIPT_DIR}/git-repo/repo sync -j4"
}

# menu_select <title> <default index> "id|display name"...
# Menu UI goes to stderr; selected index (0-based) is stored in global SELECTED
menu_select() {
    local title="$1" default_idx="$2"
    shift 2
    local -a items=("$@")
    local i choice

    while true; do
        {
            echo "========================================"
            echo "  ${title}"
            echo "========================================"
            for ((i = 0; i < ${#items[@]}; i++)); do
                local mark=" "
                [[ $i -eq $default_idx ]] && mark="*"
                printf "  [%d] %s %s\n" "$((i + 1))" "$mark" "${items[$i]#*|}"
            done
        } >&2
        read -r -p "Select [1-${#items[@]}] (default: $((default_idx + 1))): " choice || {
            echo "" >&2
            echo "Failed to read input (EOF), exiting." >&2
            exit 1
        }
        choice="${choice:-$((default_idx + 1))}"
        if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#items[@]})); then
            SELECTED=$((choice - 1))
            return 0
        fi
        echo "Invalid input, please select again." >&2
        echo "" >&2
    done
}

# ---------------- Parse args / interactive selection ----------------

board_idx=0
rt_idx=0
ubuntu_idx=0
SELECTED=0

if [[ $# -gt 0 ]]; then
    # Non-interactive mode: match id from args
    local_found=0
    for ((i = 0; i < ${#BOARDS[@]}; i++)); do
        [[ "${BOARDS[$i]%%|*}" == "$1" ]] && { board_idx=$i; local_found=1; }
    done
    if [[ $local_found -eq 0 ]]; then
        echo "Error: unknown board '$1', valid values: $(printf '%s ' "${BOARDS[@]%%|*}")" >&2
        exit 1
    fi
fi
if [[ $# -gt 1 ]]; then
    local_found=0
    for ((i = 0; i < ${#RT_KINDS[@]}; i++)); do
        [[ "${RT_KINDS[$i]%%|*}" == "$2" ]] && { rt_idx=$i; local_found=1; }
    done
    if [[ $local_found -eq 0 ]]; then
        echo "Error: unknown kernel rt '$2', valid values: $(printf '%s ' "${RT_KINDS[@]%%|*}")" >&2
        exit 1
    fi
fi
if [[ $# -gt 2 ]]; then
    local_found=0
    for ((i = 0; i < ${#UBUNTU_KINDS[@]}; i++)); do
        [[ "${UBUNTU_KINDS[$i]%%|*}" == "$3" ]] && { ubuntu_idx=$i; local_found=1; }
    done
    if [[ $local_found -eq 0 ]]; then
        echo "Error: unknown ubuntu version '$3', valid values: $(printf '%s ' "${UBUNTU_KINDS[@]%%|*}")" >&2
        exit 1
    fi
fi

if [[ $# -eq 0 ]]; then
    echo ""
    echo "RK3576 repo manifest generator (generates manifests/demo.xml)"
    echo ""
    menu_select "Select board" 0 "${BOARDS[@]}"
    board_idx=$SELECTED
    echo ""
    menu_select "Select kernel real-time type" 0 "${RT_KINDS[@]}"
    rt_idx=$SELECTED
    echo ""
    menu_select "Select Ubuntu version" 0 "${UBUNTU_KINDS[@]}"
    ubuntu_idx=$SELECTED
    echo ""
fi

BOARD_ID="${BOARDS[$board_idx]%%|*}"
BOARD_LABEL="${BOARDS[$board_idx]#*|}"
RT_ID="${RT_KINDS[$rt_idx]%%|*}"
RT_LABEL="${RT_KINDS[$rt_idx]#*|}"
UBUNTU_ID="${UBUNTU_KINDS[$ubuntu_idx]%%|*}"
UBUNTU_LABEL="${UBUNTU_KINDS[$ubuntu_idx]#*|}"
UBUNTU_VER="${UBUNTU_ID#ubuntu}"

# ---------------- Confirm ----------------

echo "========================================"
echo "  Selection:"
echo "    board     : ${BOARD_LABEL}"
echo "    kernel rt : ${RT_LABEL}"
echo "    ubuntu    : ${UBUNTU_LABEL}"
echo "========================================"
if [[ $# -eq 0 ]]; then
    read -r -p "Generate manifests/demo.xml ? [Y/n]: " confirm || true
    case "${confirm:-y}" in
        [Yy]*) ;;
        *) echo "Cancelled."; exit 0 ;;
    esac
fi

if [[ -e "$OUT_XML" ]]; then
    read -r -p "$OUT_XML already exists, overwrite? [y/N]: " overwrite || true
    case "${overwrite:-n}" in
        [Yy]*) ;;
        *) echo "Cancelled."; exit 0 ;;
    esac
fi

# ---------------- Derive branch placeholders ----------------

# Board-related branch placeholder (adjust to the real branch name)
BOARD_BRANCH="${BOARD_ID}"

# Kernel branch placeholder: rt type affects the kernel branch name
# (adjust to the real branch name)
if [[ "$RT_ID" == "preempt" ]]; then
    KERNEL_BRANCH="kernel-6.1.99-preempt-rk3576"
else
    KERNEL_BRANCH="kernel-6.1.99-rk3576"
fi

mkdir -p "$MANIFEST_DIR"

# ---------------- Generate demo.xml ----------------

cat > "$OUT_XML" <<EOF
<?xml version="1.0" encoding="UTF-8" ?>

<!--
  Generated by repo_init.sh at: $(date '+%Y-%m-%d %H:%M:%S')
  Selection:
      board     : ${BOARD_LABEL}
      kernel rt : ${RT_LABEL}
      ubuntu    : ${UBUNTU_LABEL}

  TODO: adjust the revision branch name of each <project> node below
        according to the selection above.
-->

<manifest>
    <!--
    remote: remote repository config
    name: remote name, used as origin when running git clone
    fetch: remote URL; the project URL is fetch + project name
    -->
    <!-- remote server -->
    <remote
        name="github"
	fetch="https://github.com/industio" />
    <remote
        name="rk3576-base"
	fetch="https://github.com/industio" />
    <remote
        name="uboot"
        fetch="https://github.com/industio" />
    <remote
        name="buildroot"
        fetch="https://github.com/industio" />
    <remote
        name="kernel"
        fetch="https://github.com/industio" />
    <remote
        name="rkbin"
        fetch="https://github.com/industio" />
    <remote
        name="libmali"
        fetch="https://github.com/industio" />
    <remote
        name="rknn-toolkit2"
        fetch="https://github.com/industio" />
    <remote
        name="rknpu2"
        fetch="https://github.com/industio" />
    <remote
        name="rkaiq"
        fetch="https://github.com/industio" />
    <remote
        name="ubuntu"
        fetch="https://github.com/industio" />
    <remote
        name="debian"
        fetch="https://github.com/industio" />

    <!--
    default: default config
    remote: default remote repository
    revision: default branch
    sync-j: number of parallel jobs during sync
    -->
    <default
        remote="github"
        revision="master"
        sync-j="1" />

    <!--
    project: single repository config
    name: project name; together with the remote's fetch it forms the repo URL (fetch + name)
    group: project group, optional
    path: local directory the project is checked out into
    remote: the remote repository to use
    revision: the branch to check out
    -->
    <!-- uboot -->
    <project
        name="uboot"
        path="u-boot"
        remote="uboot"
        revision="2017-09-rk3576" />
    <!-- TODO: board branch, adjust according to selection (${BOARD_ID}) -->
    <project
        name="rk3576-base"
	path="./"
        remote="rk3576-base"
        revision="${BOARD_BRANCH}" />
    <project
        name="buildroot"
	path="buildroot"
        remote="buildroot"
        revision="buildroot-2024-02-rk3576-${BOARD_BRANCH}" />
    <!-- TODO: kernel branch, adjust according to selection (rt: ${RT_ID}) -->
    <project
        name="kernel"
	path="kernel-6.1"
        remote="kernel"
        revision="${KERNEL_BRANCH}" />
    <project
        name="rkbin"
	path="rkbin"
        remote="rkbin"
        revision="rkbin-6.1-rk3576" />
    <project
        name="libmali"
	path="external/libmali"
        remote="libmali"
        revision="libmali-6.1-rk3576" />
    <project
	name="rknn-toolkit2"
        path="external/rknn-toolkit2"
        remote="rknn-toolkit2"
        revision="rknn-toolkit2-6.1-rk3576" />
    <project
        name="rknpu2"
        path="external/rknpu2"
        remote="rknpu2"
        revision="rknpu2-6.1-rk3576" />
    <project
        name="rkaiq"
        path="external/camera_engine_rkaiq"
	remote="rkaiq"
        revision="rkaiq-6.1-rk3576" />
    <!-- TODO: board/ubuntu branch, adjust according to selection (${BOARD_ID}, ${UBUNTU_ID}) -->
    <project
        name="ubuntu"
        path="ubuntu"
        remote="ubuntu"
        revision="ubuntu${UBUNTU_VER}-${BOARD_BRANCH}" />
    <!-- TODO: board branch, adjust according to selection (${BOARD_ID}) -->
    <project
        name="debian"
        path="debian"
        remote="debian"
        revision="debian12-${BOARD_BRANCH}" />
</manifest>
EOF

echo ""
echo "Generated: ${OUT_XML}"
echo "board: ${BOARD_ID}   kernel rt: ${RT_ID}   ubuntu: ${UBUNTU_ID}"
echo ""
echo "Edit the revision branch names in demo.xml, then initialize:"
echo ""
echo "  # pre-seed the repo tool (first 'repo init' would otherwise try to"
echo "  # download repo itself from gerrit.googlesource.com)"
echo "  mkdir -p .repo && cp -a ${SCRIPT_DIR}/git-repo .repo/repo"
echo ""
echo "  # option 1: standard flow (demo.xml must be committed & pushed to the"
echo "  # manifest repo on the server)"
echo "  ${SCRIPT_DIR}/git-repo/repo init -u https://github.com/industio/RK3576_Linux.git -m demo.xml"
echo ""
echo "  # option 2: offline static flow (no commit needed; -u points at demo.xml"
echo "  # itself, manifest is stored as .repo/manifests/default.xml)"
echo "  ${SCRIPT_DIR}/git-repo/repo init --standalone-manifest -u file://${MANIFEST_DIR}/demo.xml"
echo ""
echo "Then run:"
echo "  ${SCRIPT_DIR}/git-repo/repo sync -j4"
echo ""
echo "Tip: rerun with --init to have this script run 'repo init' directly"
echo "with the local demo.xml (option 2), no manual steps."

# ---------------- Auto init with the local demo.xml ----------------

if [[ $AUTO_INIT -eq 0 && $# -eq 0 ]]; then
    read -r -p "Run repo init with the local demo.xml now? [y/N]: " init_now || true
    case "${init_now:-n}" in
        [Yy]*) AUTO_INIT=1 ;;
    esac
fi
if [[ $AUTO_INIT -eq 1 ]]; then
    run_local_init
fi
