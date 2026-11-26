# recording-doctor — smoke tests for the recording stack.
#
# IMPORTANT: most checks probe the *ambient* environment (what's on PATH,
# env vars the session exported, symlinks the activations created), so the
# tools being tested (bitwig, wineloader, yabridgectl, sosci, wl-clipboard)
# are deliberately NOT added to runtimeInputs — otherwise the checks would
# trivially pass inside the doctor's own wrapper.  Only the doctor's own
# helper utilities go there.
{
  lib,
  writeShellApplication,
  rclone,
  patchelf,
  gawk,
  gnused,
}:
writeShellApplication {
  name = "recording-doctor";
  # Deliberately NOT adding errexit: the script reports every check instead
  # of aborting on the first non-zero test (see header of scripts/doctor.sh).
  # NB: writeShellApplication emits `set -o <name>`, so long option names.
  bashOptions = [
    "nounset"
    "pipefail"
  ];
  runtimeInputs = [
    rclone
    patchelf
    gawk
    gnused
  ];
  text = builtins.readFile ../scripts/doctor.sh;
  # `--cloud` opt-in makes rclone check the wasabi bucket reachability.
  meta = {
    description = "Smoke tests for the nixos-recording audio stack (Bitwig, yabridge, sosci, u-he)";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
