#!/usr/bin/env bash
# Compare a distribution-authenticated package with the pinned static build.
set -euo pipefail
umask 077
cd "$(mktemp -d "${RUNNER_TEMP:?}/verify-apt.XXXXXXXX")"
apt-get -o APT::Get::AllowUnauthenticated=false download minisign
packages=(minisign_*.deb)
[[ ${#packages[@]} == 1 ]]
dpkg-deb -f "${packages[0]}" Package Version Architecture
dpkg-deb -x "${packages[0]}" extracted
verifier=extracted/usr/bin/minisign
"$verifier" -v
# Verify the upstream static package with the distribution-provided verifier.
archive=minisign-2.0.1-linux.tar.gz
for asset in "$archive" "$archive.minisig"; do
  curl -qfsSL --proto '=https' --max-time 45 --retry 2 \
    "https://github.com/jedisct1/minisign/releases/download/2.0.1/$asset" -o "$asset"
done
pub=RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3
meta=$("$verifier" -VHQ -P "$pub" -m "$archive")
[[ $meta == *$'\tfile:'"$archive"$'\thashed' ]]
echo "Verified the official Minisign release using Ubuntu's package"
printf 'X' >>"$archive"
if "$verifier" -VHQ -P "$pub" -m "$archive" &>/dev/null; then exit 1; fi
echo "Ubuntu's verifier rejected the modified archive"
