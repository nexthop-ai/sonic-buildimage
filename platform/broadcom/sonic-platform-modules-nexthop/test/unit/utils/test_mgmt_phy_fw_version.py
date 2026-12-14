# Copyright 2026 Nexthop Systems Inc. All rights reserved.
# SPDX-License-Identifier: Apache-2.0

"""Unit tests for the mgmt_phy_fw_version utility."""

import importlib.machinery
import importlib.util
import os
import subprocess
import sys
from unittest import mock

import pytest

sys.dont_write_bytecode = True

BDF = "02:00.0"
ETHTOOL_OUTPUT = (
    "driver: atlantic\n"
    "version: 6.12.41+deb13-sonic-amd64\n"
    "firmware-version: 1.203.21\n"
    "expansion-rom-version: \n"
    "bus-info: 0000:02:00.0\n"
)


@pytest.fixture(scope="function")
def mod():
    """Load the (extension-less) mgmt_phy_fw_version script as a module."""
    test_dir = os.path.dirname(os.path.realpath(__file__))
    script_path = os.path.join(test_dir, "../../../common/utils/mgmt_phy_fw_version")
    loader = importlib.machinery.SourceFileLoader("mgmt_phy_fw_version", script_path)
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[loader.name] = module
    try:
        spec.loader.exec_module(module)
        yield module
    finally:
        sys.modules.pop(loader.name, None)


@pytest.fixture
def fake_sysfs(tmp_path):
    """A /sys/bus/pci/devices tree with the management NIC at BDF bound to eth0."""
    (tmp_path / f"0000:{BDF}" / "net" / "eth0").mkdir(parents=True)
    return tmp_path


def _run_main(mod, sysfs, bdfs=(BDF,), ethtool=None):
    """Run main() with pcie.yaml answering `bdfs` and, if given, ethtool patched with the mock kwargs."""
    patches = [
        mock.patch.object(mod, "get_pcie_device_bdfs", return_value=list(bdfs)),
        mock.patch.object(mod.syslog, "syslog"),
        mock.patch.object(sys, "argv", ["mgmt_phy_fw_version", "--sysfs", str(sysfs)]),
    ]
    if ethtool is not None:
        patches.append(mock.patch.object(mod.subprocess, "run", **ethtool))
    for p in patches:
        p.start()
    try:
        assert mod.main() == 0
    finally:
        for p in patches:
            p.stop()


def test_parse_ethtool_firmware_version(mod):
    assert mod.parse_ethtool_firmware_version(ETHTOOL_OUTPUT) == "1.203.21"
    assert mod.parse_ethtool_firmware_version("driver: atlantic\nfirmware-version: \n") is None
    assert mod.parse_ethtool_firmware_version("") is None


def test_mgmt_nic_bdf_requires_exactly_one(mod):
    with mock.patch.object(mod.syslog, "syslog"):
        with mock.patch.object(mod, "get_pcie_device_bdfs", return_value=[BDF]):
            assert mod.mgmt_nic_bdf() == BDF
        with mock.patch.object(mod, "get_pcie_device_bdfs", return_value=[]):
            assert mod.mgmt_nic_bdf() is None
        with mock.patch.object(mod, "get_pcie_device_bdfs", return_value=[BDF, "03:00.0"]):
            assert mod.mgmt_nic_bdf() is None


def test_netdev_for_requires_exactly_one(mod, fake_sysfs):
    with mock.patch.object(mod.syslog, "syslog"):
        assert mod.netdev_for(BDF, str(fake_sysfs)) == "eth0"
        assert mod.netdev_for("03:00.0", str(fake_sysfs)) is None
        (fake_sysfs / f"0000:{BDF}" / "net" / "eth1").mkdir()
        assert mod.netdev_for(BDF, str(fake_sysfs)) is None


def test_main_prints_version(mod, fake_sysfs, capsys):
    completed = subprocess.CompletedProcess(["ethtool", "-i", "eth0"], 0, stdout=ETHTOOL_OUTPUT)
    with mock.patch.object(mod.subprocess, "run", return_value=completed) as run:
        _run_main(mod, fake_sysfs)
    assert capsys.readouterr().out.strip() == "1.203.21"
    assert run.call_args.args[0] == [mod.ETHTOOL, "-i", "eth0"]


def test_main_unknown_when_nic_not_in_pcie_yaml(mod, fake_sysfs, capsys):
    _run_main(mod, fake_sysfs, bdfs=(), ethtool={"side_effect": AssertionError("ethtool must not run")})
    assert capsys.readouterr().out.strip() == "UNKNOWN"


def test_main_unknown_when_driver_not_bound(mod, tmp_path, capsys):
    (tmp_path / f"0000:{BDF}").mkdir()
    _run_main(mod, tmp_path, ethtool={"side_effect": AssertionError("ethtool must not run")})
    assert capsys.readouterr().out.strip() == "UNKNOWN"


def test_main_unknown_when_ethtool_fails(mod, fake_sysfs, capsys):
    completed = subprocess.CompletedProcess(["ethtool", "-i", "eth0"], 1, stdout="Cannot get driver information\n")
    _run_main(mod, fake_sysfs, ethtool={"return_value": completed})
    assert capsys.readouterr().out.strip() == "UNKNOWN"


def test_main_unknown_when_ethtool_times_out(mod, fake_sysfs, capsys):
    exc = subprocess.TimeoutExpired(["ethtool", "-i", "eth0"], mod.TIMEOUT_SECONDS)
    _run_main(mod, fake_sysfs, ethtool={"side_effect": exc})
    assert capsys.readouterr().out.strip() == "UNKNOWN"


def test_main_unknown_when_ethtool_missing(mod, fake_sysfs, capsys):
    _run_main(mod, fake_sysfs, ethtool={"side_effect": FileNotFoundError("ethtool")})
    assert capsys.readouterr().out.strip() == "UNKNOWN"


def test_main_unknown_on_unexpected_exception(mod, fake_sysfs, capsys):
    with (
        mock.patch.object(mod, "get_pcie_device_bdfs", side_effect=RuntimeError("pcie.yaml exploded")),
        mock.patch.object(mod.syslog, "syslog") as log,
        mock.patch.object(sys, "argv", ["mgmt_phy_fw_version", "--sysfs", str(fake_sysfs)]),
    ):
        assert mod.main() == 0
    assert capsys.readouterr().out.strip() == "UNKNOWN"
    assert "RuntimeError" in log.call_args.args[1]
