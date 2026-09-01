#!/usr/bin/env bash
set -e

if [[ ! -f vars.cfg ]]; then
    echo "Failed to find vars.cfg file! Can't proceed :("
    exit 1
fi

. vars.cfg

if [[ -z $REPO_URL ]]; then
    echo "Error: REPO_URL is invalid! Check vars.cfg file! This is required :("
    exit 1
fi

if [[ -z $ROOTFS_TAR_NAME ]]; then
    echo "Error: ROOTFS_TAR_NAME is invalid! Check vars.cfg file! This is required :("
    exit 1
fi

# Prerequisites
FW_PREREQ_DIR="$(pwd)/prereq/fw/starfive_visionfive2"
BOOT_PREREQ_DIR="$(pwd)/prereq/boot"
IMAGE_PREREQ_DIR="$(pwd)/prereq/image"

TARGET_DIR="$(pwd)/target"

function usage() {
    echo "usage:"
    echo "  ./build.sh [-h] -d BLOCKDEVICE"
    echo "  Options:"
    echo "      -d BLOCK_DEVICE     Target blockdevice (/dev/sdX or /dev/loopX or /dev/mmcblkX)"
    echo "      -h                  This message"
}

__block_device=''
while getopts "d:h" opt; do
    case "${opt}" in
        d) __block_device="${OPTARG}" ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
   esac
done
shift "$((OPTIND -1))"

if [ "$EUID" -ne 0 ]; then
  echo "Please run this script as root! Can't proceed :("
  exit 1
fi


if [[ -z "$__block_device" ]]; then
    echo "Error: Please specify a valid BLOCK_DEVICE! This is required :("
    exit 1
fi

if [[ ! -b "$__block_device" ]]; then
    echo "Error: Failed to find BLOCK_DEVICE: ${__block_device}! Is it a blockdevice? Can't proceed :("
    exit 1
fi

if mount | grep -q "$__block_device"; then
    echo "Error: The specified BLOCK_DEVICE (${__block_device}) is currently being used according to 'mount' output. Unmount all filesystems on this device if this is expected! Can't proceed :("
    exit 1
fi


echo "Parameters:"
echo "   Target block device:   ${__block_device}"
echo "   Repo URL:              ${REPO_URL}"
echo "   Rootfs filename:       ${ROOTFS_TAR_NAME}"
echo "   SHA512 filename:       ${SHA512_FILE_NAME:-(NONE)}"
echo

echo "Fetching remote resources..."
mkdir -p "${IMAGE_PREREQ_DIR}"
if [[ "${REPO_URL}" == http*://* ]]; then
    set -x
    wget --continue -O "${IMAGE_PREREQ_DIR}/${ROOTFS_TAR_NAME}" "${REPO_URL}/${ROOTFS_TAR_NAME}"
else
    set -x
    cp -v "${REPO_URL}/${ROOTFS_TAR_NAME}" "${IMAGE_PREREQ_DIR}/${ROOTFS_TAR_NAME}"
fi
set +x

echo
echo "Verifying remote resources..."
if [[ -z "${SHA512_FILE_NAME}" ]]; then
    echo "WARNING: SHA512_FILE_NAME is not provided via vars.cfg - skipping verification" 1>&2
else
    set -x
    if [[ "${REPO_URL}" == http*://* ]]; then
        wget --continue -O "${IMAGE_PREREQ_DIR}/${SHA512_FILE_NAME}" "${REPO_URL}/${SHA512_FILE_NAME}"
    else
        cp -v "${REPO_URL}/${SHA512_FILE_NAME}" "${IMAGE_PREREQ_DIR}/${SHA512_FILE_NAME}"
    fi
    cd "${IMAGE_PREREQ_DIR}" || { echo "Error: failed to cd in ${IMAGE_PREREQ_DIR} This is unexpected (something is horribly wrong)" 1>&2 ; exit 1; }
    sha512sum --quiet --ignore-missing -c "${SHA512_FILE_NAME}" || { echo "Error: Failed to verify downloaded rootfs tar! Can't proceed" 1>&2; exit 1;}
    cd - 2>/dev/null 1>&2 || { echo "Error: failed to cd back after doing stuff in subdir... This is unexpected (something is horribly wrong)" 1>&2 ; exit 1; }
    set +x
fi

echo
echo "Building..."
if [[ "${__block_device}" == *"loop"* ]]; then
    __part_pref="p"
elif [[ "${__block_device}" == *"mmcblk"* ]]; then
    __part_pref="p"
else
    __part_pref=""
fi
__spl_part="${__block_device}${__part_pref}1"
__uboot_part="${__block_device}${__part_pref}2"
__rootfs_part="${__block_device}${__part_pref}3"

echo
echo "Wiping ${__block_device} (via wipefs)"
set -x
wipefs -a "${__block_device}"
set +x

echo
echo "Creating new partitions (via sgdisk)"
set -x
sgdisk \
    --new=1:4096:8191 \
        --change-name=1:spl \
        --typecode=1:5B193300-FC78-40CD-8002-E86C45580B47 \
    --new=2:8192:16383 \
        --change-name=2:uboot \
        --typecode=2:2E54B353-1271-4842-806F-E436D6AF6985 \
    --new=3:16384:0 \
        --change-name=3:ROOT \
        --typecode=3:0FC63DAF-8483-4772-8E79-3D69D8477DE4  \
    "${__block_device}"

partprobe "${__block_device}"
set +x

echo
echo "Creating ext4 on root (via mkfs.ext4)"
set -x
yes | mkfs.ext4 -L ROOT "${__rootfs_part}" || { echo "Error: Failed to create root filesystem. Can't proceed :(" 1>&2 ; exit 1; }
set +x

echo
echo "Extracting rootfs..."
set -x

mkdir -p "${TARGET_DIR}/root"
mount "${__rootfs_part}" "${TARGET_DIR}/root" || { echo "Error: Failed to mount root filesystem from ${__rootfs_part}. Can't proceed :(" 1>&2 ; exit 1; }

cd "${TARGET_DIR}/root" || { echo "Error: failed to cd to ${TARGET_DIR}/root... This is unexpected (something is horribly wrong)" 1>&2 ; exit 1; }

tar -xaf "${IMAGE_PREREQ_DIR}/${ROOTFS_TAR_NAME}"

cd - 2>/dev/null 1>&2 || { echo "Error: failed to cd back after doing stuff in subdir... This is unexpected (something is horribly wrong)" 1>&2 ; exit 1; }
set +x

echo
echo "Customizing distro..."
set -x
cd "${TARGET_DIR}/root" || { echo "Error: failed to cd to ${TARGET_DIR}... This is unexpected (something is horribly wrong)" 1>&2 ; exit 1; }
cp "${BOOT_PREREQ_DIR}/uEnv.txt" boot/uEnv.txt
cp "${BOOT_PREREQ_DIR}/extlinux/extlinux.conf" boot/extlinux/extlinux.conf
cp "${BOOT_PREREQ_DIR}/jh7110-starfive-visionfive-2-v1.3b-8G.dtb" boot/dtb/starfive/jh7110-starfive-visionfive-2-v1.3b-8G.dtb

# allow root to login via ssh
sed -Ei 's/.*PermitRootLogin .*/PermitRootLogin yes/g' etc/openssh/sshd_config

cd - 2>/dev/null 1>&2 || { echo "Error: failed to cd back after doing stuff in subdir... This is unexpected (something is horribly wrong)" 1>&2 ; exit 1; }
set +x

echo
echo "Writing spl..."
set -x
dd if="${FW_PREREQ_DIR}/u-boot-spl.bin.normal.out" of="${__spl_part}" bs=4M status=progress
set +x

echo
echo "Writing u-boot..."
set -x
#dd if="${FW_PREREQ_DIR}/u-boot.itb" of="${__uboot_part}" bs=4M status=progress
dd if="${FW_PREREQ_DIR}/visionfive2_fw_payload.img" of="${__uboot_part}" bs=4M status=progress
set +x

echo
echo "Cleaning up..."
set -x
umount "${TARGET_DIR}/root"
rm -rf "${TARGET_DIR}"
set +x

echo
echo "Syncing data from caches..."
set -x
sync
set +x

if [[ -n "${SUDO_UID}" ]]; then
    echo
    echo "Restoring permissions on ${IMAGE_PREREQ_DIR}..."
    set -x
    chown -R "${SUDO_UID}:${SUDO_GID:-0}" "${IMAGE_PREREQ_DIR}"
    set +x
fi

echo
echo "Done!"
