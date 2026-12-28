"""SONiC generic image build macro (design.md §7.4).

Builds the minimal `generic` ONIE image, `sonic-generic.bin`. `platform/generic/onie-image.mk`
sets `_DOCKERS =` (empty), so there is no vendor SAI and no per-image docker set; the only dockers
it ships are the global SONIC_PACKAGES_LOCAL app extensions (slave.mk makes them a prerequisite
of every installer): docker-dhcp-relay and docker-macsec. GENERIC_IMAGE pre-builds those two and
their base chain; everything else is the host debs/wheels staged from HOST_ROOTS + kernel.
"""

load(":nhbazel/lib/active_rollout.bzl", "active_image", "active_staged", "active_token")
load(":nhbazel/lib/constants.bzl", "releases_for")
load(":nhbazel/lib/host_staging.bzl", "stage_host_roots")
load(":nhbazel/lib/image.bzl", "sonic_image")
load(":nhbazel/lib/prebuilt_tokens.bzl", "platform_prebuilt_tokens")
load(":nhbazel/lib/release_utils.bzl", "bazel_prebuilt_files_make_arg", "bazel_prebuilt_make_arg", "bazel_prebuilt_wheels_make_arg")
load(":nhbazel/platform/pddf/platform-api-pddf-base.bzl", "PLATFORM_API_PDDF_BASE")
load(":nhbazel/rules/bash.bzl", "BASH")
load(":nhbazel/rules/dhcpmon.bzl", "DHCPMON")
load(":nhbazel/rules/dhcprelay.bzl", "DHCPRELAY")
load(":nhbazel/rules/docker-shared.bzl", "BASE_DOCKERS", "SHARED_SPECS")
load(":nhbazel/rules/docker-sonic-mgmt.bzl", SONIC_MGMT_DEPS = "DEPS")
load(":nhbazel/rules/eventd.bzl", "EVENTD")
load(":nhbazel/rules/fips.bzl", "FIPS")
load(":nhbazel/rules/grub2.bzl", "GRUB2")
load(":nhbazel/rules/ifupdown2.bzl", "IFUPDOWN2")
load(":nhbazel/rules/initramfs-tools.bzl", "INITRAMFS_TOOLS")
load(":nhbazel/rules/iproute2.bzl", "IPROUTE2")
load(":nhbazel/rules/isc-dhcp.bzl", "ISC_DHCP")
load(":nhbazel/rules/kdump-tools.bzl", "KDUMP_TOOLS")
load(":nhbazel/rules/libnl3.bzl", "LIBNL3")
load(":nhbazel/rules/libteam.bzl", "LIBTEAM")
load(":nhbazel/rules/libyang3-py3.bzl", "LIBYANG3_PY3")
load(":nhbazel/rules/libyang3.bzl", "LIBYANG3")
load(":nhbazel/rules/linux-kernel.bzl", "KERNEL_PREBUILT_TOKEN")
load(":nhbazel/rules/makedumpfile.bzl", "MAKEDUMPFILE")
load(":nhbazel/rules/monit.bzl", "MONIT")
load(":nhbazel/rules/nhcli.bzl", "NHCLI")
load(":nhbazel/rules/openssh.bzl", "OPENSSH")
load(":nhbazel/rules/radius.bzl", "RADIUS")
load(":nhbazel/rules/rasdaemon.bzl", "RASDAEMON")
load(":nhbazel/rules/redis-dump-load-py3.bzl", "REDIS_DUMP_LOAD_PY3")
load(":nhbazel/rules/sairedis.bzl", "SAIREDIS")
load(":nhbazel/rules/sedutil.bzl", "SEDUTIL")
load(":nhbazel/rules/socat.bzl", "SOCAT")
load(":nhbazel/rules/sonic-config.bzl", "SONIC_CONFIG_ENGINE")
load(":nhbazel/rules/sonic-containercfgd.bzl", "SONIC_CONTAINERCFGD")
load(":nhbazel/rules/sonic-ctrmgrd-rs.bzl", "SONIC_CTRMGRD_RS")
load(":nhbazel/rules/sonic-ctrmgrd.bzl", "SONIC_CTRMGRD")
load(":nhbazel/rules/sonic-dash-api.bzl", "SONIC_DASH_API")
load(":nhbazel/rules/sonic-device-data.bzl", "SONIC_DEVICE_DATA")
load(":nhbazel/rules/sonic-dhcp-utilities.bzl", "SONIC_DHCP_UTILITIES")
load(":nhbazel/rules/sonic-fib.bzl", "LIBFIB")
load(":nhbazel/rules/sonic-host-services-data.bzl", "SONIC_HOST_SERVICES_DATA")
load(":nhbazel/rules/sonic-host-services-rs.bzl", "SONIC_HOST_SERVICES_RS")
load(":nhbazel/rules/sonic-host-services.bzl", "SONIC_HOST_SERVICES")
load(":nhbazel/rules/sonic-host-userd.bzl", "SONIC_HOST_USERD")
load(":nhbazel/rules/sonic-nettools.bzl", "SONIC_NETTOOLS")
load(":nhbazel/rules/sonic-platform-common.bzl", "SONIC_PLATFORM_COMMON")
load(":nhbazel/rules/sonic-py-common.bzl", "SONIC_PY_COMMON")
load(":nhbazel/rules/sonic-stp.bzl", "SONIC_STP")
load(":nhbazel/rules/sonic-supervisord-utilities-rs.bzl", "SONIC_SUPERVISORD_UTILITIES_RS")
load(":nhbazel/rules/sonic-supervisord-utilities.bzl", "SONIC_SUPERVISORD_UTILITIES")
load(":nhbazel/rules/sonic-utilities-data.bzl", "SONIC_UTILITIES_DATA")
load(":nhbazel/rules/sonic-utilities.bzl", "SONIC_UTILITIES")
load(":nhbazel/rules/sonic-yang-mgmt.bzl", "SONIC_YANG_MGMT")
load(":nhbazel/rules/sonic-yang-models.bzl", "SONIC_YANG_MODELS")
load(":nhbazel/rules/sonic-ztp.bzl", "SONIC_ZTP")
load(":nhbazel/rules/swss-common.bzl", "SWSS_COMMON")
load(":nhbazel/rules/swss.bzl", "SWSS")
load(":nhbazel/rules/swsssdk-py3.bzl", "SWSSSDK_PY3")
load(":nhbazel/rules/syslog-counter.bzl", "SYSLOG_COUNTER")
load(":nhbazel/rules/system-health.bzl", "SYSTEM_HEALTH")
load(":nhbazel/rules/systemd-sonic-generator.bzl", "SYSTEMD_SONIC_GENERATOR")
load(":nhbazel/rules/systemd.bzl", "SYSTEMD")
load(":nhbazel/rules/tacacs.bzl", "TACACS")
load(":nhbazel/rules/wpasupplicant.bzl", "WPASUPPLICANT")
load(":nhbazel/rules/xrec.bzl", "LIBXREC")

# generic is amd64 and builds both bookworm + trixie closures (RELEASE_PLATFORMS).
_RELEASES = releases_for("generic")

# NOBOOKWORM=1: like broadcom/vs, the generic image chain is trixie-only, but the top-level Makefile
# defaults NOBOOKWORM=0 so every build runs a bookworm stage first -- a no-op for generic_default
# ("make: Nothing to be done for 'bookworm'"), since its bookworm host roots are Bazel-staged and
# copied into the trixie image via the reroute, not built by this make stage. The bookworm closure
# above is unaffected; this only drops the redundant stage.
_NO_BOOKWORM = "NOBOOKWORM=1"

# The SONIC_PACKAGES_LOCAL dockers (rules/docker-dhcp-relay.mk, rules/docker-macsec.mk) every
# installer ships, plus the base chain they build on.
GENERIC_IMAGE = BASE_DOCKERS + [
    ":docker_dhcp_relay",
    ":docker_macsec",
]

# Host-rootfs staged packages. Adding a deb = append here.
HOST_ROOTS = [
    BASH,
    DHCPMON,
    DHCPRELAY,
    EVENTD,
    FIPS,
    GRUB2,
    IFUPDOWN2,
    INITRAMFS_TOOLS,
    IPROUTE2,
    ISC_DHCP,
    KDUMP_TOOLS,
    LIBFIB,
    LIBNL3,
    LIBTEAM,
    LIBXREC,
    LIBYANG3,
    LIBYANG3_PY3,
    MAKEDUMPFILE,
    MONIT,
    NHCLI,
    OPENSSH,
    PLATFORM_API_PDDF_BASE,
    RADIUS,
    RASDAEMON,
    REDIS_DUMP_LOAD_PY3,
    SAIREDIS,
    SEDUTIL,
    SOCAT,
    SONIC_CONFIG_ENGINE,
    SONIC_CONTAINERCFGD,
    SONIC_CTRMGRD,
    SONIC_CTRMGRD_RS,
    SONIC_DASH_API,
    SONIC_DEVICE_DATA,
    SONIC_DHCP_UTILITIES,
    SONIC_HOST_SERVICES,
    SONIC_HOST_SERVICES_DATA,
    SONIC_HOST_SERVICES_RS,
    SONIC_HOST_USERD,
    SONIC_NETTOOLS,
    SONIC_PLATFORM_COMMON,
    SONIC_PY_COMMON,
    SONIC_STP,
    SONIC_SUPERVISORD_UTILITIES,
    SONIC_SUPERVISORD_UTILITIES_RS,
    SONIC_UTILITIES,
    SONIC_UTILITIES_DATA,
    SONIC_YANG_MGMT,
    SONIC_YANG_MODELS,
    SONIC_ZTP,
    SWSS,
    SWSSSDK_PY3,
    SWSS_COMMON,
    SYSLOG_COUNTER,
    SYSTEMD,
    SYSTEMD_SONIC_GENERATOR,
    SYSTEM_HEALTH,
    TACACS,
    WPASUPPLICANT,
]

# docker-sonic-mgmt: generic's platform-unique extra (platform = ["generic"] in its rule, so it is
# built on every generic lane regardless of the ACTIVE_DOCKERS dial). It is a BOOKWORM docker
# that copies its staged deps, so its closure must stay in generic's bookworm token set even
# though every host root is installed from trixie.
_EXTRA_DOCKERS = [":docker_sonic_mgmt"]
_GENERIC_SPECS = {":docker_sonic_mgmt": struct(deps = SONIC_MGMT_DEPS, base = None, release = "bookworm")}
_DOCKER_SPEC = {k: v for d in [SHARED_SPECS, _GENERIC_SPECS] for k, v in d.items()}

def generic_prebuilt_tokens(compat = False):
    """The derived (deb, wheel, file) reroute token lists for generic.

    The closure of HOST_ROOTS, the GENERIC_IMAGE dockers and docker-sonic-mgmt."""
    dockers = active_image(GENERIC_IMAGE) + _EXTRA_DOCKERS
    kw = dict(host_token_filter = active_token, include_build_deps = compat)
    return struct(
        debs = platform_prebuilt_tokens(HOST_ROOTS, dockers, _DOCKER_SPEC, "deb", _RELEASES, **kw),
        wheels = platform_prebuilt_tokens(HOST_ROOTS, dockers, _DOCKER_SPEC, "wheel", _RELEASES, **kw),
        files = platform_prebuilt_tokens(HOST_ROOTS, dockers, _DOCKER_SPEC, "file", _RELEASES, **kw),
        debs_by_release = platform_prebuilt_tokens(HOST_ROOTS, dockers, _DOCKER_SPEC, "deb", _RELEASES, by_release = True, **kw),
        wheels_by_release = platform_prebuilt_tokens(HOST_ROOTS, dockers, _DOCKER_SPEC, "wheel", _RELEASES, by_release = True, **kw),
        files_by_release = platform_prebuilt_tokens(HOST_ROOTS, dockers, _DOCKER_SPEC, "file", _RELEASES, by_release = True, **kw),
    )

def generic_prebuilt_flag():
    """The NHBAZEL_PREBUILT_{DEBS,WHEELS,FILES} make-arg string for the generic image.

    KERNEL_PREBUILT_TOKEN is injected so the image make COPIES the staged kernel debs instead of
    recompiling them inline (LINUX_HEADERS has token=None, so it's not in the closure walk)."""
    t = generic_prebuilt_tokens()
    return bazel_prebuilt_make_arg(t.debs + [KERNEL_PREBUILT_TOKEN]) + bazel_prebuilt_wheels_make_arg(t.wheels) + bazel_prebuilt_files_make_arg(t.files)

def generic_artifacts():
    """Stage generic's host-roots closure (:sonic_generic_artifacts, consumed by the image)."""
    stage_host_roots("sonic_generic_artifacts", HOST_ROOTS, _RELEASES, token_filter = active_token)

def generic_image(debug = False):
    """One genrule producing `sonic-generic.bin` (`//sonic-buildimage:generic_default`).

    PLATFORM is not passed on the make line; the build relies on the on-disk .platform written
    by :sonic_configure (builder.py passes --//sonic-buildimage:platform=generic). The staged
    host debs/wheels + prebuilt flag come from generic's own HOST_ROOTS and GENERIC_IMAGE. No SAI.
    Returns the genrule label.
    """
    return sonic_image(
        name = "generic_default",
        make_target = "target/sonic-generic.bin",
        image_srcs = ["target/sonic-generic.bin"],
        platform = ["generic"],
        log = "sonic-generic-bin.log",
        banner = "SONiC generic image",
        docker_deps = active_staged(GENERIC_IMAGE),
        prebuilt = generic_prebuilt_flag(),
        extra_make_vars = _NO_BOOKWORM,
        # NH_DISABLE_LIBYANG3_DEV_DONE=y: generic stages the prebuilt libyang3 deb, so the
        # libyang3-dev-done sequencing (needed only for from-source libyang) is unnecessary.
        # (SONIC_DPKG_CACHE_METHOD=none is unconditional in the template.)
        env_prefix = "NH_DISABLE_LIBYANG3_DEV_DONE=y",
        # Debug flavor -> generic_default_debug (INSTALL_DEBUG_TOOLS=y baked in).
        debug = debug,
    )
