export MELANGE_IMAGE := env("MELANGE_IMAGE", "cgr.dev/chainguard/melange:latest")
export SIGNING_KEY_PATH := env("SIGNING_KEY_PATH", "melange.rsa")
export MELANGE_RUNNER := env("MELANGE_RUNNER", "bubblewrap")
export PACKAGES_DIR := env("PACKAGES_DIR", "manifests")
export MELANGE_OPTS := "
    -i
    --debug
    --log-level=DEBUG
    --arch host
    --pipeline-dir ./pipelines
    --repository-append https://packages.wolfi.dev/os
    --keyring-append https://packages.wolfi.dev/os/wolfi-signing.rsa.pub"
export APKO_OPTS := "
    --repository-append https://packages.wolfi.dev/os
    --keyring-append https://packages.wolfi.dev/os/wolfi-signing.rsa.pub"

create-cache-dir:
    mkdir -p ./.cache/apk-cache
    mkdir -p ./.cache/melange
    mkdir -p ./.cache/workspace

keygen *$ARGS:
    podman run --rm -it -v "${PWD}:/work:Z" -w /work \
        "${MELANGE_IMAGE}" \
        keygen $ARGS

build $package="" $rebuild="":
    #!/usr/bin/env bash
    if [ "$rebuild" == "" ] ; then
        if find "./packages/$(arch)/" -iname "*${package}*" &>/dev/null ; then
            echo "Seems that this package ($package) was already built, exiting"
            echo "Run just build $package 1 to rebuild it"
            exit 0
        fi
    fi
    just create-cache-dir
    melange build $MELANGE_OPTS "${PACKAGES_DIR}/${package}.yaml" \
        --source-dir "./${PACKAGES_DIR}/${package}" \
        --repository-append "./packages" \
        --keyring-append "./${SIGNING_KEY_PATH}.pub" \
        --signing-key "./${SIGNING_KEY_PATH}" \
        --apk-cache-dir "./.cache/apk-cache" \
        --cache-dir "./.cache/melange/${package}" \
        --workspace-dir "./.cache/workspace/${package}" \
        --runner "${MELANGE_RUNNER}"

build-tree $rebuild="":
    echo "This will build all packages required for Wolfi Bootc"
    just build composefs $rebuild
    just build ostree $rebuild
    just build bootc $rebuild
    just build bootupd $rebuild

    just build composefs-rs $rebuild
    just build dracut $rebuild

    just build py3-pefile $rebuild
    just build systemd $rebuild
    just build kernel $rebuild
    just build kernel-initramfs $rebuild
    just build kernel-uki $rebuild

renovate:
    #!/usr/bin/env bash
    GITHUB_COM_TOKEN=$(cat ~/.ssh/gh_renovate) LOG_LEVEL=${LOG_LEVEL:-debug} renovate --platform=local

build-containerfile:
    sudo podman build \
        -t wolfi-bootc:latest .

build-apko $yaml="apko.yaml" $tag="wolfi-bootc:latest":
    mkdir -p ./output/oci
    apko build $APKO_OPTS \
        --repository-append "./packages" \
        --keyring-append "./${SIGNING_KEY_PATH}.pub" \
        --sbom-path ./output/oci \
        "${yaml}" "${tag}" ./output/oci/
    sudo skopeo copy oci:./output/oci/ containers-storage:${tag}

bootc *ARGS:
    sudo podman run \
        --rm --privileged --pid=host \
        -it \
        -v /sys/fs/selinux:/sys/fs/selinux \
        -v /etc/containers:/etc/containers:Z \
        -v /var/lib/containers:/var/lib/containers \
        -v /dev:/dev \
        -v /tmp:/data \
        --security-opt label=type:unconfined_t \
        wolfi-bootc:latest bootc {{ARGS}}

generate-bootable-image:
    #!/usr/bin/env bash
    if [ ! -e ./tmp/bootable.img ] ; then
        fallocate -l 20G /tmp/bootable.img
    fi
    just bootc install to-disk --composefs-native --via-loopback /data/bootable.img --filesystem ext4 --wipe

run-bootable-image:
    virt-install \
        --name bootc-test --memory 4096 --vcpus 4 \
        --import \
        --os-variant fedora41 \
        --disk path=./bootable.img,format=raw,bus=sata \
        --boot hd,menu=on,loader=/usr/share/edk2/ovmf/OVMF_CODE.fd,loader.readonly=yes,loader.type=pflash,nvram.template=/usr/share/edk2/ovmf/OVMF_VARS.fd \
        --qemu-commandline='-serial mon:stdio'
    virt-install --name bootc-test --memory 4096 --vcpus 4 --import --os-variant fedora41 --disk path=./bootable.img,format=raw,bus=sata --boot hd,menu=on,loader=/usr/share/edk2/ovmf/OVMF_CODE.fd,loader.readonly=yes,loader.type=pflash,nvram.template=/usr/share/edk2/ovmf/OVMF_VARS.fd --qemu-commandline='-serial mon:stdio'

local-wolfi:
    #!/usr/bin/env bash
    set -xeuo pipefail
    REPOS_FILE="$(mktemp)"
    trap 'rm ${REPOS_FILE}' EXIT
    chmod -v 0644 "${REPOS_FILE}"
    tee "${REPOS_FILE}" <<EOF
    https://packages.wolfi.dev/os
    /work/packages
    EOF

    podman run --pull=always --rm -it \
        --volume="${PWD}/packages:/work/packages:Z" \
        --volume="${PWD}/${SIGNING_KEY_PATH}.pub:/etc/apk/keys/${SIGNING_KEY_PATH}.pub:Z" \
        --volume="${REPOS_FILE}:/etc/apk/repositories:Z" \
        -w "/work/packages" \
        cgr.dev/chainguard/wolfi-base:latest
