# The headless lab: builds the real Linux app and runs it on a virtual display.
# Use it through build.sh, run.sh and act.sh. What it is for, and what it cannot
# show: dev/headless-lab.md.
FROM ubuntu:24.04

# The build packages are the ones linux-runner.yml installs, plus the compiler a
# GitHub runner already has. gsettings-desktop-schemas is where the engine reads
# the desktop's text size from. libasound2t64 is not pulled in by the -dev set.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl git unzip xz-utils rsync locales tzdata \
      build-essential clang cmake ninja-build pkg-config \
      libgtk-3-dev libmpv-dev libsecret-1-dev libayatana-appindicator3-dev libasound2t64 \
      xvfb openbox xdotool x11-utils imagemagick python3-pil ffmpeg \
      libgl1-mesa-dri libgles2 libegl1 \
      libglib2.0-bin gsettings-desktop-schemas adwaita-icon-theme \
      fonts-open-sans fonts-dejavu-core fonts-liberation fonts-noto-core \
      fonts-noto-cjk fonts-noto-color-emoji \
 && rm -rf /var/lib/apt/lists/* \
 && localedef -i en_US -f UTF-8 en_US.UTF-8 \
 && (userdel -r ubuntu 2>/dev/null || true) \
 && useradd -u 1000 -m -d /home/lab -s /bin/bash lab \
 && mkdir -p /opt/flutter /opt/rust /opt/rclone /opt/lab /home/sample /cache /work /shaders /out \
 && chown lab:lab /opt/flutter /opt/rust /opt/rclone /opt/lab /home/sample /cache /work /shaders /out

USER lab
ENV LANG=en_US.UTF-8 TZ=UTC \
    RUSTUP_HOME=/opt/rust/rustup \
    PATH=/opt/flutter/bin:/opt/rust/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Exactly the Flutter that ci.yml and release.yml pin, checked by commit.
ARG flutter_version=3.47.0
ARG flutter_commit=4cf24164269a5ebf0c16a028a00727d0e77bbb05
RUN git -c advice.detachedHead=false clone -q --depth 1 -b "$flutter_version" \
      https://github.com/flutter/flutter.git /opt/flutter \
 && test "$(git -C /opt/flutter rev-parse HEAD)" = "$flutter_commit" \
 && flutter config --no-analytics --enable-linux-desktop >/dev/null \
 && flutter precache --linux --no-android --no-ios --no-web \
 && flutter --version | tee /dev/stderr | grep -q "^Flutter $flutter_version "

# super_native_extensions compiles a Rust crate, and asks rustup for "stable".
RUN curl -fsSL --retry 3 https://sh.rustup.rs -o /tmp/rustup.sh \
 && CARGO_HOME=/opt/rust/cargo sh /tmp/rustup.sh -y -q --profile minimal \
      --default-toolchain stable --no-modify-path \
 && rm /tmp/rustup.sh

# Never call this RCLONE_VERSION: rclone reads that name as its --version flag.
ARG rclone_pin
RUN test -n "$rclone_pin" && cd /opt/rclone \
 && zip="rclone-${rclone_pin}-linux-amd64.zip" \
 && curl -fsSL --retry 3 -O "https://downloads.rclone.org/${rclone_pin}/$zip" \
 && curl -fsSL --retry 3 "https://downloads.rclone.org/${rclone_pin}/SHA256SUMS" \
      | grep "  $zip\$" | sha256sum -c - \
 && unzip -q "$zip" && mv "rclone-${rclone_pin}-linux-amd64/rclone" . \
 && rm -r "$zip" "rclone-${rclone_pin}-linux-amd64" \
 && ./rclone version

COPY --chown=lab:lab inside/sample_data.py /opt/lab/
RUN python3 /opt/lab/sample_data.py /opt/lab/home

# Segoe UI cannot be shipped. Open Sans is the nearest free one in width.
# Fontconfig reads this root-owned file as lab, even from a mode-600 checkout.
COPY --chmod=644 inside/fonts.conf /etc/fonts/local.conf
COPY --chown=lab:lab inside/ /opt/lab/

# Marks the image as the lab's own.
LABEL airclone-headless=1
