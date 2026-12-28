"""Constants for SONiC build system."""

# ============================================================================
# CONFIGURATION: Specify which slave images you need
# Change this to ["bookworm"] or ["trixie"] or both
# ============================================================================
SUPPORTED_RELEASE_BUILDS = ["bookworm", "trixie"]

# ============================================================================
# CONFIGURATION: Build only trixie images
# ============================================================================
TRIXIE_ONLY_RELEASE_BUILD = ["trixie"]

# ============================================================================
# CONFIGURATION: Build only bookworm images
# ============================================================================
BOOKWORM_ONLY_RELEASE_BUILD = ["bookworm"]

# make -j (SONIC_CONFIG_MAKE_JOBS/SONIC_BUILD_JOBS). SINGLE SOURCE across the build --
# packages/dockers (get_common_make_args), configure, and the image genrules -- NOT via
# builder.py's --define=MAKE_ARGS (that varied per invocation and busted configure/image caching).
# LIGHT (default) is small so Bazel runs many package builds concurrently and configure stays clear
# of the nproc OOM; HEAVY gives full cores to the big (largely sequential) compiles + the image
# genrule. Values are genrule-cmd shell ($$ -> $).
MAKE_JOBS_LIGHT = "8"
MAKE_JOBS_HEAVY = "$$(nproc)"

# SONiC dpkg package cache, as a make command-line arg (design.md §3.5). Two lanes:
#   FINE-GRAINED (packages/dockers built by Bazel, get_common_make_args()): pinned `none` -- Bazel
#     is authoritative and builds from source with the dpkg cache off, relying on its own cache.
#   IMAGE-BLOB (the sonic_image() native make): this is the DEFAULT, emitted BEFORE $(MAKE_ARGS)
#     (image.bzl) so builder.py's per-build-type method (rcache/wcache/none) in MAKE_ARGS wins
#     (make command-line, last duplicate assignment wins). Rerouted packages are exempted
#     per-package via the reroute's `<pkg>_CACHE_OVERRIDE := none`, so a stale cached deb can never
#     shadow a Bazel-staged one when the cache is on.
DPKG_CACHE_MAKE_ARG = "SONIC_DPKG_CACHE_METHOD=none"

# The slave's Bazel cache dir, outside rules/config's default under the dpkg cache, which builder.py
# syncs to S3 and which drops the exec bit on bazelisk's bazel binary. Passed by get_skip_flags.
SONIC_BAZEL_CACHE_SOURCE = "/var/cache/sonic/bazel"

# nh-secureboot.sh's SECURE_UPGRADE_* exports, sourced by the kernel and image rules when
# //sonic-buildimage:secure_boot is uat or prod.
SECURE_BOOT_ENV = "files/build/tmp/sonic-build-keys/env"

# Shared exclude for every source glob feeding a build action. "**/*:*" is the mandatory Bazel
# guard (labels can't contain ':'); the rest keep files that are NEVER a legitimate build input out
# of the action key -- both to drop noise and to stop them CHURNING the key build-to-build:
#   - __pycache__/*.pyc, *.o: gitignored non-deterministic artifacts (a stray recompiled .pyc swept
#     in via scripts/** changed the slave-base action key every run -> cache miss).
#   - .git{,/**}: VCS metadata (a submodule full-clone .git would sweep its churning object store in).
#   - .github/**, .azure-pipelines/**, .gitignore/.gitmodules/.gitattributes: CI/VCS metadata -- a
#     CI-config edit otherwise invalidates every deb/image globbing that tree.
# Deliberately NOT excluding all dotfiles: .vimrc / .dockerignore are legitimate tracked inputs.
# Only affects the action key, never on-disk availability (safe for these no-sandbox actions).
SRC_GLOB_EXCLUDE = [
    "**/*:*",
    "**/__pycache__/**",
    "**/*.pyc",
    "**/*.o",
    "**/.git",
    "**/.git/**",
    "**/.github/**",
    "**/.azure-pipelines/**",
    "**/.gitignore",
    "**/.gitmodules",
    "**/.gitattributes",
]

# ============================================================================
# CONFIGURATION: SONiC platform -> target arch (CONFIGURED_ARCH / PLATFORM_ARCH).
# The platform build setting (//sonic-buildimage:platform) is resolved to <platform, arch>
# by platform_value (arch = PLATFORM_ARCH.get(platform, DEFAULT_ARCH)); sonic_configure then
# `make configure PLATFORM=<p> PLATFORM_ARCH=<arch>`, writing .arch -- the single source of
# truth CONFIGURED_ARCH is read from everywhere (no .bzl hardcodes an arch). amd64 platforms
# are the default; aspeed is arm64.
# ============================================================================
DEFAULT_ARCH = "amd64"
PLATFORM_ARCH = {
    "aspeed": "arm64",
}

# Every SONiC platform with a //sonic-buildimage:platform_<p> config_setting. Keep in sync
# when a platform is added (the fail-safe if forgotten is "targets get skipped", never
# "targets build for the wrong arch").
ALL_PLATFORMS = ["broadcom", "vs", "generic", "aspeed", "vpp", "mellanox"]

# Platforms whose target arch is amd64 (derived from PLATFORM_ARCH, the arch source of truth).
AMD64_PLATFORMS = [p for p in ALL_PLATFORMS if PLATFORM_ARCH.get(p, DEFAULT_ARCH) == "amd64"]

# Which platforms build each debian release. A release-scoped target (a
# <pkg>_<release>_<deb|wheel> genrule, docker, or the per-release slave base) is compatible ONLY
# with the platforms that build that release -- so a `:all --//..:platform=broadcom` build (trixie-
# only) no longer drags in the bookworm chain + slave. bookworm: vs + generic; trixie: all.
# Applied by platform_flag.release_scoped().
RELEASE_PLATFORMS = {
    # bookworm: vs (docker-sonic-vs + host chain) + generic (the bookworm docker-sonic-mgmt extra
    # + sonic-device-data). NOT broadcom/aspeed/vpp (trixie-only images).
    "bookworm": ["vs", "generic"],
    "trixie": AMD64_PLATFORMS + ["aspeed"],
}

def releases_for(platform):
    """The debian releases `platform` builds, derived from SUPPORTED_RELEASE_BUILDS x
    RELEASE_PLATFORMS (a release absent from the map is open to every platform). The single
    source each platform module's staging/token lists and the per-release slave derivation key
    off, so dropping a platform from a release can never leave a module staging that release's
    (now-incompatible) targets."""
    return [r for r in SUPPORTED_RELEASE_BUILDS if platform in RELEASE_PLATFORMS.get(r, ALL_PLATFORMS)]

# The fine-grained deb/wheel packages aspeed's arm64 image reuses as Bazel-staged artifacts
# (its closure -- derived from the aspeed baseline / deps(:aspeed_default_all)). A package's
# default target_compatible_with is the amd64 platforms PLUS aspeed iff it's listed here; every
# other package is amd64-only, so `:all --//..:platform=aspeed` SKIPS it instead of building an
# amd64-only source as arm64 and failing. ALLOWLIST + fail-safe: a NEW package
# defaults to amd64-only (excluded from aspeed) until it's added here, so the arm64-build
# failure can never silently reappear. If aspeed needs one that's missing, :aspeed_default_all
# goes incompatible -- a loud, immediate signal to add it.
ASPEED_PACKAGES = [
    "bash",
    "dbsyncd",
    "eventd",
    "grub2",
    "ifupdown2",
    "initramfs_tools",
    "iproute2",
    "kdump_tools",
    "libnl3",
    "libyang3",
    "libyang3_py3",
    "linux_headers",
    "lldpd",
    "lm_sensors",
    "makedumpfile",
    "monit",
    "nexthop_utils",
    "nhcli",
    "openssh",
    "platform_api_pddf_base",
    "platform_modules_arista_aspeed",
    "radius",
    "redis_dump_load_py3",
    "rsyslog",
    "scapy",
    "sedutil",
    "socat",
    "sonic_bmcctld",
    "sonic_chassisd",
    "sonic_config_engine",
    "sonic_containercfgd",
    "sonic_containercfgd_rs",
    "sonic_ctrmgrd",
    "sonic_ctrmgrd_rs",
    "sonic_dash_api",
    "sonic_device_data",
    "sonic_fib",
    "sonic_fips",
    "sonic_host_services",
    "sonic_host_services_data",
    "sonic_host_services_rs",
    "sonic_host_userd",
    "sonic_ledd",
    "sonic_mgmt_common",
    "sonic_nettools",
    "sonic_pcied",
    "sonic_platform_common",
    "sonic_psud",
    "sonic_py_common",
    "sonic_redfish",
    "sonic_sensormond",
    "sonic_stormond",
    "sonic_supervisord_utilities",
    "sonic_supervisord_utilities_rs",
    "sonic_syseepromd",
    "sonic_thermalctld",
    "sonic_utilities",
    "sonic_utilities_data",
    "sonic_xcvrd",
    "sonic_yang_mgmt",
    "sonic_yang_models",
    "sonic_ycabled",
    "sonic_ztp",
    "swss_common",
    "swsssdk_py3",
    "syslog_counter",
    "sysmgr",
    "systemd",
    "systemd_sonic_generator",
    "system_health",
    "tacacs",
    "telemetry",
    "xrec",
]

# ============================================================================
# CONFIGURATION: Specify which debian release to use for building headers
# Change this to ["bookworm"] or ["trixie"] or both
# ============================================================================
LINUX_HEADERS_RELEASE = "trixie"

# grub2 is built and staged for this release only (see nhbazel/rules/grub2.bzl,
# "trixie-only"); bookworm consumers drop it via deps_closure.
GRUB2_RELEASE = "trixie"

# ============================================================================
# CONFIGURATION: Docker registry the image build pulls base layers from.
# Passed to the docker builds as DEFAULT_CONTAINER_REGISTRY (e.g. the
# docker-sonic-mgmt build). Edit here rather than in the rule.
# ============================================================================
DEFAULT_CONTAINER_REGISTRY = "publicmirror.azurecr.io"

# ============================================================================
# CONFIGURATION: Release-build identity stamped into the image
# (SONIC_BUILD_USER / SONIC_BUILD_HOSTNAME). Used by the release/prod image
# lane so the stamp is reproducible and branch-owned; edit here rather than in
# the rule (or in builder.py). See design.md 7.4.
# ============================================================================
SONIC_BUILD_USER = "nexthop-ci"
SONIC_BUILD_HOSTNAME = "nexthop-builder"

# ============================================================================
# Reproducible package bytes. Bazel's deb and wheel builds pass this as SOURCE_DATE_EPOCH,
# so rebuilding unchanged source gives identical bytes and keeps downstream cache keys valid.
# 1980-01-01 UTC: the earliest time a zip (a wheel) can store.
# ============================================================================
PKG_SOURCE_DATE_EPOCH = "315532800"

# `tar` create flags for a genrule's output tarball: fixed mtime and owner. Give it a sorted
# file list (`-T -`) too: tar keeps command-line names in the order given.
REPRODUCIBLE_TAR_CREATE = "tar --mtime=@" + PKG_SOURCE_DATE_EPOCH + " --owner=0 --group=0 --numeric-owner"
