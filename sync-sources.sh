#!/bin/bash

set -euo pipefail

STATE="$HOME/Library/Application Support/RitvaraRenewal"
STAGE=$(mktemp -d "$STATE/sync.XXXXXX")
trap 'rm -rf -- "$STAGE"' EXIT

/usr/bin/open -g -j -n "$STATE/Ritvara Sync.app" --args "$STAGE"
for (( attempt = 0; attempt < 30; attempt++ )); do
    [[ -f "$STAGE/result" ]] && break
    sleep 1
done

if [[ ! -f "$STAGE/result" ]]; then
    echo "Source synchronization timed out."
    exit 1
fi

if [[ $(cat "$STAGE/result") != ok ]]; then
    cat "$STAGE/result"
    exit 1
fi

# Atomically exchange the validated copy with the active build source.
/usr/bin/python3 - "$STAGE/source" "$STATE/source" <<'PY'
from ctypes import CDLL, c_char_p, c_int, c_uint, get_errno
from os import fsencode, strerror
import sys

at_fdcwd = -2
rename_swap = 0x00000002
swap = CDLL(None, use_errno=True).renameatx_np
swap.argtypes = [c_int, c_char_p, c_int, c_char_p, c_uint]
swap.restype = c_int
if swap(at_fdcwd, fsencode(sys.argv[1]), at_fdcwd, fsencode(sys.argv[2]), rename_swap):
    error = get_errno()
    raise OSError(error, strerror(error))
PY

echo "OK: Ritvara source synchronized."
