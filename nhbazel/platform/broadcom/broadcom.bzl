"""SONiC Broadcom image build macros: broadcom_image builds the ONIE installer (.bin) or Aboot (.swi) images with the locally built nhbroadcomsai SAI."""

load(":nhbazel/lib/active_rollout.bzl", "active_image", "active_staged", "active_token")
load(":nhbazel/lib/constants.bzl", "releases_for")
load(":nhbazel/lib/docker.bzl", "docker_image")
load(":nhbazel/lib/host_staging.bzl", "stage_host_roots")
load(":nhbazel/lib/image.bzl", "sonic_image")
load(":nhbazel/lib/post_image_docker.bzl", "post_image_docker")
load(":nhbazel/lib/prebuilt_tokens.bzl", "platform_prebuilt_tokens")
load(":nhbazel/lib/release_utils.bzl", "bazel_prebuilt_files_make_arg", "bazel_prebuilt_make_arg", "bazel_prebuilt_wheels_make_arg")

# Post-build rpc dockers -- each a first-class docker_image() in its own rule file.
# broadcom_rpc_dockers aggregates them below. The -dbg dockers are
# table-driven in broadcom_dbg_dockers (they are pure derivations of their parent, so
# they need no per-docker file); syncd-brcm-dbg and syncd-brcm-dnx-dbg are the exceptions
# (platform SAI extra_srcs) and keep their own files.
load(":nhbazel/platform/broadcom/docker-syncd-brcm-dbg.bzl", "docker_syncd_brcm_dbg")
load(":nhbazel/platform/broadcom/docker-syncd-brcm-dnx-dbg.bzl", "docker_syncd_brcm_dnx_dbg")
load(":nhbazel/platform/broadcom/docker-syncd-brcm-dnx-rpc.bzl", "docker_syncd_brcm_dnx_rpc")
load(":nhbazel/platform/broadcom/docker-syncd-brcm-dnx.bzl", SYNCD_BRCM_DNX_DEPS = "DEPS", SYNCD_BRCM_DNX_FILES = "FILES")
load(":nhbazel/platform/broadcom/docker-syncd-brcm-rpc.bzl", "docker_syncd_brcm_rpc")
load(":nhbazel/platform/broadcom/docker-gbsyncd-agera2.bzl", GBSYNCD_AGERA2_DEPS = "DEPS")
load(":nhbazel/platform/broadcom/docker-gbsyncd-broncos.bzl", GBSYNCD_BRONCOS_DEPS = "DEPS")
load(":nhbazel/platform/broadcom/docker-gbsyncd-credo.bzl", GBSYNCD_CREDO_DEPS = "DEPS")
load(":nhbazel/platform/broadcom/docker-syncd-brcm-legacy-th.bzl", SYNCD_BRCM_LEGACY_TH_DEPS = "DEPS", SYNCD_BRCM_LEGACY_TH_FILES = "FILES")
load(":nhbazel/platform/broadcom/docker-syncd-brcm.bzl", SYNCD_BRCM_DEPS = "DEPS", SYNCD_BRCM_FILES = "FILES")
load(":nhbazel/platform/broadcom/platform-modules-accton.bzl", "PLATFORM_MODULES_ACCTON")
load(":nhbazel/platform/broadcom/platform-modules-arista.bzl", "PLATFORM_MODULES_ARISTA")
load(":nhbazel/platform/broadcom/platform-modules-cel.bzl", "PLATFORM_MODULES_CEL")
load(":nhbazel/platform/broadcom/platform-modules-dell.bzl", "PLATFORM_MODULES_DELL")
load(":nhbazel/platform/broadcom/platform-modules-nexthop.bzl", "PLATFORM_MODULES_NEXTHOP")
load(":nhbazel/platform/broadcom/platform-modules-nokia.bzl", "PLATFORM_MODULES_NOKIA")
load(":nhbazel/platform/broadcom/platform-modules-supermicro.bzl", "PLATFORM_MODULES_SUPERMICRO")
load(":nhbazel/platform/broadcom/sai-modules.bzl", "OPENNSL_MODULES", "OPENNSL_MODULES_DNX")
load(":nhbazel/platform/broadcom/saithrift.bzl", "SAITHRIFT")
load(":nhbazel/platform/pddf/platform-api-pddf-base.bzl", "PLATFORM_API_PDDF_BASE")
load(":nhbazel/platform/pddf/platform-modules-pddf.bzl", "PLATFORM_MODULES_PDDF")
load(":nhbazel/rules/bash.bzl", "BASH")
load(":nhbazel/rules/docker-shared.bzl", "APP_DOCKERS", "BASE_DOCKERS", "DBG", "DBG_AFTER", "DBG_MINIMAL_PLATFORMS", "DBG_PLATFORMS", "SHARED_SPECS")
load(":nhbazel/rules/docker-stp.bzl", STP_DEPS = "DEPS")
load(":nhbazel/rules/flashrom.bzl", "FLASHROM")
load(":nhbazel/rules/grub2.bzl", "GRUB2")
load(":nhbazel/rules/ifupdown2.bzl", "IFUPDOWN2")
load(":nhbazel/rules/initramfs-tools.bzl", "INITRAMFS_TOOLS")
load(":nhbazel/rules/kdump-tools.bzl", "KDUMP_TOOLS")
load(":nhbazel/rules/linux-kernel.bzl", "KERNEL_PREBUILT_TOKEN")
load(":nhbazel/rules/makedumpfile.bzl", "MAKEDUMPFILE")
load(":nhbazel/rules/monit.bzl", "MONIT")
load(":nhbazel/rules/nhcli.bzl", "NHCLI")
load(":nhbazel/rules/openssh.bzl", "OPENSSH")
load(":nhbazel/rules/patchbrd.bzl", "PATCHBRD")
load(":nhbazel/rules/patchbrd-examples.bzl", "PATCHBRD_EXAMPLES")
load(":nhbazel/rules/ptf-py3.bzl", "PTF")
load(":nhbazel/rules/radius.bzl", "RADIUS")
load(":nhbazel/rules/rasdaemon.bzl", "RASDAEMON")
load(":nhbazel/rules/sedutil.bzl", "SEDUTIL")
load(":nhbazel/rules/sonic-ctrmgrd-rs.bzl", "SONIC_CTRMGRD_RS")
load(":nhbazel/rules/sonic-ctrmgrd.bzl", "SONIC_CTRMGRD")
load(":nhbazel/rules/sonic-device-data.bzl", "SONIC_DEVICE_DATA")
load(":nhbazel/rules/sonic-host-services-data.bzl", "SONIC_HOST_SERVICES_DATA")
load(":nhbazel/rules/sonic-host-services-rs.bzl", "SONIC_HOST_SERVICES_RS")
load(":nhbazel/rules/sonic-host-services.bzl", "SONIC_HOST_SERVICES")
load(":nhbazel/rules/sonic-host-userd.bzl", "SONIC_HOST_USERD")
load(":nhbazel/rules/sonic-nettools.bzl", "SONIC_NETTOOLS")
load(":nhbazel/rules/sonic-utilities-data.bzl", "SONIC_UTILITIES_DATA")
load(":nhbazel/rules/sonic-ztp.bzl", "SONIC_ZTP")
load(":nhbazel/rules/supervisor.bzl", "SUPERVISOR")
load(":nhbazel/rules/syslog-counter.bzl", "SYSLOG_COUNTER")
load(":nhbazel/rules/system-health.bzl", "SYSTEM_HEALTH")
load(":nhbazel/rules/systemd-sonic-generator.bzl", "SYSTEMD_SONIC_GENERATOR")
load(":nhbazel/rules/systemd.bzl", "SYSTEMD")
load(":nhbazel/rules/tacacs.bzl", "TACACS")

# --- broadcom membership (host roots + image dockers), formerly the central *-artifacts tables ---
# broadcom is trixie-only (RELEASE_PLATFORMS).
_RELEASES = releases_for("broadcom")

# saithrift is NOT a genuine host package: its debs (libsaithrift-dev, saiserver) go only into
# the rpc syncd dockers (docker-syncd-brcm-{rpc,dnx-rpc}). So it is a host root -- built + staged,
# and (via its build_deps) keeping its sairedis co-producer broadcom-compatible -- ONLY when
# those rpc dockers are active (ACTIVE_DOCKERS). Deactivated (not deleted) when they are off:
# active_image() returns [] so SAITHRIFT drops out, it + sairedis go incompatible, and the image
# builds them inline. Re-activate by adding the rpc dockers to ACTIVE_DOCKERS.
_RPC_HOST_ROOTS = [SAITHRIFT] if active_image([":docker_syncd_brcm_rpc", ":docker_syncd_brcm_dnx_rpc"]) else []

# Host-rootfs staged packages: the closure staged into target/debs for the image (the image's
# fine-grained dockers stage their own debs). Adding a host deb = append here.
_BASE_HOST_ROOTS = [
    BASH,
    FLASHROM,
    GRUB2,
    IFUPDOWN2,
    INITRAMFS_TOOLS,
    KDUMP_TOOLS,
    MAKEDUMPFILE,
    MONIT,
    NHCLI,
    OPENNSL_MODULES,
    OPENNSL_MODULES_DNX,
    OPENSSH,
    PATCHBRD,
    PATCHBRD_EXAMPLES,
    PLATFORM_API_PDDF_BASE,
    PLATFORM_MODULES_ACCTON,
    PLATFORM_MODULES_ARISTA,
    PLATFORM_MODULES_CEL,
    PLATFORM_MODULES_DELL,
    PLATFORM_MODULES_NEXTHOP,
    PLATFORM_MODULES_NOKIA,
    PLATFORM_MODULES_PDDF,
    PLATFORM_MODULES_SUPERMICRO,
    PTF,
    RADIUS,
    RASDAEMON,
    SEDUTIL,
    SONIC_CTRMGRD,
    SONIC_CTRMGRD_RS,
    SONIC_DEVICE_DATA,
    SONIC_HOST_SERVICES,
    SONIC_HOST_SERVICES_DATA,
    SONIC_HOST_SERVICES_RS,
    SONIC_HOST_USERD,
    SONIC_NETTOOLS,
    SONIC_UTILITIES_DATA,
    SONIC_ZTP,
    SUPERVISOR,
    SYSLOG_COUNTER,
    SYSTEMD,
    SYSTEMD_SONIC_GENERATOR,
    SYSTEM_HEALTH,
    TACACS,
] + _RPC_HOST_ROOTS

# The fine-grained dockers broadcom's image pre-builds (shared base+app core + docker-stp + the
# vendor-SAI syncd containers). Consumed by sonic_image (docker_deps) and the assembler's compat().
# docker-stp is installed by the broadcom image (SONIC_INSTALL_DOCKER_IMAGES, rules/docker-stp.mk),
# so it belongs here too -- else it's vs-only (VS_IMAGE) and broadcom rebuilds it inline every .bin.
BROADCOM_IMAGE = BASE_DOCKERS + APP_DOCKERS + [
    ":docker_stp",
    ":docker_syncd_brcm",
    ":docker_syncd_brcm_dnx",
    ":docker_syncd_brcm_legacy_th",
    ":docker_gbsyncd_broncos",
    ":docker_gbsyncd_credo",
    ":docker_gbsyncd_agera2",
]

# Docker specs for the reroute-token walk = shared specs + broadcom's own IMAGE dockers. The
# post-build syncd-brcm-{dbg,rpc,dnx-rpc} are never image-reachable (nothing bases on them, and
# they're not in BROADCOM_IMAGE), so the walk never visits them -- omitted here.
_BROADCOM_SPECS = {
    ":docker_stp": struct(deps = STP_DEPS, base = ":docker_config_engine_trixie", release = "trixie"),
    ":docker_syncd_brcm": struct(deps = SYNCD_BRCM_DEPS, base = ":docker_config_engine_trixie", release = "trixie", files = SYNCD_BRCM_FILES),
    ":docker_syncd_brcm_dnx": struct(deps = SYNCD_BRCM_DNX_DEPS, base = ":docker_config_engine_trixie", release = "trixie", files = SYNCD_BRCM_DNX_FILES),
    ":docker_syncd_brcm_legacy_th": struct(deps = SYNCD_BRCM_LEGACY_TH_DEPS, base = ":docker_config_engine_trixie", release = "trixie", files = SYNCD_BRCM_LEGACY_TH_FILES),
    ":docker_gbsyncd_broncos": struct(deps = GBSYNCD_BRONCOS_DEPS, base = ":docker_config_engine_trixie", release = "trixie"),
    ":docker_gbsyncd_credo": struct(deps = GBSYNCD_CREDO_DEPS, base = ":docker_config_engine_trixie", release = "trixie"),
    ":docker_gbsyncd_agera2": struct(deps = GBSYNCD_AGERA2_DEPS, base = ":docker_config_engine_trixie", release = "trixie"),
}
DOCKER_SPEC = {k: v for d in [SHARED_SPECS, _BROADCOM_SPECS] for k, v in d.items()}

HOST_ROOTS = _BASE_HOST_ROOTS

def broadcom_prebuilt_tokens(compat = False):
    """The derived (deb, wheel, file) reroute token lists for broadcom (host-roots closure UNION its
    image dockers' closures) -- fed to the cross-platform manifest."""
    active = active_image(BROADCOM_IMAGE)
    kw = dict(host_token_filter = active_token, include_build_deps = compat)
    return struct(
        debs = platform_prebuilt_tokens(HOST_ROOTS, active, DOCKER_SPEC, "deb", _RELEASES, **kw),
        wheels = platform_prebuilt_tokens(HOST_ROOTS, active, DOCKER_SPEC, "wheel", _RELEASES, **kw),
        files = platform_prebuilt_tokens(HOST_ROOTS, active, DOCKER_SPEC, "file", _RELEASES, **kw),
        debs_by_release = platform_prebuilt_tokens(HOST_ROOTS, active, DOCKER_SPEC, "deb", _RELEASES, by_release = True, **kw),
        wheels_by_release = platform_prebuilt_tokens(HOST_ROOTS, active, DOCKER_SPEC, "wheel", _RELEASES, by_release = True, **kw),
        files_by_release = platform_prebuilt_tokens(HOST_ROOTS, active, DOCKER_SPEC, "file", _RELEASES, by_release = True, **kw),
    )

def broadcom_prebuilt_flag():
    """The NHBAZEL_PREBUILT_{DEBS,WHEELS,FILES} make-arg string for the broadcom image.

    KERNEL_PREBUILT_TOKEN is injected so the image make COPIES the staged kernel debs instead of
    recompiling them inline (LINUX_HEADERS has token=None, so it's not in the closure walk)."""
    t = broadcom_prebuilt_tokens()
    return bazel_prebuilt_make_arg(t.debs + [KERNEL_PREBUILT_TOKEN]) + bazel_prebuilt_wheels_make_arg(t.wheels) + bazel_prebuilt_files_make_arg(t.files)

def broadcom_artifacts():
    """Stage broadcom's host-roots closure (:sonic_broadcom_artifacts, consumed by the image)."""
    stage_host_roots("sonic_broadcom_artifacts", HOST_ROOTS, _RELEASES, token_filter = active_token)

# The image make's env prefix: the vendor-SAI mount (NH_LOCAL_SAI_PATH_*) + disable the
# libyang3-dev-done sequencing (broadcom stages the prebuilt libyang deb). Shared with the
# post-image dbg/rpc dockers, which must build in the image's exact context.
_IMAGE_ENV = "NH_LOCAL_SAI_PATH_XGS=\"/nhbroadcomsai/sonic-xgs\" NH_LOCAL_SAI_PATH_DNX=\"/nhbroadcomsai/sonic-dnx\" NH_DISABLE_LIBYANG3_DEV_DONE=y"

def broadcom_post_image():
    """The image context a post-image dbg/rpc docker (lib/post_image_docker.bzl) builds in.

    Used when the docker's parent is gated off by ACTIVE_DOCKERS: the image genrule per
    //sonic-buildimage:target variant (the ordering dep) and the image make's env prefix +
    reroute-token flag."""
    return struct(
        images = {t: ":" + cfg.name for t, cfg in _TARGETS.items()},
        env_prefix = _IMAGE_ENV,
        prebuilt = broadcom_prebuilt_flag(),
    )

# Per-target config: make target, output images, and log. "default" builds the ONIE .bin images;
# "aboot" the Arista Aboot .swi. Each builds a primary (broadcom) + dependent (broadcom-dnx) image.
# `srcs` = built files to copy out (image_srcs); `extra_make_vars` = appended to the make line.
# NOBOOKWORM=1: broadcom is trixie-only, but the top-level Makefile defaults NOBOOKWORM=0 so every
# build runs a bookworm stage first -- a no-op for broadcom (nothing bookworm-scoped) that only
# spins up sonic-slave-bookworm (+ a spurious non-fatal error). Skip it (vs does the same for
# vs_default).
_NO_BOOKWORM = "NOBOOKWORM=1"

_TARGETS = {
    "default": struct(
        name = "broadcom_default",
        make_target = "target/sonic-broadcom.bin",
        srcs = ["target/sonic-broadcom.bin", "target/sonic-broadcom-dnx.bin"],
        extra_make_vars = _NO_BOOKWORM,
        log = "sonic-broadcom-bin.log",
    ),
    "aboot": struct(
        name = "broadcom_aboot",
        make_target = "target/sonic-aboot-broadcom.swi",
        srcs = ["target/sonic-aboot-broadcom.swi", "target/sonic-aboot-broadcom-dnx.swi"],
        extra_make_vars = _NO_BOOKWORM,
        log = "sonic-aboot-broadcom-swi.log",
    ),
    # NOTE: no "debug" target. A debug image is the default image built with
    # INSTALL_DEBUG_TOOLS=y, which is a build FLAVOR, not a separate target:
    # `builder.py --debug` injects INSTALL_DEBUG_TOOLS into the image make (and a
    # `--config=debug` can do the same for a bare bazel build). See design.md §7.4.
}

def broadcom_image(target = "default", debug = False):
    """Generate a genrule that builds SONiC Broadcom images with Bazel-built SAI.

    Args:
        target: "default" for the ONIE installer .bin images
            (`//sonic-buildimage:broadcom_default`, alias `:broadcom`, producing sonic-broadcom.bin and
            sonic-broadcom-dnx.bin); "aboot" for the Arista Aboot .swi images
            (`//sonic-buildimage:broadcom_aboot`, producing
            sonic-aboot-broadcom.swi and sonic-aboot-broadcom-dnx.swi). A debug image is
            not a separate target -- it is the default built with INSTALL_DEBUG_TOOLS=y
            (the `--config=debug` / `builder.py --debug` flavor; see design.md §7.4).
    """
    if target not in _TARGETS:
        fail("broadcom_image: target must be one of {}, got {}".format(
            _TARGETS.keys(),
            target,
        ))
    cfg = _TARGETS[target]

    return sonic_image(
        name = cfg.name,
        make_target = cfg.make_target,
        # Two outputs (broadcom + broadcom-dnx): each cp'd to a derived Bazel out.
        image_srcs = cfg.srcs,
        platform = ["broadcom"],
        # Membership passed explicitly (Stage 4): the image's fine-grained dockers (active view --
        # ACTIVE_DOCKERS-gated) + the derived reroute-token flag, from broadcom's own lists.
        docker_deps = active_staged(BROADCOM_IMAGE),
        prebuilt = broadcom_prebuilt_flag(),
        # Scope to (platform=broadcom AND target=<this variant>). A `//sonic-buildimage:all`
        # build resolves to exactly one image variant: target=default -> the .bin, target=aboot
        # -> the .swi. aboot is thus kept out of a default :all build (target defaults to
        # "default"), and stays buildable via --//sonic-buildimage:target=aboot.
        target = target,
        log = cfg.log,
        banner = "SONiC Broadcom image with Bazel-built SAI",
        # SONIC_DPKG_CACHE_METHOD=none is unconditional in the template.
        env_prefix = _IMAGE_ENV,
        extra_make_vars = cfg.extra_make_vars,
        # Vendor SAI (libsaibcm XGS + DNX): staged into target/debs by stage_sai
        # (:sai_trixie_deb_staged, nhbazel/platform/broadcom/sai.bzl, which owns the
        # //nhbroadcomsai deb-file deps); also depend on the SAI build targets so the full SAI
        # is built. The syncd/saithrift genrules reuse that same staging copy.
        # Point at the _trixie build targets, not the unsuffixed ones (debian_release=None ->
        # downloaded bookworm headers): this trixie image installs the trixie SAI debs built
        # against local trixie headers, so the unsuffixed targets forced a redundant SAI build.
        sai_srcs = [
            "//nhbroadcomsai:sonic_xgs_trixie_sai",
            "//nhbroadcomsai:sonic_dnx_trixie_sai",
            # Populate /nhbroadcomsai/sonic-{xgs,dnx} with the versioned vendor SAI debs (rw mount,
            # Makefile.work) so an INLINE docker-syncd-brcm build (ACTIVE_DOCKERS off) -- whose
            # SONiC make rule copies from NH_LOCAL_SAI_PATH_* -- finds them, not just the Bazel
            # docker path. sai_staged is local/no-cache, so it runs even when the SAI build cache-hits.
            "//nhbroadcomsai:sonic_xgs_trixie_sai_staged",
            "//nhbroadcomsai:sonic_dnx_trixie_sai_staged",
            ":sai_trixie_deb_staged",
        ],
        # Convenience alias (design.md §7.1): `bazel build //sonic-buildimage:broadcom` maps to
        # the default ONIE installer image. Only for the default (non-debug) target.
        bazel_alias = "broadcom" if target == "default" else None,
        # Debug flavor -> broadcom_<target>_debug (INSTALL_DEBUG_TOOLS=y baked in).
        debug = debug,
    )

def _aggregate_dockers(name, dockers, lane_tags = []):
    """Thin genrule aggregator: `bazel build //...:<name>` builds all `dockers` (its
    sentinel deps). Used for the broadcom_syncd_rpc / broadcom_debug_minimal /
    broadcom_dbg_full groups (convenience roll-ups; the ci-pr / ci-te-candidate lanes select
    the dockers by tag, not via these). The rpc members are first-class docker_image()s in
    their own rule files; the -dbg members are table-driven (broadcom_dbg_dockers) since
    they are pure parent derivations. Either way each carries its own base/content-invalidation.

    lane_tags: extra tags carrying the aggregate's LANE (e.g. only-for-nightly). Aggregates are
    not-for-ci, which the ci-pr/ci-te-candidate lanes deliberately do NOT drop (the image/docker
    genrules are not-for-ci and must build). So an aggregate that should NOT be in ci-pr -- like
    broadcom_dbg_full, whose only-for-nightly dbg members are the ci-pr->ci-te delta -- must
    ALSO carry only-for-nightly, or ci-pr (:all pattern) pulls all its dbg deps (a dep bypasses
    the pattern tag filter that already drops the individual only-for-nightly dbg)."""
    native.genrule(
        name = name,
        visibility = ["//visibility:public"],
        srcs = dockers,
        outs = [name + ".ok"],
        cmd = "echo ok > \"$(location " + name + ".ok)\"",
        tags = ["not-for-ci", "no-sandbox", "no-remote-cache"] + lane_tags,
        local = True,
    )

def _dbg_docker(stem, release, minimal, images, post_image, platform = ["broadcom", "vs"], after = []):
    """One -dbg derivation of docker `stem` on `platform`, built per the ACTIVE_DOCKERS dial.

    INSTALL_DEBUG_TOOLS=y, FROM the non-dbg parent; returns the label the aggregates depend on.
    `after` orders the post-image make (post_image_docker).

    Parent ACTIVE (Bazel-built + staged): a docker_image() is_extra genrule -- base=:docker_<stem>
    makes its transitive base-context closure inherit the parent's ENTIRE closure (a source change
    to any dep rebuilds the -dbg; the parent's staging already put the -dbgsym debs in
    target/debs), and the per-platform gate (docker.bzl) builds it behind the RIGHT platform's
    image dockers so it overlaps the .bin assembly.

    Parent INACTIVE (built inline by the image make): a post_image_docker() genrule ordered after
    the platform's image, running the same make in the image's reroute context. docker_image()
    would be incompatible here (its base deps are), the lane would skip the -dbg, and builder.py's
    plain post-build make would rebuild the parent chain from source."""
    tags = ["only-for-ci"] if minimal else ["only-for-nightly"]
    parent = ":" + stem.replace("-", "_")

    # Only an image docker can be active; any other parent is always built inline by the image make.
    if parent in active_image(BROADCOM_IMAGE):
        return docker_image(
            stem + "-dbg",
            release,
            base = parent,
            extra_make_vars = "INSTALL_DEBUG_TOOLS=y",
            is_extra = True,
            extra_tags = tags,
            platform = platform,
            images = images,
        )
    return post_image_docker(
        stem + "-dbg",
        release,
        parent = stem,
        platform = platform,
        post_image = post_image,
        extra_make_vars = "INSTALL_DEBUG_TOOLS=y",
        extra_tags = tags,
        after = after,
    )

# Broadcom-only -dbg dockers that install syncd. The rpc makes rebuild syncd with the rpc profile
# in the shared tree, so these run after both of them (rpc is only-for-ci, so ci-pr pulls in nothing).
_BROADCOM_SYNCD_DBG = [
    "docker-syncd-brcm-legacy-th",
    "docker-gbsyncd-broncos",
    "docker-gbsyncd-agera2",
    "docker-gbsyncd-credo",
]
_AFTER_SYNCD_RPC = [":docker_syncd_brcm_rpc", ":docker_syncd_brcm_dnx_rpc"]

def broadcom_dbg_dockers(images, post_image):
    """Define every broadcom -dbg docker ONCE, then build the minimal (ci-pr) and full
    (ci-te-candidate) aggregates. Membership (stem/release/minimal) is the shared DBG list
    (nhbazel/rules/docker-shared.bzl); each row is a derivation of its parent app docker, built
    one of two ways per the ACTIVE_DOCKERS dial (_dbg_docker). The stems are the docker IMAGE
    target names (docker_image() first arg), NOT the rules/docker-<x>.mk filenames (several
    differ). The broadcom-only rows (_BROADCOM_SYNCD_DBG) join the full aggregate.
    syncd-brcm-dbg and syncd-brcm-dnx-dbg keep their own files (vendor SAI); syncd-brcm-dbg is in
    both aggregates. Minimal (ci-pr) vs ci-te is the only-for-ci / only-for-nightly tag (design.md
    §7.4), from the row's `minimal`. `post_image` is the per-platform image context
    (BUILD.bazel's map of <p>_post_image()) the inactive-parent path builds in."""
    full = []
    minimal = []
    for (stem, release, is_minimal) in DBG:
        platform = DBG_MINIMAL_PLATFORMS if is_minimal else DBG_PLATFORMS
        label = _dbg_docker(stem, release, is_minimal, images, post_image, platform = platform, after = DBG_AFTER.get(stem, []))
        full.append(label)
        if is_minimal:
            minimal.append(label)
    for stem in _BROADCOM_SYNCD_DBG:
        full.append(_dbg_docker(stem, "trixie", False, images, post_image, platform = ["broadcom"], after = _AFTER_SYNCD_RPC))
    full.append(docker_syncd_brcm_dnx_dbg(images = images, post_image = post_image, after = _AFTER_SYNCD_RPC))
    syncd_dbg = docker_syncd_brcm_dbg(images = images, post_image = post_image)
    full.append(syncd_dbg)
    minimal.append(syncd_dbg)

    # Aggregators depend on the labels the factories return: the _staged copy step for a
    # docker_image() member, the genrule itself for a post_image_docker() one (no copy step).
    _aggregate_dockers("broadcom_debug_minimal", minimal)

    # only-for-nightly: the full dbg set is the ci-pr->ci-te delta, so ci-pr's :all must NOT
    # pull it (else all only-for-nightly dbg build in PRs -- ~24 extra dbg dockers).
    _aggregate_dockers("broadcom_dbg_full", full, lane_tags = ["only-for-nightly"])

def broadcom_rpc_dockers(images, post_image):
    """Broadcom syncd RPC docker set (XGS + DNX) -- each in its own rule file (ENABLE_SYNCD_RPC=y),
    derived FROM docker-syncd-brcm{,-dnx}: a docker_image() overlapping the .bin assembly when the
    parent is active, else a post_image_docker() after the image (see _dbg_docker). Tagged
    only-for-ci (built in ci-pr + ci-te) inside their rule files. Aggregate membership is the
    labels the factories return."""
    rpc = [
        docker_syncd_brcm_rpc(images = images, post_image = post_image),
        docker_syncd_brcm_dnx_rpc(images = images, post_image = post_image),
    ]
    _aggregate_dockers("broadcom_syncd_rpc", rpc)
