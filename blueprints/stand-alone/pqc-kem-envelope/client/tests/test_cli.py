# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""End-to-end CLI runs against the in-memory Cloud KMS and GCS fakes."""

import pathlib
import types

import pytest

import fakes
from pqc_kem_envelope import cli
from pqc_kem_envelope import envelope
from pqc_kem_envelope import profiles
from pqc_kem_envelope import storage
from pqc_kem_envelope import vault

PLAINTEXT = b"\x00\xffbinary, not text\r\n\x80"
CNSA2 = profiles.CNSA2
XWING = profiles.XWING


@pytest.fixture(params=[CNSA2, XWING], ids=lambda p: p.name)
def profile(request):
    """Runs every test that uses the fake key once per profile."""
    return request.param


@pytest.fixture
def fake_kms(profile):
    return fakes.FakeKms(profile=profile)


def _other(profile):
    return XWING if profile == CNSA2 else CNSA2


@pytest.fixture
def run(fake_kms, store):
    def _run(*argv):
        return cli.main(list(argv), service=fake_kms, store=store)

    return _run


@pytest.fixture
def init_pins():
    return {}


@pytest.fixture
def vaults(run, tmp_path, capsys, init_pins, profile):
    paths = {}
    for epoch in (1, 2):
        path = tmp_path / f"vault-{epoch}.json"
        assert (
            run(
                "vault-init",
                "--kms-key-version",
                fakes.KEY_VERSION,
                "--epoch",
                str(epoch),
                "--vault",
                str(path),
                "--profile",
                profile.name,
            )
            == 0
        )
        paths[epoch] = str(path)
        out = capsys.readouterr().out
        (pin_line,) = [
            line[len("pin: ") :]
            for line in out.splitlines()
            if line.startswith("pin: ")
        ]
        init_pins[epoch] = pin_line
    return paths


@pytest.fixture
def pin(vaults, init_pins):
    """Returns the --pin arguments for the given epochs."""
    del vaults

    def _pin(*epochs):
        args = []
        for epoch in epochs:
            args += ["--pin", init_pins[epoch]]
        return args

    return _pin


@pytest.fixture
def lab(run, vaults, pin, fake_kms, gcs):
    """Bundles the fixtures that the pinned CLI tests share."""
    return types.SimpleNamespace(
        run=run, vaults=vaults, pin=pin, kms=fake_kms, gcs=gcs
    )


def test_vault_init_prints_fingerprint_and_pin(vaults, init_pins, profile):
    item = vault.Vault.from_json(pathlib.Path(vaults[1]).read_bytes())
    assert item.profile == profile
    assert init_pins[1] == f"1,{fakes.KEY_VERSION},{item.fingerprint()}"


def test_vault_init_never_overwrites(run, vaults, capsys, profile):
    before = pathlib.Path(vaults[1]).read_bytes()
    status = run(
        "vault-init",
        "--kms-key-version",
        fakes.KEY_VERSION,
        "--epoch",
        "1",
        "--vault",
        vaults[1],
        "--profile",
        profile.name,
    )
    assert status == 1
    assert "error:" in capsys.readouterr().err
    assert pathlib.Path(vaults[1]).read_bytes() == before


def test_vault_init_writes_nothing_when_verification_fails(
    store, tmp_path, profile
):
    class MismatchedKms(fakes.FakeKms):
        def decapsulate(self, key_version, ciphertext):
            return bytes(32)

    path = tmp_path / "vault.json"
    status = cli.main(
        [
            "vault-init",
            "--kms-key-version",
            fakes.KEY_VERSION,
            "--epoch",
            "1",
            "--vault",
            str(path),
            "--profile",
            profile.name,
        ],
        service=MismatchedKms(profile=profile),
        store=store,
    )
    assert status == 1
    assert not path.exists()


def _vault_init(service, store, path, *extra):
    return cli.main(
        [
            "vault-init",
            *("--kms-key-version", fakes.KEY_VERSION),
            *("--epoch", "1", "--vault", str(path)),
            *extra,
        ],
        service=service,
        store=store,
    )


def test_vault_init_defaults_to_cnsa2(store, tmp_path, capsys):
    path = tmp_path / "vault.json"
    assert _vault_init(fakes.FakeKms(profile=CNSA2), store, path) == 0
    item = vault.Vault.from_json(path.read_bytes())
    assert item.profile == CNSA2
    assert item.algorithm == "ML_KEM_1024"
    assert len(item.fingerprint()) == 96
    assert "cnsa2 (ML_KEM_1024) vault" in capsys.readouterr().out


@pytest.mark.parametrize(
    ("key_profile", "extra"),
    [
        (XWING, []),
        (XWING, ["--profile", "cnsa2"]),
        (CNSA2, ["--profile", "xwing"]),
    ],
)
def test_vault_init_refuses_a_key_of_another_algorithm(
    store, tmp_path, capsys, key_profile, extra
):
    service = fakes.FakeKms(profile=key_profile)
    path = tmp_path / "vault.json"
    assert _vault_init(service, store, path, *extra) == 1
    assert f"uses {key_profile.kms_algorithm}" in capsys.readouterr().err
    assert service.decapsulate_calls == 0
    assert not path.exists()


def test_vault_init_rejects_unknown_profile(store, tmp_path, capsys):
    path = tmp_path / "vault.json"
    with pytest.raises(SystemExit):
        _vault_init(fakes.FakeKms(), store, path, "--profile", "ml-kem-768")
    assert "invalid choice" in capsys.readouterr().err
    assert not path.exists()


def test_local_round_trip_uses_latest_epoch(
    run, vaults, pin, tmp_path, profile
):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    sealed = tmp_path / "sealed.bin"
    opened = tmp_path / "opened.bin"
    common = [
        *("--vault", vaults[1], "--vault", vaults[2], "--object-id", "x/1"),
        *pin(1, 2),
    ]
    assert (
        run("encrypt", *common, "--input", str(source), "--output", str(sealed))
        == 0
    )
    header = envelope.parse_header(sealed.read_bytes())
    assert header.epoch == 2
    assert header.profile == profile
    assert sealed.read_bytes()[:4] == profile.magic
    assert len(sealed.read_bytes()) == len(PLAINTEXT) + 34
    assert (
        run("decrypt", *common, "--input", str(sealed), "--output", str(opened))
        == 0
    )
    assert opened.read_bytes() == PLAINTEXT


def test_local_files_need_an_object_id(run, vaults, pin, tmp_path, capsys):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    status = run(
        "encrypt",
        *pin(2),
        "--vault",
        vaults[2],
        "--input",
        str(source),
        "--output",
        str(tmp_path / "sealed.bin"),
    )
    assert status == 1
    assert "--object-id is required" in capsys.readouterr().err


def test_rotation_keeps_old_epochs_readable(run, vaults, pin, tmp_path, capsys):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    old = tmp_path / "old.bin"
    out = tmp_path / "out.bin"
    ident = ["--object-id", "x/old", *pin(1, 2)]
    assert (
        run(
            "encrypt",
            "--vault",
            vaults[1],
            "--epoch",
            "1",
            *ident,
            "--input",
            str(source),
            "--output",
            str(old),
        )
        == 0
    )
    both = ["--vault", vaults[1], "--vault", vaults[2]]
    assert (
        run("decrypt", *both, *ident, "--input", str(old), "--output", str(out))
        == 0
    )
    assert out.read_bytes() == PLAINTEXT

    out.unlink()
    status = run(
        "decrypt",
        "--vault",
        vaults[2],
        *ident,
        "--input",
        str(old),
        "--output",
        str(out),
    )
    assert status == 1
    assert "no master key loaded for epoch 1" in capsys.readouterr().err
    assert not out.exists()


def test_decrypt_decapsulates_only_the_needed_epoch(
    fake_kms, run, vaults, pin, tmp_path
):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    sealed = tmp_path / "sealed.bin"
    common = [
        *("--vault", vaults[1], "--vault", vaults[2], "--object-id", "x"),
        *pin(1, 2),
    ]
    run("encrypt", *common, "--input", str(source), "--output", str(sealed))
    calls = fake_kms.decapsulate_calls
    run("decrypt", *common, "--input", str(sealed), "--output", str(source))
    assert fake_kms.decapsulate_calls == calls + 1


def test_gcs_round_trip_binds_location(lab, tmp_path, capsys, profile):
    run, vaults, pin, gcs = lab.run, lab.vaults, lab.pin, lab.gcs
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    uri = "gs://test-bucket/data/object.bin"
    assert (
        run(
            "encrypt",
            *pin(2),
            "--vault",
            vaults[2],
            "--input",
            str(source),
            "--output",
            uri,
        )
        == 0
    )
    stored = gcs.objects[("test-bucket", "data/object.bin")]
    assert stored["metadata"] == {
        storage.PLAINTEXT_LENGTH_METADATA: str(len(PLAINTEXT))
    }
    sealed = stored["data"]
    assert sealed[:6] == profile.magic + b"\x02\x00"
    expected_aad = profile.magic + b"\x02\x00" + uri.encode()
    assert envelope.associated_data(profile, 2, 0, uri) == expected_aad

    opened = tmp_path / "opened.bin"
    assert (
        run(
            "decrypt",
            *pin(2),
            "--vault",
            vaults[2],
            "--input",
            uri,
            "--output",
            str(opened),
        )
        == 0
    )
    assert opened.read_bytes() == PLAINTEXT

    # A sealed object copied to another location does not open there.
    gcs.objects[("test-bucket", "data/copy.bin")] = {
        "data": sealed,
        "metadata": None,
    }
    capsys.readouterr()
    status = run(
        "decrypt",
        *pin(2),
        "--vault",
        vaults[2],
        "--input",
        "gs://test-bucket/data/copy.bin",
        "--output",
        str(tmp_path / "copy.out"),
    )
    assert status == 1
    assert "does not authenticate" in capsys.readouterr().err
    assert not (tmp_path / "copy.out").exists()


def test_inspect_is_key_free(store, tmp_path, capsys):
    sealed = tmp_path / "sealed.bin"
    master = envelope.MasterKey(CNSA2, bytes(32))
    sealed.write_bytes(envelope.seal(b"abc", master, 7, "x"))
    plain = tmp_path / "plain.txt"
    plain.write_bytes(b"not sealed at all, just some text")
    # No Cloud KMS service: inspect must not need one.
    assert cli.main(["inspect", str(sealed)], store=store) == 0
    out = capsys.readouterr().out
    assert "sealed profile=cnsa2 epoch=7 plaintext_length=3" in out
    assert cli.main(["inspect", str(sealed), str(plain)], store=store) == 1
    assert "NOT SEALED" in capsys.readouterr().out


def test_output_never_contains_key_material(
    fake_kms, run, tmp_path, capsys, profile
):
    path = tmp_path / "vault.json"
    run(
        "vault-init",
        "--kms-key-version",
        fakes.KEY_VERSION,
        "--epoch",
        "4",
        "--vault",
        str(path),
        "--profile",
        profile.name,
    )
    item = vault.Vault.from_json(path.read_bytes())
    pin = vault.Pin.for_vault(item)
    master = vault.load_master(item, fake_kms, pin)
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    sealed = tmp_path / "sealed.bin"
    common = ["--vault", str(path), "--object-id", "x", "--pin", str(pin)]
    run("encrypt", *common, "--input", str(source), "--output", str(sealed))
    run("decrypt", *common, "--input", str(sealed), "--output", str(source))
    output = capsys.readouterr()
    text = output.out + output.err
    shared_secret = fake_kms.decapsulate(fakes.KEY_VERSION, item.ciphertext)
    for secret in (master.key, shared_secret):
        assert secret.hex() not in text
        assert secret.hex().upper() not in text
    assert master.key.hex() not in path.read_text()


def _seal_local(run, vaults, pin, tmp_path, epoch=2):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    sealed = tmp_path / "sealed.bin"
    args = ["--vault", vaults[epoch], "--object-id", "x", *pin(epoch)]
    assert (
        run("encrypt", *args, "--input", str(source), "--output", str(sealed))
        == 0
    )
    return sealed


@pytest.mark.parametrize("command", ["encrypt", "decrypt"])
def test_unpinned_vault_is_refused_before_kms(lab, tmp_path, capsys, command):
    run, vaults, pin, fake_kms = lab.run, lab.vaults, lab.pin, lab.kms
    sealed = _seal_local(run, vaults, pin, tmp_path)
    calls = fake_kms.decapsulate_calls
    capsys.readouterr()
    status = run(
        command,
        "--vault",
        vaults[2],
        "--object-id",
        "x",
        "--input",
        str(sealed),
        "--output",
        str(tmp_path / "out.bin"),
    )
    assert status == 1
    assert "no pin for epoch 2" in capsys.readouterr().err
    assert fake_kms.decapsulate_calls == calls


@pytest.mark.parametrize("command", ["encrypt", "decrypt"])
def test_substituted_vault_is_refused_before_kms(
    lab, tmp_path, capsys, command, profile
):
    run, vaults, pin, fake_kms = lab.run, lab.vaults, lab.pin, lab.kms
    sealed = _seal_local(run, vaults, pin, tmp_path)
    # Someone who can write the vault location swaps in a vault that is
    # encapsulated to the right public key but to a secret they know.
    public_key = fake_kms.get_public_key(fakes.KEY_VERSION, profile)
    known = fakes.encapsulate(profile, public_key)
    attacker = vault.Vault(
        2, fakes.KEY_VERSION, known, profile, profile.default_label
    )
    pathlib.Path(vaults[2]).write_bytes(attacker.to_json())
    calls = fake_kms.decapsulate_calls
    capsys.readouterr()
    status = run(
        command,
        "--vault",
        vaults[2],
        *pin(2),
        "--object-id",
        "x",
        "--input",
        str(sealed),
        "--output",
        str(tmp_path / "out.bin"),
    )
    assert status == 1
    assert "fingerprint" in capsys.readouterr().err
    assert fake_kms.decapsulate_calls == calls


def test_pins_from_file_and_environment(
    run, vaults, init_pins, tmp_path, monkeypatch
):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    sealed = tmp_path / "sealed.bin"
    pins_file = tmp_path / "pins.txt"
    pins_file.write_text(f"# epoch 1\n\n{init_pins[1]}\n")
    monkeypatch.setenv(cli.PINS_ENV, f"  {init_pins[2]}\n")
    common = [
        *("--vault", vaults[1], "--vault", vaults[2], "--object-id", "x"),
        *("--pins-file", str(pins_file)),
    ]
    assert (
        run("encrypt", *common, "--input", str(source), "--output", str(sealed))
        == 0
    )
    opened = tmp_path / "opened.bin"
    assert (
        run("decrypt", *common, "--input", str(sealed), "--output", str(opened))
        == 0
    )
    assert opened.read_bytes() == PLAINTEXT


def test_pins_file_must_be_local(run, vaults, tmp_path, capsys):
    status = run(
        "encrypt",
        *("--vault", vaults[2], "--object-id", "x"),
        *("--pins-file", "gs://test-bucket/pins.txt"),
        *("--input", str(tmp_path / "in"), "--output", str(tmp_path / "out")),
    )
    assert status == 1
    assert "--pins-file must be a local file" in capsys.readouterr().err


def test_conflicting_pins_are_refused(run, vaults, init_pins, tmp_path, capsys):
    other = init_pins[2][:-1] + ("0" if init_pins[2][-1] != "0" else "1")
    status = run(
        "encrypt",
        *("--vault", vaults[2], "--object-id", "x"),
        *("--pin", init_pins[2], "--pin", other),
        *("--input", str(tmp_path / "in"), "--output", str(tmp_path / "out")),
    )
    assert status == 1
    assert "conflicting pins for epoch 2" in capsys.readouterr().err


def test_vault_init_rejects_partial_key_name(fake_kms, run, tmp_path, capsys):
    status = run(
        "vault-init",
        *("--kms-key-version", "projects/p/cryptoKeys/k/cryptoKeyVersions/1"),
        *("--epoch", "1", "--vault", str(tmp_path / "v.json")),
    )
    assert status == 1
    assert "full Cloud KMS crypto key version" in capsys.readouterr().err
    assert fake_kms.decapsulate_calls == 0


def test_decrypt_refuses_gcs_output_without_flag(lab, tmp_path, capsys):
    run, vaults, pin, gcs = lab.run, lab.vaults, lab.pin, lab.gcs
    fake_kms = lab.kms
    sealed = _seal_local(run, vaults, pin, tmp_path)
    calls = fake_kms.decapsulate_calls
    common = ["--vault", vaults[2], *pin(2), "--object-id", "x"]
    uri = "gs://test-bucket/plain/out.bin"
    capsys.readouterr()
    assert run("decrypt", *common, "--input", str(sealed), "--output", uri) == 1
    assert "--allow-plaintext-gcs-output" in capsys.readouterr().err
    assert fake_kms.decapsulate_calls == calls
    assert ("test-bucket", "plain/out.bin") not in gcs.objects
    assert (
        run(
            "decrypt",
            *common,
            "--allow-plaintext-gcs-output",
            *("--input", str(sealed), "--output", uri),
        )
        == 0
    )
    assert gcs.objects[("test-bucket", "plain/out.bin")]["data"] == PLAINTEXT


def test_copy_opens_with_original_object_id(run, vaults, pin, gcs, tmp_path):
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    original = "gs://test-bucket/data/a.bin"
    args = ["--vault", vaults[2], *pin(2)]
    assert (
        run("encrypt", *args, "--input", str(source), "--output", original) == 0
    )
    gcs.objects[("other-bucket", "data/a.bin")] = dict(
        gcs.objects[("test-bucket", "data/a.bin")]
    )
    opened = tmp_path / "opened.bin"
    copy = "gs://other-bucket/data/a.bin"
    assert (
        run(
            "decrypt",
            *args,
            *("--object-id", original),
            *("--input", copy, "--output", str(opened)),
        )
        == 0
    )
    assert opened.read_bytes() == PLAINTEXT


def test_inspect_compares_length_metadata(store, gcs, capsys):
    master = envelope.MasterKey(XWING, bytes(32))
    sealed = envelope.seal(b"abcdef", master, 3, "x")
    length_key = storage.PLAINTEXT_LENGTH_METADATA
    gcs.objects[("b", "match")] = {
        "data": sealed,
        "metadata": {length_key: "6"},
        "generation": 1,
    }
    gcs.objects[("b", "absent")] = {
        "data": sealed,
        "metadata": None,
        "generation": 1,
    }
    gcs.objects[("b", "mismatch")] = {
        "data": sealed,
        "metadata": {length_key: "7"},
        "generation": 1,
    }
    assert (
        cli.main(["inspect", "gs://b/match", "gs://b/absent"], store=store) == 0
    )
    out = capsys.readouterr().out
    assert (
        "gs://b/match: sealed profile=xwing epoch=3 plaintext_length=6" in out
    )
    assert "metadata_length=match" in out
    assert "gs://b/absent: sealed" in out
    assert "metadata_length=absent" in out
    assert cli.main(["inspect", "gs://b/mismatch"], store=store) == 1
    assert "LENGTH MISMATCH" in capsys.readouterr().out


def test_inspect_missing_object_fails(store, capsys):
    assert cli.main(["inspect", "gs://b/none"], store=store) == 1
    assert "does not exist" in capsys.readouterr().err


def test_unsafe_logging_scope_stops_the_cli(
    monkeypatch, store, tmp_path, capsys
):
    monkeypatch.setenv("GOOGLE_SDK_PYTHON_LOGGING_SCOPE", "google")
    status = cli.main(
        [
            "decrypt",
            *("--vault", str(tmp_path / "v.json"), "--object-id", "x"),
            *("--input", str(tmp_path / "in"), "--output", str(tmp_path / "o")),
        ],
        store=store,
    )
    assert status == 1
    assert "GOOGLE_SDK_PYTHON_LOGGING_SCOPE" in capsys.readouterr().err


@pytest.mark.parametrize("command", ["encrypt", "decrypt"])
def test_key_of_another_algorithm_is_refused_before_decapsulate(
    lab, store, tmp_path, capsys, command
):
    # The vault and its pin still match, but the key version now reports
    # the other profile's algorithm, for example after a key was replaced.
    run, vaults, pin, profile = lab.run, lab.vaults, lab.pin, lab.kms.profile
    sealed = _seal_local(run, vaults, pin, tmp_path)
    other = fakes.FakeKms(profile=_other(profile))
    capsys.readouterr()
    status = cli.main(
        [
            command,
            *("--vault", vaults[2], *pin(2), "--object-id", "x"),
            *("--input", str(sealed), "--output", str(tmp_path / "out.bin")),
        ],
        service=other,
        store=store,
    )
    assert status == 1
    assert f"not {profile.kms_algorithm}" in capsys.readouterr().err
    assert other.decapsulate_calls == 0
    assert not (tmp_path / "out.bin").exists()


def test_object_of_another_profile_is_refused_before_kms(
    lab, tmp_path, capsys, profile
):
    # An object sealed under the other profile at the same epoch never
    # reaches Cloud KMS, whatever master key the reader could load.
    run, vaults, pin, fake_kms = lab.run, lab.vaults, lab.pin, lab.kms
    foreign = envelope.MasterKey(_other(profile), bytes(32))
    sealed = tmp_path / "foreign.bin"
    sealed.write_bytes(envelope.seal(PLAINTEXT, foreign, 2, "x"))
    calls = fake_kms.decapsulate_calls
    capsys.readouterr()
    status = run(
        "decrypt",
        *("--vault", vaults[2], *pin(2), "--object-id", "x"),
        *("--input", str(sealed), "--output", str(tmp_path / "out.bin")),
    )
    assert status == 1
    err = capsys.readouterr().err
    assert f"uses profile {_other(profile).name}" in err
    assert fake_kms.decapsulate_calls == calls
    assert not (tmp_path / "out.bin").exists()


def test_epochs_may_use_different_profiles(store, tmp_path, capsys):
    # A rotation from xwing to cnsa2: epoch 1 stays readable after epoch 2
    # moves to the other profile. Each fake answers for its own key version.
    xwing_version = fakes.KEY_VERSION
    cnsa2_version = fakes.KEY_VERSION[:-1] + "2"

    class TwoKeys:
        def __init__(self):
            self.keys = {
                xwing_version: fakes.FakeKms(
                    key_version=xwing_version, profile=XWING
                ),
                cnsa2_version: fakes.FakeKms(
                    key_version=cnsa2_version, profile=CNSA2
                ),
            }

        def get_public_key(self, key_version, profile):
            return self.keys[key_version].get_public_key(key_version, profile)

        def decapsulate(self, key_version, ciphertext):
            return self.keys[key_version].decapsulate(key_version, ciphertext)

    service = TwoKeys()
    pins = []
    for epoch, version, name in (
        (1, xwing_version, "xwing"),
        (2, cnsa2_version, "cnsa2"),
    ):
        status = cli.main(
            [
                "vault-init",
                *("--kms-key-version", version, "--epoch", str(epoch)),
                *("--vault", str(tmp_path / f"v{epoch}.json")),
                *("--profile", name),
            ],
            service=service,
            store=store,
        )
        assert status == 0
        (line,) = [
            line[len("pin: ") :]
            for line in capsys.readouterr().out.splitlines()
            if line.startswith("pin: ")
        ]
        pins += ["--pin", line]
    common = [
        *("--vault", str(tmp_path / "v1.json")),
        *("--vault", str(tmp_path / "v2.json")),
        *pins,
        *("--object-id", "x"),
    ]
    source = tmp_path / "plain.bin"
    source.write_bytes(PLAINTEXT)
    for epoch in (1, 2):
        sealed = tmp_path / f"sealed-{epoch}.bin"
        opened = tmp_path / f"opened-{epoch}.bin"
        assert (
            cli.main(
                [
                    "encrypt",
                    *common,
                    *("--epoch", str(epoch)),
                    *("--input", str(source), "--output", str(sealed)),
                ],
                service=service,
                store=store,
            )
            == 0
        )
        expected = XWING if epoch == 1 else CNSA2
        assert envelope.parse_header(sealed.read_bytes()).profile == expected
        assert (
            cli.main(
                [
                    "decrypt",
                    *common,
                    *("--input", str(sealed), "--output", str(opened)),
                ],
                service=service,
                store=store,
            )
            == 0
        )
        assert opened.read_bytes() == PLAINTEXT
