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

"""X-Wing (ML-KEM-768 + X25519) encapsulation as Cloud KMS KEM_XWING uses it.

The layout and combiner follow draft-connolly-cfrg-xwing-kem-11. Cloud KMS
holds the decapsulation key, so production code only encapsulates. The
seed-based helpers at the end exist for known-answer tests and for an
in-memory stand-in of Cloud KMS in tests.
"""

from collections.abc import Callable
import hashlib
from typing import NamedTuple

from cryptography.hazmat.primitives.asymmetric import mlkem
from cryptography.hazmat.primitives.asymmetric import x25519

MLKEM768_PUBLIC_KEY_SIZE = 1184
MLKEM768_CIPHERTEXT_SIZE = 1088
X25519_SIZE = 32
PUBLIC_KEY_SIZE = MLKEM768_PUBLIC_KEY_SIZE + X25519_SIZE
CIPHERTEXT_SIZE = MLKEM768_CIPHERTEXT_SIZE + X25519_SIZE
SHARED_SECRET_SIZE = 32
SEED_SIZE = 32

# The six ASCII bytes "\./" "/^\". The combiner appends them last.
XWING_LABEL = bytes.fromhex("5c2e2f2f5e5c")

# Takes the ML-KEM-768 public key, returns (shared_secret, ciphertext) in the
# order that cryptography's MLKEM768PublicKey.encapsulate uses.
MlKemEncapsulate = Callable[[bytes], tuple[bytes, bytes]]


class Encapsulation(NamedTuple):
    """The result of an X-Wing encapsulation."""

    ciphertext: bytes
    shared_secret: bytes


def combiner(ss_m: bytes, ss_x: bytes, ct_x: bytes, pk_x: bytes) -> bytes:
    """Returns SHA3-256(ss_M || ss_X || ct_X || pk_X || XWingLabel).

    Args:
      ss_m: The ML-KEM-768 shared secret.
      ss_x: The X25519 shared secret.
      ct_x: The X25519 ephemeral public key.
      pk_x: The recipient X25519 public key.

    Raises:
      ValueError: An input is not 32 bytes long.
    """
    for value in (ss_m, ss_x, ct_x, pk_x):
        if len(value) != X25519_SIZE:
            raise ValueError("X-Wing combiner inputs must be 32 bytes each")
    return hashlib.sha3_256(ss_m + ss_x + ct_x + pk_x + XWING_LABEL).digest()


def _mlkem768_encapsulate(public_key: bytes) -> tuple[bytes, bytes]:
    key = mlkem.MLKEM768PublicKey.from_public_bytes(public_key)
    return key.encapsulate()


def encapsulate(
    public_key: bytes,
    *,
    x25519_ephemeral: x25519.X25519PrivateKey | None = None,
    mlkem_encapsulate: MlKemEncapsulate | None = None,
) -> Encapsulation:
    """Encapsulates a fresh shared secret to an X-Wing public key.

    Args:
      public_key: The 1216-byte KEM_XWING public key, ML-KEM-768 public key
        followed by the X25519 public key, as Cloud KMS returns it in the
        XWING_RAW_BYTES format.
      x25519_ephemeral: Test hook that fixes the ephemeral X25519 key.
      mlkem_encapsulate: Test hook that replaces the randomized ML-KEM-768
        encapsulation.

    Returns:
      The 1120-byte ciphertext and the 32-byte shared secret.

    Raises:
      ValueError: The public key has the wrong length or is malformed.
    """
    if len(public_key) != PUBLIC_KEY_SIZE:
        raise ValueError(
            f"X-Wing public key must be {PUBLIC_KEY_SIZE} bytes, "
            f"got {len(public_key)}"
        )
    pk_m = public_key[:MLKEM768_PUBLIC_KEY_SIZE]
    pk_x = public_key[MLKEM768_PUBLIC_KEY_SIZE:]
    ephemeral = x25519_ephemeral or x25519.X25519PrivateKey.generate()
    ct_x = ephemeral.public_key().public_bytes_raw()
    ss_x = ephemeral.exchange(x25519.X25519PublicKey.from_public_bytes(pk_x))
    ss_m, ct_m = (mlkem_encapsulate or _mlkem768_encapsulate)(pk_m)
    if len(ct_m) != MLKEM768_CIPHERTEXT_SIZE:
        raise ValueError("ML-KEM-768 ciphertext has the wrong length")
    return Encapsulation(
        ciphertext=ct_m + ct_x,
        shared_secret=combiner(ss_m, ss_x, ct_x, pk_x),
    )


def _expand_seed(
    seed: bytes,
) -> tuple[mlkem.MLKEM768PrivateKey, x25519.X25519PrivateKey]:
    if len(seed) != SEED_SIZE:
        raise ValueError(f"X-Wing seed must be {SEED_SIZE} bytes")
    expanded = hashlib.shake_256(seed).digest(96)
    sk_m = mlkem.MLKEM768PrivateKey.from_seed_bytes(expanded[:64])
    sk_x = x25519.X25519PrivateKey.from_private_bytes(expanded[64:])
    return sk_m, sk_x


def public_key_from_seed(seed: bytes) -> bytes:
    """Returns the X-Wing public key for a 32-byte decapsulation seed."""
    sk_m, sk_x = _expand_seed(seed)
    return (
        sk_m.public_key().public_bytes_raw()
        + sk_x.public_key().public_bytes_raw()
    )


def decapsulate_with_seed(seed: bytes, ciphertext: bytes) -> bytes:
    """Decapsulates locally with a 32-byte seed. For tests only.

    In production the decapsulation key never leaves Cloud KMS; see the kms
    module.
    """
    if len(ciphertext) != CIPHERTEXT_SIZE:
        raise ValueError(f"X-Wing ciphertext must be {CIPHERTEXT_SIZE} bytes")
    sk_m, sk_x = _expand_seed(seed)
    ct_m = ciphertext[:MLKEM768_CIPHERTEXT_SIZE]
    ct_x = ciphertext[MLKEM768_CIPHERTEXT_SIZE:]
    pk_x = sk_x.public_key().public_bytes_raw()
    ss_m = sk_m.decapsulate(ct_m)
    ss_x = sk_x.exchange(x25519.X25519PublicKey.from_public_bytes(ct_x))
    return combiner(ss_m, ss_x, ct_x, pk_x)
