"""VS image build macros: the plain `vs_default` image + the VS-BCMSIM sim variants."""

load(":nhbazel/lib/active_rollout.bzl", "active_image", "active_staged", "active_token")
load(":nhbazel/lib/constants.bzl", "releases_for")
load(":nhbazel/lib/host_staging.bzl", "stage_host_roots")
load(":nhbazel/lib/image.bzl", "sonic_image")
load(":nhbazel/lib/prebuilt_tokens.bzl", "platform_prebuilt_tokens")
load(":nhbazel/lib/release_utils.bzl", "bazel_prebuilt_files_make_arg", "bazel_prebuilt_make_arg", "bazel_prebuilt_wheels_make_arg")
load(":nhbazel/platform/pddf/platform-api-pddf-base.bzl", "PLATFORM_API_PDDF_BASE")
load(":nhbazel/platform/vs/docker-dash-engine.bzl", DASH_ENGINE_DEPS = "DEPS")
load(":nhbazel/platform/vs/docker-gbsyncd-vs.bzl", "docker_gbsyncd_vs")
load(":nhbazel/platform/vs/docker-ptf.bzl", "docker_ptf")
load(":nhbazel/platform/vs/docker-sonic-vs.bzl", "docker_sonic_vs")
load(":nhbazel/platform/vs/docker-syncd-vs.bzl", "docker_syncd_vs")
load(":nhbazel/platform/vs/sai-bcmsim.bzl", "stage_sai_bcmsim")
load(":nhbazel/platform/vs/sims.bzl", "VS_SIMS")
load(":nhbazel/rules/bash.bzl", "BASH")
load(":nhbazel/rules/docker-disco.bzl", "docker_disco")
load(":nhbazel/rules/docker-shared.bzl", "APP_DOCKERS", "BASE_DOCKERS", "SHARED_SPECS")
load(":nhbazel/rules/docker-stp.bzl", STP_DEPS = "DEPS")
load(":nhbazel/rules/grub2.bzl", "GRUB2")
load(":nhbazel/rules/ifupdown2.bzl", "IFUPDOWN2")
load(":nhbazel/rules/initramfs-tools.bzl", "INITRAMFS_TOOLS")
load(":nhbazel/rules/kdump-tools.bzl", "KDUMP_TOOLS")
load(":nhbazel/rules/linux-kernel.bzl", "KERNEL_PREBUILT_TOKEN")
load(":nhbazel/rules/makedumpfile.bzl", "MAKEDUMPFILE")
load(":nhbazel/rules/monit.bzl", "MONIT")
load(":nhbazel/rules/nhcli.bzl", "NHCLI")
load(":nhbazel/rules/openssh.bzl", "OPENSSH")
load(":nhbazel/rules/ptf-py3.bzl", "PTF")
load(":nhbazel/rules/radius.bzl", "RADIUS")
load(":nhbazel/rules/rasdaemon.bzl", "RASDAEMON")
load(":nhbazel/rules/sedutil.bzl", "SEDUTIL")
load(":nhbazel/rules/snmpd.bzl", "SNMPD")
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
load(":nhbazel/rules/syslog-counter.bzl", "SYSLOG_COUNTER")
load(":nhbazel/rules/system-health.bzl", "SYSTEM_HEALTH")
load(":nhbazel/rules/systemd-sonic-generator.bzl", "SYSTEMD_SONIC_GENERATOR")
load(":nhbazel/rules/systemd.bzl", "SYSTEMD")
load(":nhbazel/rules/tacacs.bzl", "TACACS")

# vs is amd64 and builds both bookworm + trixie closures (RELEASE_PLATFORMS): the image chain is
# trixie, but bookworm is still needed for the bookworm-only host roots (snmpd, built from source
# only on bookworm -- rules/snmpd.mk). (docker-ptf moved to trixie in upstream #27889, so it is no
# longer a bookworm reason.) Derived, not hand-kept: RELEASE_PLATFORMS is the one source.
RELEASES = releases_for("vs")

# NOBOOKWORM=1: like broadcom, the vs_default image chain is trixie-only, but the top-level Makefile
# defaults NOBOOKWORM=0 so every build runs a bookworm stage first -- a no-op for vs_default ("make:
# Nothing to be done for 'bookworm'"), since snmpd and the other bookworm host roots are Bazel-staged
# and copied into the trixie image via the reroute, not built by this make stage. The bookworm
# closure above is unaffected (docker_ptf keeps building it); this only drops the redundant stage.
NO_BOOKWORM = "NOBOOKWORM=1"

# Host-rootfs staged packages. Adding a host deb = append here.
HOST_ROOTS = [
    BASH,
    GRUB2,
    IFUPDOWN2,
    INITRAMFS_TOOLS,
    KDUMP_TOOLS,
    MAKEDUMPFILE,
    MONIT,
    NHCLI,
    OPENSSH,
    PLATFORM_API_PDDF_BASE,
    PTF,
    RADIUS,
    RASDAEMON,
    SEDUTIL,
    SNMPD,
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
    SYSLOG_COUNTER,
    SYSTEMD,
    SYSTEMD_SONIC_GENERATOR,
    SYSTEM_HEALTH,
    TACACS,
]

# The fine-grained dockers vs's image pre-builds: the shared trixie base DAG + the shared app set
# + vs-only docker-stp / docker-dash-engine. (The vs_default software-SAI syncd + gbsyncd dockers
# are added per-image via extra_srcs, not here.)
# VS_SHARED_IMAGE is the part defined under rules/, which vpp ships too. docker-dash-engine is
# defined by platform/vs, so only vs has a make rule for it.
VS_SHARED_IMAGE = BASE_DOCKERS + APP_DOCKERS + [":docker_stp"]
VS_IMAGE = VS_SHARED_IMAGE + [":docker_dash_engine"]

# Docker specs for the token walk = shared specs + vs's own IMAGE dockers (stp, dash-engine). The
# vs extras (ptf, sonic-vs, gbsyncd-vs, syncd-vs, syncd-bcmsim) are not image-reachable, so the
# walk never visits them -- omitted here.
_VS_SPECS = {
    ":docker_stp": struct(deps = STP_DEPS, base = ":docker_config_engine_trixie", release = "trixie"),
    ":docker_dash_engine": struct(deps = DASH_ENGINE_DEPS, base = None, release = "trixie"),
}
DOCKER_SPEC = {k: v for d in [SHARED_SPECS, _VS_SPECS] for k, v in d.items()}

def vs_prebuilt_tokens(compat = False, releases = RELEASES, host_roots = HOST_ROOTS, image = VS_IMAGE):
    """The derived (deb, wheel, file) reroute token lists for vs (host-roots closure UNION its image
    dockers' closures, over `releases` -- vs's own by default; vpp delegates here with its own
    release list, host roots and image so the walk follows the delegating platform's membership)."""
    active = active_image(image)
    kw = dict(host_token_filter = active_token, include_build_deps = compat)
    return struct(
        debs = platform_prebuilt_tokens(host_roots, active, DOCKER_SPEC, "deb", releases, **kw),
        wheels = platform_prebuilt_tokens(host_roots, active, DOCKER_SPEC, "wheel", releases, **kw),
        files = platform_prebuilt_tokens(host_roots, active, DOCKER_SPEC, "file", releases, **kw),
        debs_by_release = platform_prebuilt_tokens(host_roots, active, DOCKER_SPEC, "deb", releases, by_release = True, **kw),
        wheels_by_release = platform_prebuilt_tokens(host_roots, active, DOCKER_SPEC, "wheel", releases, by_release = True, **kw),
        files_by_release = platform_prebuilt_tokens(host_roots, active, DOCKER_SPEC, "file", releases, by_release = True, **kw),
    )

def vs_prebuilt_flag(sim = False, releases = RELEASES, host_roots = HOST_ROOTS, image = VS_IMAGE):
    """The NHBAZEL_PREBUILT_{DEBS,WHEELS,FILES} make-arg string for the vs images.

    KERNEL_PREBUILT_TOKEN is injected so the image make COPIES the staged kernel debs instead of
    recompiling them inline (LINUX_HEADERS has token=None, so it's not in the closure walk).

    sim=True (bcmsim variants only): also inject the "syncd" token so the image make COPIES the
    Bazel-built+staged syncd (compiled against the bcmsim SAI, target-scoped) instead of building
    it inline in the shared src/sonic-sairedis tree. Not added for vs_default (which installs the
    software-SAI syncd_vs, has no $(SYNCD) rule, and would find no staged syncd to copy)."""
    t = vs_prebuilt_tokens(releases = releases, host_roots = host_roots, image = image)
    debs = t.debs + [KERNEL_PREBUILT_TOKEN]
    if sim and active_token("syncd"):
        debs = debs + ["syncd"]
    return bazel_prebuilt_make_arg(debs) + bazel_prebuilt_wheels_make_arg(t.wheels) + bazel_prebuilt_files_make_arg(t.files)

def vs_artifacts():
    """Stage vs's host-roots closure (:sonic_vs_artifacts, consumed by the vs images)."""
    stage_host_roots("sonic_vs_artifacts", HOST_ROOTS, RELEASES, token_filter = active_token)

# vs_default's image-make env prefix: vs stages the prebuilt libyang deb like broadcom/generic, so
# the libyang3-dev-done sequencing is unnecessary. Shared with the post-image dockers.
DEFAULT_IMAGE_ENV = "NH_DISABLE_LIBYANG3_DEV_DONE=y"

def vs_post_image():
    """The image context a post-image docker (lib/post_image_docker.bzl: the -dbg set and
    docker-sonic-vs) builds in on vs when its parent is gated off by ACTIVE_DOCKERS: vs_default
    only -- the bcm* SIM variants build no post-image dockers (their syncd-bcmsim closure has no
    libsaivs-dev; builder.py skips them too)."""
    return struct(
        images = {"default": ":vs_default"},
        env_prefix = DEFAULT_IMAGE_ENV,
        prebuilt = vs_prebuilt_flag(),
    )

def vs_bcmsim(sim_chip, chip_family, debug = False):
    """Generate a `vs_bcm<sim_chip>` genrule producing sonic-vs.img.gz with BCMSIM SAI.

    Wraps `make SIM=BCM<chip> target/sonic-vs.img.gz` and consumes
    //nhbroadcomsai:sonic_<chip_family>_trixie_bcmsim_sai for the SAI debs. Built under
    //sonic-buildimage:platform=vs (builder.py passes --//…:platform=vs for sim builds), so
    :sonic_configure -> `make configure PLATFORM=vs` and the bcmsim SAI dep configures vs.

    docker-syncd-bcmsim is NOT fine-grained: the image make builds it INLINE (SIM= drives the
    top-level Makefile's fetch_bcmsim_tarballs.sh + SIM/SAI/rpc orchestration, too SIM-coupled to
    replicate in Bazel for a caching win only on the non-critical BCMSIM lane). Shared vs dockers
    stay fine-grained.

    Args:
        sim_chip: chip number, e.g. "78914" (no "BCM" prefix).
        chip_family: SAI chip family supplying BCMSIM debs (e.g. "xgs").
    """
    target_name = "vs_bcm" + sim_chip

    # Fine-grained bcmsim SAI staging: stage_sai_bcmsim stages the SAI debs into target/debs
    # (replacing the old inline cp), which the image make's SONIC_COPY_DEBS installs. The SAI
    # source (for sai-bcmsim.mk version detection) is synced by the sai_target dep.
    staged_sai = stage_sai_bcmsim(debian_release = "trixie", chip_family = chip_family)
    sai_target = "//nhbroadcomsai:sonic_" + chip_family + "_trixie_bcmsim_sai"

    return sonic_image(
        name = target_name,
        make_target = "target/sonic-vs.img.gz",
        image_srcs = ["target/sonic-vs.img.gz"],
        platform = ["vs"],
        # vs image dockers + derived prebuilt flag. sim=True injects the "syncd" token so the image
        # COPIES the Bazel-built+staged syncd (bcmsim-SAI-linked, target-scoped) instead of building
        # it inline -- the inline build is thereby rerouted out, so it can't race the fine-grained
        # one on src/sonic-sairedis. (docker-syncd-bcmsim itself still builds inline in Phase A.)
        docker_deps = active_staged(VS_IMAGE),
        prebuilt = vs_prebuilt_flag(sim = True),
        # (platform=vs AND target=bcm<chip>) so a `//sonic-buildimage:all` build resolves to
        # exactly this SIM variant when --//…:target=bcm<chip> is set -- not every vs_bcm*.
        target = "bcm" + sim_chip,
        log = "sonic-" + target_name + "-img.log",
        banner = "SONiC VS-BCMSIM image (SIM=BCM" + sim_chip + ")",
        # BCMSIM builds the vendor SAI from //nhbroadcomsai source (like broadcom), so point
        # BOTH NH_LOCAL_SAI_PATH_XGS/DNX at the bind-mounted submodule -- this makes
        # sai-bcmsim.mk take SONIC_COPY_DEBS from the local (Bazel-staged) SAI instead of
        # downloading the BCMSIM SAI from S3. Set only for the SIM variants.
        # NH_DISABLE_LIBYANG3_DEV_DONE=y: vs stages the prebuilt libyang deb like broadcom/
        # generic, so the libyang3-dev-done sequencing is unnecessary. SONIC_DPKG_CACHE_METHOD=
        # none is unconditional in the template.
        env_prefix = 'NH_LOCAL_SAI_PATH_XGS="/nhbroadcomsai/sonic-xgs" NH_LOCAL_SAI_PATH_DNX="/nhbroadcomsai/sonic-dnx" NH_DISABLE_LIBYANG3_DEV_DONE=y',
        extra_make_vars = "SIM=BCM" + sim_chip + " " + NO_BOOKWORM,
        # bcmsim SAI debs (staged) + the SAI source sync.
        sai_srcs = [sai_target, staged_sai],
        # Bazel-built+staged syncd (bcmsim-SAI-linked) so the "syncd" reroute token has a staged deb
        # to COPY -- moves the ~242s inline syncd compile into a cacheable Bazel action. Gated on the
        # dial: only when "syncd" is active (else syncd builds inline and this dep would drag in
        # syncd_trixie_deb whose own deps -- swss-common etc. -- are inactive/incompatible).
        extra_srcs = [":syncd_trixie_deb_staged"] if active_token("syncd") else [],
        # Recreate the base kvm platform_asic upstream #21188 now generates in the (separately
        # built) sonic-device-data deb, else the kvm-ONIE self-install is rejected.
        gen_vs_platform_asic = True,
        # Debug flavor -> vs_bcm<chip>_debug (INSTALL_DEBUG_TOOLS=y baked in).
        debug = debug,
    )

def vs_default_image(debug = False):
    """The plain software-SAI vs image (`:vs_default`, or `:vs_default_debug` when debug)."""
    return sonic_image(
        name = "vs_default",
        make_target = "target/sonic-vs.img.gz",
        image_srcs = ["target/sonic-vs.img.gz"],
        platform = ["vs"],
        docker_deps = active_staged(VS_IMAGE),
        prebuilt = vs_prebuilt_flag(),
        # (platform=vs AND target=default) -> the plain software-SAI vs image; a
        # `//sonic-buildimage:all --//…:platform=vs` build (target defaults to "default")
        # resolves here, not to the bcm* SIM variants.
        target = "default",
        log = "sonic-vs-default-img.log",
        banner = "SONiC VS image",
        # No SIM=, no vendor SAI.
        extra_make_vars = NO_BOOKWORM,
        # (SONIC_DPKG_CACHE_METHOD=none is unconditional in the template.)
        env_prefix = DEFAULT_IMAGE_ENV,
        # The fine-grained software-SAI syncd + gbsyncd dockers (target=default-scoped, so safe
        # only on vs_default -- the bcm* sims install the inline docker-syncd-bcmsim). Pre-building
        # their .gz here makes the vs_default make load them instead of rebuilding inline. Gated by
        # active_image (like docker_deps) so the ACTIVE_DOCKERS dial drops them too -- else an
        # ACTIVE_DOCKERS that excludes them (e.g. the [] kill switch) leaves them as hard deps of
        # vs_default while their base docker_config_engine_trixie goes incompatible.
        extra_srcs = active_staged([":docker_syncd_vs", ":docker_gbsyncd_vs"]),
        # Recreate the base kvm platform_asic upstream #21188 now generates in the (separately
        # built) sonic-device-data deb, else the kvm-ONIE self-install is rejected.
        gen_vs_platform_asic = True,
        # Debug flavor -> vs_default_debug (INSTALL_DEBUG_TOOLS=y baked in).
        debug = debug,
    )

def vs_targets(post_image):
    """The vs targets: `:vs_default` (the plain VS image, sonic-vs.img.gz, no SIM) plus the vs
    platform-extra dockers `:docker_ptf` / `:docker_sonic_vs` (defined in their rule files,
    tagged only-for-nightly / only-for-ci) and the BCMSIM SIM variants (one per VS_SIMS chip).

    Dev builds `:vs_default` (with --//…:platform=vs). The image relies on `.platform` from
    :sonic_configure and does NOT pass PLATFORM= on the make line. No vendor SAI: the plain vs
    image uses the software libsaivs, built from source.

    `post_image` is the per-platform image context (BUILD.bazel's map of <p>_post_image()) that
    docker-sonic-vs builds in when its base is gated off by ACTIVE_DOCKERS.
    """

    # :vs_default + :vs_default_debug (INSTALL_DEBUG_TOOLS=y baked in).
    vs_default_image()
    vs_default_image(debug = True)

    # The vs platform-extra dockers (their own rule files carry the tags + platform=["vs"]).
    docker_ptf()
    docker_sonic_vs(post_image = post_image)

    # The software-SAI syncd + gbsyncd dockers for vs_default (scoped platform=vs AND
    # target=default; see docker-syncd-vs.bzl / docker-gbsyncd-vs.bzl). Their base
    # (docker_config_engine_trixie) is declared earlier in BUILD.bazel, before vs_targets() runs.
    docker_syncd_vs()
    docker_gbsyncd_vs()

    # The BCMSIM SIM image variants, one per registered SIM chip (single source of truth:
    # platform/vs/sims.bzl). Each emits vs_bcm<chip> + vs_bcm<chip>_debug (docker-syncd-bcmsim
    # builds inline).
    for sim in VS_SIMS:
        vs_bcmsim(sim_chip = sim.chip, chip_family = sim.family)
        vs_bcmsim(sim_chip = sim.chip, chip_family = sim.family, debug = True)

    # docker-disco: the vs host rootfs as a systemd + docker-in-docker container image, repacked
    # from each image's sonic-vs.bin. Additional build task only (only-for-nightly), one flavor per
    # image -- :vs_default -> docker-disco.gz, each :vs_bcm<chip> -> docker-disco-bcm<chip>.gz. NOT
    # in the ACTIVE_DOCKERS dial: nothing in the image depends on it (standalone artifact).
    docker_disco(image_target = ":vs_default")
    for sim in VS_SIMS:
        docker_disco(image_target = ":vs_bcm" + sim.chip, sim_chip = sim.chip)
