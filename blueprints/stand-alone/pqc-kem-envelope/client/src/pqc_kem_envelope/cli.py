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

"""Command line interface: vault-init, encrypt, decrypt and inspect.

The CLI prints locations, epochs, sizes and vault fingerprints. It never
prints shared secrets, master keys or object keys.
"""

import argparse
from collections.abc import Sequence
import os
import pathlib
import sys

from google.api_core import exceptions as api_exceptions

from pqc_kem_envelope import envelope
from pqc_kem_envelope import kms
from pqc_kem_envelope import profiles
from pqc_kem_envelope import storage as storage_lib
from pqc_kem_envelope import vault as vault_lib

PINS_ENV = "PQC_KEM_ENVELOPE_PINS"


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="pqc-kem-envelope",
        description="Seal objects under a Cloud KMS ML_KEM_1024 (cnsa2) or "
        "KEM_XWING (xwing) key.",
    )
    commands = parser.add_subparsers(dest="command", required=True)

    init = commands.add_parser(
        "vault-init",
        help="create and verify the vault of a new epoch",
    )
    init.add_argument(
        "--kms-key-version",
        required=True,
        help="projects/P/locations/L/keyRings/R/cryptoKeys/K/"
        "cryptoKeyVersions/V of an ML_KEM_1024 key for cnsa2 or a KEM_XWING "
        "key for xwing",
    )
    init.add_argument("--epoch", type=int, required=True)
    init.add_argument(
        "--vault", required=True, help="local path or gs:// URI to create"
    )
    init.add_argument(
        "--profile",
        choices=sorted(profiles.BY_NAME),
        default=profiles.DEFAULT.name,
        help="cnsa2 (ML-KEM-1024, HKDF-SHA384; CNSA 2.0, the default) or "
        "xwing (X-Wing, HKDF-SHA256; not CNSA 2.0). Later commands read the "
        "profile from the vault",
    )
    init.add_argument(
        "--label", help="master key derivation label; defaults per profile"
    )

    for name, verb in (("encrypt", "seal"), ("decrypt", "open")):
        sub = commands.add_parser(name, help=f"{verb} one object")
        sub.add_argument(
            "--vault",
            action="append",
            required=True,
            help="vault location; repeat to make several epochs available",
        )
        sub.add_argument(
            "--pin",
            action="append",
            default=[],
            metavar="EPOCH,KMS_KEY_VERSION,FINGERPRINT",
            help="expected key version and fingerprint of one epoch's vault, "
            "as vault-init prints it; repeat per epoch",
        )
        sub.add_argument(
            "--pins-file",
            help="local file with one EPOCH,KMS_KEY_VERSION,FINGERPRINT line "
            f"per epoch; {PINS_ENV} can also hold pins separated by spaces",
        )
        sub.add_argument(
            "--input", required=True, help="local path or gs:// URI"
        )
        sub.add_argument(
            "--output", required=True, help="local path or gs:// URI"
        )
        sub.add_argument(
            "--object-id",
            help="identity bound into the sealed object; defaults to the "
            "gs:// URI of the sealed object and is required for local files",
        )
        if name == "encrypt":
            sub.add_argument(
                "--epoch",
                type=int,
                help="epoch to seal under; defaults to the highest vault epoch",
            )
        else:
            sub.add_argument(
                "--allow-plaintext-gcs-output",
                action="store_true",
                help="allow writing the decrypted plaintext to a gs:// URI",
            )

    inspect = commands.add_parser(
        "inspect", help="check without a key that objects are sealed"
    )
    inspect.add_argument("locations", nargs="+")
    return parser


def _object_id(explicit: str | None, sealed_location: str) -> str:
    if explicit:
        return explicit
    if storage_lib.parse_gcs_uri(sealed_location) is not None:
        return sealed_location
    raise ValueError(
        "--object-id is required when the sealed object is a local file"
    )


def _pins(args: argparse.Namespace) -> dict[int, vault_lib.Pin]:
    """Collects pins from --pin, --pins-file and the environment."""
    lines = list(args.pin)
    if args.pins_file:
        if storage_lib.parse_gcs_uri(args.pins_file) is not None:
            raise ValueError(
                "--pins-file must be a local file, not a location beside "
                "the vaults"
            )
        for raw in pathlib.Path(args.pins_file).read_text().splitlines():
            line = raw.strip()
            if line and not line.startswith("#"):
                lines.append(line)
    lines.extend(os.environ.get(PINS_ENV, "").split())
    return vault_lib.merge_pins(vault_lib.Pin.parse(line) for line in lines)


def _read_vaults(
    locations: Sequence[str],
    store: storage_lib.Storage,
    pins: dict[int, vault_lib.Pin],
) -> dict[int, vault_lib.Vault]:
    """Reads every vault and checks it against its pin before any KMS call."""
    vaults: dict[int, vault_lib.Vault] = {}
    for location in locations:
        item = vault_lib.Vault.from_json(store.read(location))
        if item.epoch in vaults:
            raise vault_lib.VaultError(
                f"more than one vault for epoch {item.epoch}"
            )
        try:
            vault_lib.verify_pin(item, vault_lib.require_pin(pins, item.epoch))
        except vault_lib.PinError as error:
            raise vault_lib.PinError(f"{location}: {error}") from None
        vaults[item.epoch] = item
    return vaults


def _vault_init(
    args: argparse.Namespace,
    service: kms.KeyEncapsulationService,
    store: storage_lib.Storage,
) -> int:
    item, _ = vault_lib.create(
        service,
        args.kms_key_version,
        args.epoch,
        profile=profiles.by_name(args.profile),
        label=args.label,
    )
    store.write(args.vault, item.to_json(), create_only=True)
    print(
        f"verified and wrote {item.profile.name} ({item.algorithm}) vault "
        f"for epoch {item.epoch} to {args.vault}"
    )
    print(f"vault fingerprint: {item.fingerprint()}")
    print(f"pin: {vault_lib.Pin.for_vault(item)}")
    return 0


def _encrypt(
    args: argparse.Namespace,
    service: kms.KeyEncapsulationService,
    store: storage_lib.Storage,
) -> int:
    pins = _pins(args)
    vaults = _read_vaults(args.vault, store, pins)
    epoch = args.epoch if args.epoch is not None else max(vaults)
    if epoch not in vaults:
        raise envelope.MissingEpochError(epoch)
    object_id = _object_id(args.object_id, args.output)
    master = vault_lib.load_master(vaults[epoch], service, pins[epoch])
    plaintext = store.read(args.input)
    sealed = envelope.seal(plaintext, master, epoch, object_id)
    store.write(
        args.output,
        sealed,
        metadata={storage_lib.PLAINTEXT_LENGTH_METADATA: str(len(plaintext))},
    )
    print(
        f"sealed {len(plaintext)} bytes with profile {master.profile.name} "
        f"at epoch {epoch} to {args.output}"
    )
    return 0


def _decrypt(
    args: argparse.Namespace,
    service: kms.KeyEncapsulationService,
    store: storage_lib.Storage,
) -> int:
    if (
        storage_lib.parse_gcs_uri(args.output) is not None
        and not args.allow_plaintext_gcs_output
    ):
        raise ValueError(
            "decrypt writes plaintext; pass --allow-plaintext-gcs-output to "
            f"write it to {args.output}"
        )
    pins = _pins(args)
    vaults = _read_vaults(args.vault, store, pins)
    object_id = _object_id(args.object_id, args.input)
    sealed = store.read(args.input)
    header = envelope.parse_header(sealed)
    masters = {}
    # Decapsulate only the vault that the object's own epoch names, and only
    # when that vault has the object's profile.
    if header.epoch in vaults:
        envelope.check_profile(header, vaults[header.epoch].profile)
        masters[header.epoch] = vault_lib.load_master(
            vaults[header.epoch], service, pins[header.epoch]
        )
    plaintext = envelope.open(sealed, masters, object_id)
    store.write(args.output, plaintext)
    print(
        f"opened {len(plaintext)} bytes with profile {header.profile.name} "
        f"from epoch {header.epoch}"
    )
    return 0


def _inspect(args: argparse.Namespace, store: storage_lib.Storage) -> int:
    """Checks headers and, for gs:// objects, the recorded plaintext length.

    The checks are a heuristic: they show that data looks sealed, not that
    it authenticates, which needs the key.
    """
    status = 0
    for location in args.locations:
        data, metadata = store.read_with_metadata(location)
        try:
            header = envelope.parse_header(data)
        except envelope.FormatError as error:
            print(f"{location}: NOT SEALED ({error})")
            status = 1
            continue
        line = (
            f"{location}: sealed profile={header.profile.name} "
            f"epoch={header.epoch} "
            f"plaintext_length={header.plaintext_length}"
        )
        if metadata is not None:
            recorded = metadata.get(storage_lib.PLAINTEXT_LENGTH_METADATA)
            if recorded is None:
                line += " metadata_length=absent"
            elif recorded != str(header.plaintext_length):
                print(
                    f"{location}: LENGTH MISMATCH sealed size gives "
                    f"{header.plaintext_length} bytes, "
                    f"{storage_lib.PLAINTEXT_LENGTH_METADATA}={recorded!r}"
                )
                status = 1
                continue
            else:
                line += " metadata_length=match"
        print(line)
    return status


def main(
    argv: Sequence[str] | None = None,
    *,
    service: kms.KeyEncapsulationService | None = None,
    store: storage_lib.Storage | None = None,
) -> int:
    """Runs the CLI and returns the process exit status.

    Args:
      argv: Command line arguments without the program name.
      service: Cloud KMS interface; tests pass a fake.
      store: Storage helper; tests pass one with a fake GCS client.
    """
    args = _parser().parse_args(argv)
    store = store or storage_lib.Storage()
    try:
        if args.command == "inspect":
            return _inspect(args, store)
        service = service or kms.CloudKms()
        handlers = {
            "vault-init": _vault_init,
            "encrypt": _encrypt,
            "decrypt": _decrypt,
        }
        return handlers[args.command](args, service, store)
    except (
        envelope.EnvelopeError,
        vault_lib.VaultError,
        kms.KmsIntegrityError,
        kms.UnsafeLoggingError,
        api_exceptions.GoogleAPIError,
        OSError,
        ValueError,
    ) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
