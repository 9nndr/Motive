// Written at build time by tools/write_build_hashes.sh: the SHA-256 of each native library this
// build shipped, so a patched library is caught at startup. Empty in a checkout that was never
// built, which skips that one check and leaves the certificate check in place.
const Map<String, String> expectedLibSha256 = {};
