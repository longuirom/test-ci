#!/usr/bin/env bash

set -euo pipefail

KERNEL_ROOT="${KERNEL_ROOT:-$(pwd)}"
OUT_DIR="${OUT_DIR:-${KERNEL_ROOT}/out}"
BUILD_DIR="${BUILD_DIR:-${KERNEL_ROOT}/.lkm-build}"

mkdir -p "$OUT_DIR"

latest_release_asset() {
  local repo="$1"
  local index="${2:-1}"
  local tag
  local html

  tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' "${repo}/releases/latest")"
  tag="${tag##*/}"

  html="$(curl -fsSL "${repo}/releases/expanded_assets/${tag}")"

  printf '%s\n' "$html" |
    grep -oE 'href="[^"]+\.zip"' |
    cut -d'"' -f2 |
    grep '/releases/download/' |
    sort -u |
    sed -n "${index}p" || true
}

# Each LKM is built in its own subshell so variables, environment changes,
# temporary files, and build state do not leak into the other modules.
build_nomount() (
  set -euo pipefail

  local repo="https://github.com/maxsteeel/nomount"
  local work_dir="${BUILD_DIR}/nomount"
  local asset
  local src
  local name

  rm -rf "$work_dir"
  mkdir -p "$work_dir"
  cd "$work_dir"

  asset="$(latest_release_asset "$repo" 1)"
  if [[ -z "$asset" ]]; then
    echo "No ZIP asset found for NoMount!" >&2
    exit 1
  fi

  curl -fL --retry 3 \
    -o release.zip \
    "https://github.com${asset}"

  git clone --depth 1 "$repo" source
  src="$(realpath source/kernel/src)"

  make -C "$KERNEL_ROOT" \
    M="$src" \
    CONFIG_NOMOUNT=m \
    KCFLAGS="-Wno-unused-variable"

  unzip -q release.zip -d pkg
  mkdir -p pkg/lkm

  cp "$src/nomount.ko" pkg/lkm/nomount-4.14.ko

  if [[ -f pkg/bin/lkmloader-aarch64 && ! -e pkg/bin/lkmloader-arm64 ]]; then
    cp pkg/bin/lkmloader-aarch64 pkg/bin/lkmloader-arm64
  fi

  name="$(basename "$asset" .zip)_LongKernel"

  (
    cd pkg
    zip -qr "${OUT_DIR}/${name}.zip" .
  )
)

build_nomount_dev() (
  set -euo pipefail

  local repo="https://github.com/maxsteeel/nomount"
  local work_dir="${BUILD_DIR}/nomount"
  local asset
  local src
  local name

  rm -rf "$work_dir"
  mkdir -p "$work_dir"
  cd "$work_dir"

  asset="$(latest_release_asset "$repo" 1)"
  if [[ -z "$asset" ]]; then
    echo "No ZIP asset found for NoMount!" >&2
    exit 1
  fi

  curl -fL --retry 3 \
    -o release.zip \
    "https://github.com${asset}"

  git clone --depth 1 -b dev "$repo" source
  src="$(realpath source/kernel/src)"

  make -C "$KERNEL_ROOT" \
    M="$src" \
    CONFIG_NOMOUNT=m \
    KCFLAGS="-Wno-unused-variable"

  unzip -q release.zip -d pkg
  mkdir -p pkg/lkm

  cp "$src/nomount.ko" pkg/lkm/nomount-4.14.ko

  if [[ -f pkg/bin/lkmloader-aarch64 && ! -e pkg/bin/lkmloader-arm64 ]]; then
    cp pkg/bin/lkmloader-aarch64 pkg/bin/lkmloader-arm64
  fi

  name="$(basename "$asset" .zip)_LongKernel"

  (
    cd pkg
    zip -qr "${OUT_DIR}/${name}_dev.zip" .
  )
)

build_nomount_suite() (
  set -euo pipefail

  local repo="https://github.com/Bouteillepleine/NoMount-Suite"
  local work_dir="${BUILD_DIR}/nomount-suite"
  local tag
  local asset
  local src
  local name

  rm -rf "$work_dir"
  mkdir -p "$work_dir"
  cd "$work_dir"

  tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' "${repo}/releases/latest")"
  tag="${tag##*/}"
  asset="$(latest_release_asset "$repo" 2)"

  if [[ -z "$asset" ]]; then
    echo "No ZIP asset found for NoMount Suite!" >&2
    exit 1
  fi

  curl -fL --retry 3 \
    -o release.zip \
    "https://github.com${asset}"

  curl -fL --retry 3 \
    -o source.zip \
    "${repo}/archive/refs/tags/${tag}.zip"

  unzip -q source.zip -d source
  src="$(realpath source/*/lkm)"

  make -C "$KERNEL_ROOT" \
    M="$src" \
    CONFIG_NOMOUNT=m \
    KCFLAGS="-Wno-unused-variable"

  unzip -q release.zip -d pkg
  mkdir -p pkg/lkm

  cp "$src/nomount.ko" pkg/lkm/nomount.ko

  name="$(basename "$asset" .zip)_LongKernel"

  (
    cd pkg
    zip -qr "${OUT_DIR}/${name}.zip" .
  )
)

build_sukisu_nova() (
  set -euo pipefail

  local work_dir="${BUILD_DIR}/sukisu-nova"
  local src
  local anykernel_dir
  local latest_tag
  local name

  rm -rf "$work_dir"
  mkdir -p "$work_dir"
  cd "$work_dir"

  git clone --depth 1 -b lkm https://github.com/longuirom/AnyKernel3
  git clone --depth 1 -b builtin-new https://github.com/longuirom/SukiSU-Nova

  src="$(realpath SukiSU-Nova/kernel)"
  anykernel_dir="$(realpath AnyKernel3)"

  latest_tag="$(
    git ls-remote --tags --sort=-v:refname \
      https://github.com/longuirom/SukiSU-Nova |
      grep -v '\^{}' |
      sed -n '1p' |
      sed 's|.*refs/tags/||'
  )"
  name="Sukisu-Nova-LKM-${latest_tag}"

  (
    cd "$KERNEL_ROOT"
    scripts/config -e KSU_TAMPER_SYSCALL_TABLE
    scripts/config -d KSU_DISABLE_32BIT_HOOKS
    scripts/config -d KSU_SUSFS

    make security/selinux/
    make \
      M="$src" \
      CONFIG_KSU=m \
      KBUILD_MODPOST_WARN=1 \
      2> >(grep -v 'undefined!' >&2)
  )

  mkdir -p "$anykernel_dir/modules/system/lib/modules"
  cp -f "$src/kernelsu.ko" "$anykernel_dir/modules/system/lib/modules"

  rm -rf "$anykernel_dir/.git"
  (
    cd "$anykernel_dir"
    zip -qr "${OUT_DIR}/${name}.zip" .
  )
)

build_ksu_fork() (
  set -euo pipefail

  local work_dir="${BUILD_DIR}/ksu-fork"
  local src
  local anykernel_dir
  local latest_tag
  local name

  rm -rf "$work_dir"
  mkdir -p "$work_dir"
  cd "$work_dir"

  git clone --depth 1 -b lkm https://github.com/longuirom/AnyKernel3
  git clone --depth 1 https://github.com/RexxSU/KernelSU RexxSU

  src="$(realpath RexxSU/kernel)"
  anykernel_dir="$(realpath AnyKernel3)"

  latest_tag="$(
    git ls-remote --tags --sort=-v:refname \
      https://github.com/RexxSU/KernelSU |
      grep -v '\^{}' |
      sed -n '1p' |
      sed 's|.*refs/tags/||'
  )"
  name="ksuFork-LKM-${latest_tag}"

  (
    cd "$KERNEL_ROOT"
    scripts/config -e KSU_TAMPER_SYSCALL_TABLE
    scripts/config -d KSU_DISABLE_32BIT_HOOKS
    scripts/config -d KSU_SUSFS
  )

  sed -i.bak \
    -e '21d' \
    -e '24s/.*/static uint8_t gp_package_bitmap[gp_alloc_size];/' \
    -e '127s/ = nullptr;/;/' \
    "$src/downstream/ksu_fgetpriority.h"

  sed -i \
    -e 's/sizeof(bitmap_buf)/sizeof(gp_package_bitmap)/' \
    -e '/bitmap prepared at/s|%u / %u|%u / %zu|' \
    "$src/downstream/ksu_fgetpriority.h"

  sed -i '/pr_info("Initialized on/d' "$src/ksu.c"

  sed -i '\|#include <generated/compile\.h>|d' "$src/kernel_includes.h"

  sed -i '/#ifndef CONFIG_KALLSYMS_ALL/,/#endif \/\/ MODULE/{/^#define LSM_USES_BRANCH_LINK$/d;}' "$src/ksu.c"

  (
    cd "$KERNEL_ROOT"
    make security/selinux/
    make \
      M="$src" \
      CONFIG_KSU=m \
      KBUILD_MODPOST_WARN=1 \
      2> >(grep -v 'undefined!' >&2)
  )

  mkdir -p "$anykernel_dir/modules/system/lib/modules"
  cp -f "$src/kernelsu.ko" "$anykernel_dir/modules/system/lib/modules"

  rm -rf "$anykernel_dir/.git"
  (
    cd "$anykernel_dir"
    zip -qr "${OUT_DIR}/${name}.zip" .
  )
)

build_ksun3() (
  set -euo pipefail

  local work_dir="${BUILD_DIR}/ksunv3"
  local src
  local anykernel_dir
  local latest_tag
  local name

  rm -rf "$work_dir"
  mkdir -p "$work_dir"
  cd "$work_dir"

  git clone --depth 1 -b lkm https://github.com/longuirom/AnyKernel3
  git clone --depth 1 https://github.com/longuirom/KernelSU-Next -b legacy KernelSUN3

  src="$(realpath KernelSUN3/kernel)"
  anykernel_dir="$(realpath AnyKernel3)"

  latest_tag="$(
    git ls-remote --tags --sort=-v:refname \
      https://github.com/KernelSU-Next/KernelSU-Next |
      grep -v '\^{}' |
      sed -n '1p' |
      sed 's|.*refs/tags/||'
  )"
  name="KernelSUN3-LKM-${latest_tag}"

  (
    cd "$KERNEL_ROOT"
    scripts/config -e CONFIG_KPROBES
    scripts/config -e CONFIG_KSU_KPROBES_HOOK
  )

  (
    cd "$KERNEL_ROOT"
    make security/selinux/
    make \
      M="$src" \
      CONFIG_KSU=m \
      KBUILD_MODPOST_WARN=1 \
      2> >(grep -v 'undefined!' >&2)
  )

  mkdir -p "$anykernel_dir/modules/system/lib/modules"
  cp -f "$src/kernelsu.ko" "$anykernel_dir/modules/system/lib/modules"

  rm -rf "$anykernel_dir/.git"
  (
    cd "$anykernel_dir"
    zip -qr "${OUT_DIR}/${name}.zip" .
  )
)

main() {
  case "${1:-all}" in
    all)
      build_nomount
      build_nomount_dev
      # build_nomount_suite
      build_sukisu_nova
      build_ksu_fork
      build_ksun3
      ;;
    nomount)
      build_nomount
      ;;
    nomount_dev)
      build_nomount_dev
      ;;
    nomount-suite)
      build_nomount_suite
      ;;
    sukisu-nova)
      build_sukisu_nova
      ;;
    ksu-fork)
      build_ksu_fork
      ;;
    ksun3)
      build_ksun3
      ;;
    *)
      echo "Usage: $0 [all|nomount|nomount_dev|nomount-suite|sukisu-nova|ksu-fork|ksun3]" >&2
      exit 2
      ;;
  esac
}

main "$@"
