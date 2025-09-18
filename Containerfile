FROM scratch AS ctx

COPY ./packages /packages
COPY ./packages-gnome /packages-gnome

FROM cgr.dev/chainguard/wolfi-base AS builder

RUN --mount=type=bind,from=ctx,source=/packages,target=/repo \
    apk add --allow-untrusted \
        -X /repo \
        -X https://packages.wolfi.dev/os \
        -U \
    ostree \
    composefs \
    bootc \
    bootupd \
    kernel \
    kernel-modules \
    kernel-initramfs \
    wolfi-base \
    coreutils \
    posix-libc-utils \
    systemd \
    systemd-init \
    systemd-logind-service \
    systemd-boot \
    strace \
    libselinux \
    findmnt \
    btrfs-progs \
    e2fsprogs \
    xfsprogs \
    udev \
    cpio \
    losetup \
    zstd \
    lsblk \
    binutils \
    sfdisk \
    dosfstools \
    conmon \
    crun \
    netavark \
    wipefs \
    skopeo \
    util-linux-login \
    dbus \
    dbus-glib \
    glib \
    shadow

RUN --mount=type=bind,from=ctx,source=/packages-gnome,target=/repo \
    apk add --allow-untrusted \
        -X /repo \
        -X https://packages.wolfi.dev/os \
        -U gnome-session gnome-shell glib-gir gobject-introspection-dev pipewire gnome-session-dev

RUN glib-compile-schemas /usr/share/glib-2.0/schemas && systemctl disable gdm

# Alter root file structure a bit for ostree
RUN mkdir -p /boot /sysroot /var/home && \
    rm -rf /var/log /home /root /usr/local /srv && \
    ln -s /var/home /home && \
    ln -s /var/roothome /root && \
    ln -s /var/usrlocal /usr/local && \
    ln -s /var/srv /srv

# Setup a temporary root passwd (changeme) for dev purposes
# TODO: Replace this for a more robust option when in prod
RUN usermod -p '$6$AJv9RHlhEXO6Gpul$5fvVTZXeM0vC03xckTIjY8rdCofnkKSzvF5vEzXDKAby5p3qaOGTHDypVVxKsCE3CbZz7C3NXnbpITrEUvN/Y/' root

# Necessary labels
LABEL containers.bootc 1
