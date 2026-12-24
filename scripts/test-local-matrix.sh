#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# shellcheck source=brand.env
source "${SCRIPT_DIR}/brand.env"

REBUILD_IMAGE=0
TARGETS=()

usage() {
    cat << 'EOF'
Usage: ./scripts/test-local-matrix.sh [OPTIONS] [TARGET...]

Run build + headless KWin Wayland runtime verification locally.

Targets:
  all        Run both 'host' and 'universal' [default]
  host       Build locally on host and verify with OpenGL E2E
  universal  Build one universal tarball in debian:trixie (Qt 6.8) and verify
             that exact un-recompiled tarball under OpenGL across:
               - debian:trixie (KWin 6.3.6 / Qt 6.8) + GPU-less parity
               - opensuse/leap:16.1 (KWin 6.6.4 / Qt 6.11)
               - ubuntu:26.04 (KWin 6.6.7 / Qt 6.10)
               - local host (KWin 6.8.x / Qt 6.12)

Options:
  --rebuild    Force rebuilding cached Podman CI images
  -h, --help   Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --rebuild)
            REBUILD_IMAGE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Error: Unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
        *)
            TARGETS+=("$1")
            shift
            ;;
    esac
done

if [[ ${#TARGETS[@]} -eq 0 ]]; then
    TARGETS=("all")
fi

EXPANDED_TARGETS=()
for t in "${TARGETS[@]}"; do
    if [[ "${t}" == "all" ]]; then
        EXPANDED_TARGETS+=("host" "universal")
    else
        EXPANDED_TARGETS+=("${t}")
    fi
done

run_host() {
    echo "========================================"
    echo "Running local host build + OpenGL E2E..."
    echo "========================================"
    (
        cd "${ROOT_DIR}"
        bash ./scripts/build.sh --with-tests
        bash ./scripts/verify-package.sh --require-runtime --require-opengl "${ARCHIVE_BASENAME}.tar.gz"
    )
}

write_containerfile() {
    local distro="$1"
    local out_file="$2"

    case "${distro}" in
        debian13)
            cat > "${out_file}" << 'EOF'
FROM docker.io/library/debian:trixie
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates bash tar gzip coreutils findutils g++ binutils \
      kwin-wayland kwin-common dbus-x11 libcap2-bin qdbus-qt6 \
      libgl1-mesa-dri libegl-mesa0 libgbm1 \
      qt6-base-dev qt6-base-dev-tools qt6-declarative-dev qt6-declarative-dev-tools qt6-wayland \
      qml6-module-qtquick qml6-module-qtquick-layouts qml6-module-qtquick-window \
      qml6-module-qtquick-effects qml6-module-qt5compat-graphicaleffects \
      qml6-module-org-kde-kirigami qml6-module-org-kde-ksvg libplasma6 \
      libkf6coreaddons-dev libkf6config-dev libkf6globalaccel-dev \
      libkf6i18n-dev libkf6kcmutils-dev libkf6configwidgets-dev && \
    rm -rf /var/lib/apt/lists/*
EOF
            ;;
        leap16)
            cat > "${out_file}" << 'EOF'
FROM registry.opensuse.org/opensuse/leap:16.1
RUN zypper --non-interactive refresh && \
    zypper --non-interactive install -y \
      ca-certificates bash tar gzip coreutils findutils rpm cpio gcc-c++ binutils \
      kwin6 dbus-1 dbus-1-daemon libcap-progs Mesa-dri Mesa-libEGL1 qt6-tools-qdbus \
      qt6-base-devel qt6-core-devel qt6-gui-devel qt6-widgets-devel qt6-dbus-devel \
      qt6-declarative-devel qt6-qml-devel qt6-quick-devel qt6-wayland \
      qt6-declarative-imports qt6-qt5compat-imports kf6-kirigami-imports \
      libplasma6-components kf6-ksvg-imports \
      kf6-kcoreaddons-devel kf6-kcmutils-devel && \
    zypper --non-interactive clean -a
EOF
            ;;
        ubuntu2604)
            cat > "${out_file}" << 'EOF'
FROM docker.io/library/ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates bash tar gzip coreutils findutils g++ binutils \
      kwin-wayland kwin-common dbus-x11 libcap2-bin qdbus-qt6 \
      libgl1-mesa-dri libegl-mesa0 libgbm1 \
      qt6-base-dev qt6-base-dev-tools qt6-declarative-dev qt6-declarative-dev-tools qt6-wayland \
      qml6-module-qtquick qml6-module-qtquick-layouts qml6-module-qtquick-window \
      qml6-module-qtquick-effects qml6-module-qt5compat-graphicaleffects \
      qml6-module-org-kde-kirigami qml6-module-org-kde-ksvg libplasma7 \
      libkf6coreaddons-dev libkf6kcmutils-dev && \
    rm -rf /var/lib/apt/lists/*
EOF
            ;;
        *)
            echo "Error: Unsupported container distro '${distro}'." >&2
            return 1
            ;;
    esac
}

ensure_podman_image() {
    local distro="$1"
    local image_tag="localhost/plasmaplus-ci:${distro}"
    local tmp_ctx=""
    tmp_ctx="$(mktemp -d)"

    local containerfile="${tmp_ctx}/Containerfile"
    write_containerfile "${distro}" "${containerfile}"

    local spec_hash=""
    spec_hash="$(sha256sum "${containerfile}" | awk '{print $1}')"
    printf '\nLABEL plasmaplus.ci.hash="%s"\n' "${spec_hash}" >> "${containerfile}"

    local existing_hash=""
    existing_hash="$(podman image inspect --format '{{ index .Config.Labels "plasmaplus.ci.hash" }}' "${image_tag}" 2>/dev/null || true)"

    if [[ "${REBUILD_IMAGE}" -eq 1 || "${existing_hash}" != "${spec_hash}" ]]; then
        echo "Building cached Podman CI image ${image_tag}..."
        local -a build_args=(-t "${image_tag}" -f "${containerfile}")
        if [[ "${REBUILD_IMAGE}" -eq 1 ]]; then
            build_args+=(--no-cache)
        fi
        podman build "${build_args[@]}" "${tmp_ctx}"
    else
        echo "Reusing cached Podman CI image ${image_tag} (${spec_hash:0:12})."
    fi

    rm -rf "${tmp_ctx:?}"
}

verify_tarball_in_podman() {
    local distro="$1"
    local dist_dir="$2"
    local extra_flag="${3:-}"
    local image_tag="localhost/plasmaplus-ci:${distro}"

    ensure_podman_image "${distro}"

    local -a podman_args=(
        --rm
        --security-opt label=disable
        -v "${ROOT_DIR}:/src:ro"
        -v "${dist_dir}:/dist:ro"
        -e "ARCHIVE_FILE=${ARCHIVE_BASENAME}.tar.gz"
        -e "EXTRA_FLAG=${extra_flag}"
    )
    if [[ "${extra_flag}" == "--require-opengl" && -d /dev/dri ]]; then
        podman_args+=(--device /dev/dri)
    fi

    podman run "${podman_args[@]}" "${image_tag}" bash -c '
        set -euo pipefail
        if command -v setcap >/dev/null 2>&1 && [[ -x /usr/bin/kwin_wayland ]]; then
            setcap -r /usr/bin/kwin_wayland 2>/dev/null || true
        fi
        if [[ -n "${EXTRA_FLAG}" ]]; then
            bash /src/scripts/verify-package.sh --require-runtime "${EXTRA_FLAG}" "/dist/${ARCHIVE_FILE}"
        else
            bash /src/scripts/verify-package.sh --require-runtime "/dist/${ARCHIVE_FILE}"
        fi
    '
}

run_universal() {
    if ! command -v podman >/dev/null 2>&1; then
        echo "Error: podman is required to run universal matrix verification." >&2
        exit 1
    fi

    ensure_podman_image "debian13"

    local tmp_dist=""
    tmp_dist="$(mktemp -d)"
    trap 'if [[ -n "${tmp_dist:-}" && -d "${tmp_dist}" ]]; then rm -rf "${tmp_dist:?}"; fi' RETURN

    echo "========================================"
    echo "Step 1: Building SINGLE universal tarball in debian:trixie (Qt 6.8)..."
    echo "========================================"
    local -a build_podman_args=(
        --rm
        --security-opt label=disable
        -v "${ROOT_DIR}:/src:ro"
        -v "${tmp_dist}:/dist"
        -e "ARCHIVE_FILE=${ARCHIVE_BASENAME}.tar.gz"
    )
    if [[ -d /dev/dri ]]; then
        build_podman_args+=(--device /dev/dri)
    fi

    podman run "${build_podman_args[@]}" localhost/plasmaplus-ci:debian13 bash -c '
        set -euo pipefail
        if command -v setcap >/dev/null 2>&1 && [[ -x /usr/bin/kwin_wayland ]]; then
            setcap -r /usr/bin/kwin_wayland 2>/dev/null || true
        fi
        mkdir -p /tmp/work
        cp -a /src/. /tmp/work/
        cd /tmp/work
        rm -rf target *.tar.gz *.tar.gz.sha256
        bash ./scripts/build.sh --with-tests
        cp -f "${ARCHIVE_FILE}" "${ARCHIVE_FILE}.sha256" /dist/
        bash ./scripts/verify-package.sh --require-runtime --require-opengl "${ARCHIVE_FILE}"
    '

    echo "=== Step 2: GPU-less CI parity check in debian:trixie ==="
    verify_tarball_in_podman "debian13" "${tmp_dist}" ""

    echo "=== Step 3: Verifying universal tarball (un-recompiled) in opensuse/leap:16.1 (KWin 6.6.4) ==="
    verify_tarball_in_podman "leap16" "${tmp_dist}" "--require-opengl"

    echo "=== Step 4: Verifying universal tarball (un-recompiled) in ubuntu:26.04 (KWin 6.6.7) ==="
    verify_tarball_in_podman "ubuntu2604" "${tmp_dist}" "--require-opengl"

    echo "=== Step 5: Verifying universal tarball (un-recompiled) on local host ==="
    bash "${ROOT_DIR}/scripts/verify-package.sh" --require-runtime --require-opengl "${tmp_dist}/${ARCHIVE_BASENAME}.tar.gz"
}

for target in "${EXPANDED_TARGETS[@]}"; do
    case "${target}" in
        host)
            run_host
            ;;
        universal)
            run_universal
            ;;
        *)
            echo "Error: Unknown target '${target}'." >&2
            usage >&2
            exit 1
            ;;
    esac
done

echo "[SUCCESS] Local matrix verification completed for: ${EXPANDED_TARGETS[*]}"
