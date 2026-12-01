# Single OS pin site; the 16.04 tag is frozen, so the digest only changes on a deliberate bump.
FROM ubuntu:16.04@sha256:1f1a2d56de1d604801a9671f301190704c25d604a416f59e03c04f5c6ffee0d6 AS os
FROM os AS build

ARG GEE_path=earthenterprise
ARG TAG="5.3.5-1610.20"

RUN mkdir -p /opt/myapp

WORKDIR /opt/myapp

# Copy path if exists
COPY temp.txt $GEE_path* /opt/myapp/earthenterprise/

# Remove temporary file
RUN if test -e earthenterprise; then cd earthenterprise && rm temp.txt; else rm temp.txt; fi

# Install GEE dependencies
RUN apt-get update &&\
    apt-get -y install --no-install-recommends sudo\
    scons python-pip git ca-certificates curl rsync lsb-release\
    alien autoconf automake bison++ bisonc++ cmake doxygen dpkg \
    flex freeglut3-dev g++ gcc gettext \
    libboost-all-dev libc6 libc6-dev libcap-dev libfreetype6 libfreetype6-dev \
    libgdbm-dev libgeos-dev libgeos++-dev libgif-dev libgtest-dev \
    libjpeg-dev libjpeg8-dev libmng-dev libogdi3.2-dev \
    libperl4-corelibs-perl libpng12-0 libpng12-dev libpq-dev libproj-dev \
    libstdc++6 libtool \
    libx11-dev libxcursor-dev libxerces-c-dev libxft-dev libxinerama-dev \
    libxml2-dev libxml2-utils libxmu-dev libxrandr-dev libyaml-cpp-dev \
    openssl libpcre3 libpcre3-dev \
    python-dev python-imaging python-psycopg2 \
    python-setuptools python2.7 python2.7-dev python-lxml python-git \
    shunit2 swig xorg-dev zlib1g-dev

# pip 21+ dropped Python 2 support
RUN pip install --upgrade "pip<21"
RUN pip install setuptools gcg

# Create symbolic links to binaries needed in /usr/lib
RUN ln -s /usr/lib/x86_64-linux-gnu/libz* /usr/lib/
RUN ln -s /usr/lib/x86_64-linux-gnu/libjpeg* /usr/lib/
RUN ln -s /usr/lib/x86_64-linux-gnu/libtiff* /usr/lib/
RUN ln -s /usr/lib/x86_64-linux-gnu/libfreetype* /usr/lib/
RUN ln -s /usr/lib/x86_64-linux-gnu/liblcms* /usr/lib/
RUN ln -s /usr/lib/x86_64-linux-gnu/libtcl* /usr/lib/
RUN ln -s /usr/lib/x86_64-linux-gnu/libtk* /usr/lib/

# Clone GEE from repository
RUN if test -e earthenterprise/earth_enterprise; then true; else git clone --branch $TAG https://github.com/google/earthenterprise.git; fi

WORKDIR /opt/myapp/earthenterprise

# Pull updates
# RUN git pull

# Download git-lfs
ARG GIT_LFS_VERSION=3.8.1
ARG GIT_LFS_SHA256=e72cf723a4a660438862282e8aecf3885fc8123e88bfcad534cf6b941a354b75
RUN curl -fsSL -o /tmp/git-lfs.tar.gz "https://github.com/git-lfs/git-lfs/releases/download/v${GIT_LFS_VERSION}/git-lfs-linux-amd64-v${GIT_LFS_VERSION}.tar.gz" && echo "${GIT_LFS_SHA256}  /tmp/git-lfs.tar.gz" > /tmp/git-lfs.sha256 && sha256sum -c /tmp/git-lfs.sha256 && tar -xzf /tmp/git-lfs.tar.gz -C /tmp && install -m 0755 /tmp/git-lfs-${GIT_LFS_VERSION}/git-lfs /usr/local/bin/git-lfs && git lfs install --system --skip-repo && rm -rf /tmp/git-lfs.tar.gz /tmp/git-lfs.sha256 /tmp/git-lfs-${GIT_LFS_VERSION}

# Download additional files using git-lfs
RUN git lfs pull

WORKDIR /opt/myapp/earthenterprise/earth_enterprise

# Build GEE
RUN scons -j"$(nproc)" release=1 build

# Build the install package
RUN scons -j"$(nproc)" release=1 stage_install

# Tests need the build tree, which the base stage deletes.
FROM build AS test

# Root bypasses file permissions, which fails permission tests such as KhxmlTest.CreateDocumentNoPerms.
RUN useradd -m geetest && \
    chown -R geetest:geetest /opt/myapp/earthenterprise/earth_enterprise/src/NATIVE-REL-x86_64

USER geetest

WORKDIR /opt/myapp/earthenterprise/earth_enterprise/src/NATIVE-REL-x86_64/bin/tests

RUN ./RunAllTests.pl

FROM build AS base

RUN mv /opt/myapp/earthenterprise/earth_enterprise/src/version.txt /version.txt && \
    mv /opt/myapp/earthenterprise/earth_enterprise/src/installer /installer && \
    mv /opt/myapp/earthenterprise/earth_enterprise/tutorial/FusionTutorial /FusionTutorial
RUN rm -frd /opt/myapp
RUN mkdir /opt/myapp/earthenterprise/earth_enterprise/src && \
    mkdir /opt/myapp/earthenterprise/earth_enterprise/tutorial && \
    mv /version.txt /opt/myapp/earthenterprise/earth_enterprise/src/version.txt && \
    mv /installer /opt/myapp/earthenterprise/earth_enterprise/src/installer && \
    mv /FusionTutorial /opt/myapp/earthenterprise/earth_enterprise/tutorial/FusionTutorial

FROM os

COPY --from=base / /
