"""Build + cache of grub2's debs. Mirrors rules/grub2.mk. trixie-only."""

load(":nhbazel/lib/closure.bzl", "pkg")
load(":nhbazel/lib/constants.bzl", "GRUB2_RELEASE")
load(":nhbazel/lib/deb.bzl", "build_deb", "stage_deb")
load(":nhbazel/lib/mk_utils.bzl", "read_mk_version")
load(":nhbazel/lib/prebuilt_tokens.bzl", "active_scope_of")

_DEPS = []

def build_grub2(debian_release = GRUB2_RELEASE, order_after = None, active = None):
    r = debian_release
    vsh = "    VER=" + read_mk_version("GRUB2_VERSION", "grub2.mk")

    # Only the in-tree files: the build clones Debian's packaging into src/grub2/grub2/.
    build_deb(
        "grub2",
        ["rules/grub2.mk"],
        ["src/grub2/Makefile", "src/grub2/debian-patches/**"],
        r,
        order_after,
        vsh,
        "target/debs/" + r + "/grub2-common_$${VER}_$${ARCH}.deb",
        "grub*_$${VER}_$${ARCH}.deb",
        deps = _DEPS,
        active_scope = active_scope_of(GRUB2, active),
    )

def stage_grub2(debian_release = GRUB2_RELEASE, name = "broadcom"):
    stage_deb("grub2", debian_release, name)

GRUB2 = pkg(
    name = "grub2",
    token = "grub2",
    kind = "deb",
    copy_fn = stage_grub2,
    deps = _DEPS,
    releases = (GRUB2_RELEASE,),
)
