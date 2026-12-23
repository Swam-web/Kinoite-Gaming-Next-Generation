#!/usr/bin/env bash

# Kernel CachyOS (clang LTO) remplaçant le kernel stock Fedora
## Shim the kernel-install scriptlets so dracut/rpm-ostree are not triggered
## during the build, following the Bazzite install-kernel-akmods pattern.
set -ouex pipefail

### Enable COPRs (CachyOS kernel + addons)
dnf5 -y copr enable bieszczaders/kernel-cachyos-lto
dnf5 -y copr enable bieszczaders/kernel-cachyos-addons

pushd /usr/lib/kernel/install.d
for script in 05-rpmostree.install 50-dracut.install; do
    if [[ -f "${script}" ]]; then
        mv "${script}" "${script}.bak"
        printf '%s\n' '#!/bin/sh' 'exit 0' > "${script}"
        chmod +x "${script}"
    fi
done
popd

## Remove the stock kernel and the kmods that were built for it
for pkg in kernel kernel{-core,-modules,-modules-core,-modules-extra,-tools-libs,-tools}; do
    if rpm -q "${pkg}" >/dev/null 2>&1; then
        rpm --erase "${pkg}" --nodeps
    fi
done
mapfile -t STOCK_KMODS < <(rpm -qa --qf '%{NAME}\n' | grep -E '^(kmod-|openrazer)' | grep -vE '^kmod-libs$' || true)
for pkg in "${STOCK_KMODS[@]}"; do
    rpm --erase "${pkg}" --nodeps
done
rm -rf /usr/lib/modules

## Remove the versionlock entries the base image left for the stock kernel
dnf5 versionlock delete kernel kernel-devel kernel-devel-matched kernel-core kernel-modules || true

## Install the CachyOS kernel and its headers
## (devel pulls clang/lld/make and provides kernel-devel-uname-r for module builds)
## --refresh : cf. nvidia.sh — métadonnées en cache vs versions retirées du COPR
##
## ÉPINGLÉ (pas de « latest ») : le cron quotidien tire sinon le tout dernier
## kernel du COPR — le saut majeur 7.3 -> 7.4.0 (publié le 2026-12-21 07:40 UTC)
## a cassé la chaîne modules compilés (akmod NVIDIA clang + mt7927 v2.18-2
## rebasé Linux 7.3.5 ; jetm a sorti v2.19-1 « rebase on Linux 7.4 » 12 h après)
## : runs #85/#86 rouges alors que #75→#84 étaient verts sur le même commit.
## On fige le dernier couple testé vert (7.3.10 + mt7927 2.18-2 = run #84).
## Pour monter de version : bump CETTE ligne ET MT7927_VERSION (mt7927.sh)
## ensemble, en un seul commit, après vérification amont (tag jetm + akmod
## RPMFusion compatible). NB : si le COPR purge 7.3.10 (~60 j de rétention),
## le build échouera en « not found » — remonter l'EVR, ne pas relâcher le pin.
KERNEL_EVR="7.3.10-1.cachyos1.lto.fc45"
dnf5 -y --refresh install \
    "kernel-cachyos-lto-${KERNEL_EVR}" \
    "kernel-cachyos-lto-devel-${KERNEL_EVR}"

## Lock the kernel packages so nothing replaces them during the rest of the build
dnf5 versionlock add kernel-cachyos-lto kernel-cachyos-lto-devel

KERNEL_VERSION="$(rpm -q kernel-cachyos-lto --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}')"
echo "CachyOS kernel: ${KERNEL_VERSION}"

## Restore the kernel-install scriptlets
pushd /usr/lib/kernel/install.d
for script in 05-rpmostree.install 50-dracut.install; do
    if [[ -f "${script}.bak" ]]; then
        mv -f "${script}.bak" "${script}"
    fi
done
popd
