# Converting a SONiC `.mk` to a Bazel `.bzl`

The practical recipe. For the *why* (closure model, the gate, races) see `design.md` —
which also covers the two image-layer templates: `docker_image()` (`lib/docker.bzl`) in
§11 and the `sonic_image()` installer image (`lib/image.bzl`) in §12.

## The idea

Each upstream `rules/<name>.mk` (or `platform/<plat>/<name>.mk`) gets a 1:1
`nhbazel/rules/<name>.bzl` that does three things:

1. `build_<stem>()` — shells `make` in the slave to build the artifact and stage it.
2. `stage_<stem>()` — copies the staged artifact into `target/`.
3. `<STEM> = pkg(...)` — a closure value recording identity + deps so consumers
   (packages, dockers, the image) can depend on it.

A one-line reroute in `rules/nh-bazel-prebuilt` then tells SONiC's `make` to install the staged
artifact instead of rebuilding it (upstream `.mk` stay untouched). Three kinds share one shape:
**deb**, **wheel**, **docker** (only the template differs).

| kind | build | stage | template |
|---|---|---|---|
| deb | `build_deb` | `stage_deb` | `lib/deb.bzl` |
| wheel | `build_wheel` | `stage_wheel` | `lib/wheel.bzl` |
| docker | `docker_image` | — (the docker *is* the artifact) | `lib/docker.bzl` |

## Naming

- **stem** = the gate token normalized `-`→`_` (`sonic-stp` → `sonic_stp`). It is the
  `pkg(name=)`, the fn stems, and the target stems. Usually `stem == the .mk short name`.
- Targets: build `<stem>_<release>_<kind>`, staged copy `<stem>_<release>_<kind>_staged`.
- Constant `UPPER(stem)`; fns `build_<stem>` / `stage_<stem>`.

## A. Deb package

**1. Read the `.mk`.** Note the package var + `_SRC_PATH` (source tree), the gate token
(the string in `$(filter <tok>,$(NHBAZEL_PREBUILT_DEBS))`), the deb target filename(s),
`_DEPENDS`/`_DEBS_DEPENDS`/`_WHEEL_DEPENDS` (build deps), `_RDEPENDS` (runtime deps), and
any `add_derived_package` (extra debs from the same source — one `pkg()` covers them).

**2. Map deps → `pkg()` constants**, at source-package level (a `LIBYANG_CPP` build dep
maps to the `LIBYANG` pkg, since the pkg stages the whole deb family).

**3. Write `nhbazel/rules/<name>.bzl`** (from `sonic-nettools.bzl`):

```python
load(":nhbazel/lib/closure.bzl", "pkg")
load(":nhbazel/lib/deb.bzl", "build_deb", "stage_deb")
load(":nhbazel/lib/mk_utils.bzl", "read_mk_version")
load(":nhbazel/lib/prebuilt_tokens.bzl", "active_scope_of")
# load(":nhbazel/rules/<dep>.bzl", "<DEP>")   # one per build/runtime dep

_DEPS = []   # direct build-dep closures; empty for a leaf

def build_sonic_nettools(debian_release, order_after = None, active = None):
    r = debian_release
    vsh = "    NV=" + read_mk_version("SONIC_NETTOOLS_VERSION", "sonic-nettools.mk")
    build_deb(
        "sonic_nettools",                        # stem
        ["rules/sonic-nettools.mk"],             # mk_srcs (reactivity)
        ["src/sonic-nettools/**"],               # glob_dirs (source tree)
        r, order_after, vsh,
        "target/debs/" + r + "/sonic-nettools_$${NV}_$${ARCH}.deb",  # deb_targets (make goals)
        "sonic-nettools*_$${NV}_*.deb",                              # collect_pats (tarball globs)
        deps = _DEPS,
        active_scope = active_scope_of(SONIC_NETTOOLS, active),
    )

def stage_sonic_nettools(debian_release, name = "broadcom"):
    stage_deb("sonic_nettools", debian_release, name)

SONIC_NETTOOLS = pkg(
    name = "sonic_nettools",                     # = stem = normalize(token)
    token = "sonic-nettools",                     # reroute token (NHBAZEL_PREBUILT_DEBS); None if not rerouted
    kind = "deb",
    copy_fn = stage_sonic_nettools,
    deps = _DEPS,                                  # DIRECT build deps
    # runtime_deps = [...],                        # runtime-only deps to add (see below)
    # build_deps = [...],                          # co-producer stage_only deps (see below)
    releases = ("trixie",),                        # omit for both releases
)
```

**Version:** always `read_mk_version(VAR, mk)` (a hardcoded literal only when the `.mk`
has no version var, e.g. saithrift's `SV=0.9.4`). The `$$`/`$` doubling is required —
see Gotchas.

**Bespoke debs** (custom recipe — `linux-kernel`, `sai`) skip `build_deb` and
hand-write `native.genrule`, but still expose `build_<stem>`/`stage_<stem>` + `<STEM> =
pkg(...)`, match the target-name grammar, and list `rules/<name>.mk` + the source glob.

## B. Wheel package

Same shape with `build_wheel`/`stage_wheel`, `kind = "wheel"`, and a `wheel_name` in
place of `deb_targets`/`collect_pats`:

```python
build_wheel(
    "swss_common", "swss-common.mk", ["src/sonic-swss-common/**"],
    r, order_after, "swsscommon-1.0.0-py3-none-any.whl",
    deps = _DEPS, active_scope = active_scope_of(SWSS_COMMON, active),
)
```

## C. Docker image

Read `rules/docker-<stem>.mk`: **roots** = `_DEPENDS` + `_PYTHON_WHEELS`, **base** =
`_LOAD_DOCKERS`. Write `docker-<stem>.bzl` calling `docker_image("docker-<stem>", "<release>",
base = ":docker_base_<release>", deps = [ROOT_PKGS...])`. `docker_image` auto-globs the
docker's own source for reactivity; `base=None` for a root docker. No `.mk` gate (docker
reuse is `.gz` freshness). See `design.md` §11.

## `deps` vs `runtime_deps` vs `build_deps`

`pkg(name, token, kind, copy_fn, deps=[], runtime_deps=[], releases=("bookworm","trixie"),
build_deps=[])`. The propagating closure a consumer inherits is `deps ∪ runtime_deps`
(+ self), by construction a superset of the build closure.

- **`deps`** — DIRECT build deps, mirroring the `.mk` `_DEPENDS ∪ _DEBS_DEPENDS ∪
  _WHEEL_DEPENDS`. `pkg_deps_drift_test` enforces this equals the `.mk`. Also passed to
  `build_deb`/`build_wheel` (staged AND gated).
- **`runtime_deps`** — DIRECT runtime-only deps to ADD (the `.mk` `_RDEPENDS` members not
  already in `deps`). Usually empty (most `_RDEPENDS` are already build deps). Example:
  `sonic_host_userd` adds `sonic_host_services_data`.
- **`build_deps`** — build-only co-producer deps this package's genrule builds but does NOT
  install/propagate (e.g. saithrift's `[SAIREDIS]`, both in `src/sonic-sairedis`). Kept off
  the install closure but carried on self so the per-platform COMPAT gate counts them active.
  In the build macro these are the `stage_only=[...]` arg.

## Reroute to the copy path (`rules/nh-bazel-prebuilt`, deb/wheel only)

Add the package to the **single-file reroute manifest** `rules/nh-bazel-prebuilt` (included after
every `rules/*.mk`). It moves the package from its from-source list (`SONIC_MAKE_DEBS` /
`SONIC_DPKG_DEBS` / `SONIC_PYTHON_WHEELS`) to `SONIC_COPY_{DEBS,WHEELS}` — so upstream `.mk` stay
pristine and sync cleanly (no per-package `.mk` edit). `<token>` must match `pkg(token=)`;
`$(<PKGVAR>)` is the deb/wheel variable from the `.mk`:

```make
$(eval $(call nh_reroute_deb,<token>,$(<PKGVAR>)))          # main deb
$(eval $(call nh_reroute_deb,<token>,$(<DERIVED_PKGVAR>)))  # + one line per DERIVED deb
$(eval $(call nh_reroute_wheel,<token>,$(<WHEELVAR>)))      # wheels use nh_reroute_wheel
```

Context-safe: a package is rerouted only if it's currently queued to build, so it inherits the
`.mk`'s `BLDENV`/conditional guards. No gate → `token = None` in `pkg()` (staged-not-gated; make
rebuilds). (The legacy inline `ifneq ($(filter <token>,$(NHBAZEL_PREBUILT_DEBS)),) … SONIC_COPY_DEBS`
gate inside a `rules/<pkg>.mk` still works and coexists as a no-op, but new conversions use the
manifest above rather than editing the `.mk`.)

## Register in `BUILD.bazel`

```python
load(":nhbazel/rules/sonic-nettools.bzl", "build_sonic_nettools", "stage_sonic_nettools")

build_release_chain(build_sonic_nettools, TRIXIE_ONLY_RELEASE_BUILD, active = _COMPAT_TOKENS)
[stage_sonic_nettools(name = "broadcom", debian_release = r) for r in TRIXIE_ONLY_RELEASE_BUILD]
```

Then add the `<STEM>` constant to the consuming platform's membership — its `HOST_ROOTS`
in `nhbazel/platform/<plat>/<plat>.bzl` (e.g. `broadcom.bzl`), or the roots of a docker's
`docker_image(deps=...)`. That is what derives `NHBAZEL_PREBUILT_*` and stages it into the
image. (Dockers: `load(...)` then call `docker_<stem>_<release>()`.)

## Activate (`nhbazel/lib/active_rollout.bzl`)

The rollout dials decide what's actually fine-grained. Add `<token>` to `ACTIVE_PREBUILT` to turn
the package on (Bazel-built + staged + COPYed); a token NOT listed builds from source in the
native make. Activate **leaf-first** — a fine-grained package's fine-grained deps must also be
active, which `active_deps_test` enforces (a red test otherwise). `ACTIVE_PREBUILT = None` means
everything derived is active (the fully-migrated default). For a fine-grained docker, add its
`:docker_<x>` label to `ACTIVE_DOCKERS` instead (it stages its own install closure).

## Gotchas

Mostly bite hand-written `native.genrule`s; the `build_deb`/`build_wheel`/`docker_image`
templates already handle them.

**1. `$$`/`$` in genrule cmd strings.** Everything in the `cmd` is a genrule template:
literal shell `$` must be written `$$` (`$${NV}`, `$$(dirname ...)`), and `$(location ...)`
stays single-`$` (Bazel expands it). A bare `$VAR` will be eaten by Bazel's Make-var
expansion.

**2. Source-tree side effects do NOT survive Bazel.** SONiC `.mk`s often write into the
shared source tree for a *later* step to read (not a declared output). A remote-cache hit
skips the producing action's body, and sandbox isolation stops one action's write reaching
another's tree — so the naive conversion works cache-cold and breaks on a cache hit. Fixes,
preferred first: (a) make it a declared genrule output and depend on it; (b) if the consumer
runs `make` in place and globs the tree (the images do), have the *consumer* regenerate it
deterministically first; (c) never assume "the other build already wrote it." The docker
`.gz` and image `.bin` are the sanctioned side-effect artifacts (`.ok` sentinel + `no-cache`).

**3. Arch/platform: read the `:sonic_configure` sentinel, never a bare `.arch`.** A bespoke
genrule needing `CONFIGURED_ARCH` must read the tracked sentinel (content `"<platform>
<arch>"`), not the untracked `.arch` (a side effect that falls back to `amd64` on a cache
hit — cross-building an `_amd64` artifact under arm64). Read it **before** any `cd`
(pattern in `package.bzl`, `frr.bzl`):

```sh
read -r _NH_PLATFORM ARCH < "$$(realpath $(location :sonic_configure))"
_T="$$(mktemp "$$SONIC_DIR/.arch.XXXXXX")" && echo "$$ARCH" > "$$_T" && mv -f "$$_T" "$$SONIC_DIR/.arch"
```

**4. Release variants: consumers depend on the matching one.** A bespoke package with
per-release build variants (`sonic_xgs_bookworm_sai` vs `sonic_xgs_trixie_sai`) may build each
against different inputs (e.g. downloaded kernel headers vs locally-built trixie ones).
A trixie image/docker must depend on the `_trixie` target.

**5. dpkg cache method is a make arg, never an env prefix.** A make command-line assignment
beats a shell env prefix and last-wins. Fine-grained builds pin `SONIC_DPKG_CACHE_METHOD=none`
via `get_common_make_args` (Bazel is authoritative). Bespoke rules should reuse
`get_common_make_args` (it also supplies `BLDENV`, hash-stability `NO*`/`SKIP_*` flags,
`NO_SCCACHE=1`, jobs) rather than re-deriving.

**6. Glob excludes.** `glob_dirs` pulls the source tree; use `glob_exclude` to drop a sibling
package's subtree that shares the dir but isn't a build input (the default already excludes
colon-files). List every `.mk` a build touches in `mk_srcs` for reactivity.

**7. `buildifier`.** Format every `.bzl` / `BUILD.bazel` before committing.

## Validate

```
buildifier -mode=fix <your .bzl> BUILD.bazel                       # format first
bazel build --nobuild //sonic-buildimage:broadcom //sonic-buildimage:closure_tests
bazel test //sonic-buildimage:closure_tests //sonic-buildimage:image_analyze_test
bazel test //sonic-buildimage:pkg_deps_drift_test                  # flagship: pkg() deps == .mk deps
```

- `buildifier` — format every `.bzl` / `BUILD.bazel` (CI blocks on it).
- `--nobuild` — catches broken loads/targets and compat gating without building.
- `closure_tests` — the full drift/guard suite (14 tests: `pkg_deps_drift`, `src_path_drift`,
  `docker_{base,deps,gate,release}_drift`, `image_docker_set_drift`, `image_matrix`,
  `image_debug_parity`, `host_root_closure`, `active_deps`, `make_{gate,reroute}_routing`,
  `make_cache_precedence`). Every `*_test.py` guard is wired into it — running the suite runs
  them all.
- `image_analyze_test` — a **separate** target (NOT in `closure_tests`): asserts every SONiC
  image analyzes under its own `--platform=/--target=` flags. Run it alongside the suite.
- `pkg_deps_drift_test` — the flagship (it's inside `closure_tests`, called out here because it's
  the one you're most likely to trip: pkg() `deps`/`runtime_deps` vs the `.mk` `_DEPENDS`/`_RDEPENDS`).

Make-time behavior (the actual build, gate copy-vs-rebuild, docker `.gz` reuse) is only confirmed
by a full image build; the analysis-only checks above catch everything short of that.

## Checklist

- [ ] stem = normalize(gate token); constant `UPPER(stem)`.
- [ ] `build_<stem>` (threads `order_after`/`active`, calls `active_scope_of(<STEM>, active)`)
      + `stage_<stem>` + `<STEM> = pkg(...)`.
- [ ] version via `read_mk_version`; `$$`/`$` correct in the cmd strings.
- [ ] `deps` = direct `.mk` build deps; `runtime_deps` only for extra `_RDEPENDS`;
      `build_deps` for co-producer `stage_only` deps.
- [ ] `token = None` if the package has no reroute; `releases` set for release-specific packages.
- [ ] `mk_srcs` + source glob listed; `glob_exclude` for shared dirs.
- [ ] `nh_reroute_deb`/`nh_reroute_wheel` line(s) in `rules/nh-bazel-prebuilt` (deb/wheel) — main
      **+ each derived deb**.
- [ ] registered via `build_release_chain` + `stage_<stem>`; `<STEM>` added to the platform's
      `HOST_ROOTS` (or a docker's `deps`).
- [ ] `<token>` added to `ACTIVE_PREBUILT` in `nhbazel/lib/active_rollout.bzl` (leaf-first;
      or the docker label to `ACTIVE_DOCKERS`).
- [ ] `buildifier` clean; `--nobuild` + `closure_tests` + `image_analyze_test` pass; full build
      confirms make-time.
```

## Questions / reviews

Ping **#sw-builds** on Slack for any questions about this flow, or to request a review on your
conversion PR.
