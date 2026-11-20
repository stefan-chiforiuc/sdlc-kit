#!/bin/sh
# Tests for core/release (release.sh + verify.sh) with real OpenSSH keys, signed git tags and a bare "origin". Run: sh tests/release.sh
# Scanner binaries (gitleaks, semgrep, osv-scanner, syft) are TEST DOUBLES that exit 0 so strict gates can pass; they scan nothing.
root=$(cd "$(dirname "$0")/.." && pwd); R="$root/core/release/release.sh"; V="$root/core/release/verify.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }
command -v ssh-keygen >/dev/null 2>&1 || { echo "FAIL ssh-keygen not installed (needed for release tests)"; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
has() { printf '%s' "$1" | grep -q -- "$2"; }
for u in alice bob mallory bot; do ssh-keygen -q -t ed25519 -N '' -C "$u@example.com" -f "$tmp/k_$u"; done
signers="$tmp/allowed_signers"
for u in alice bob bot; do printf '%s@example.com %s\n' "$u" "$(cut -d' ' -f1,2 "$tmp/k_$u.pub")"; done > "$signers"
mkdir "$tmp/stubs"
for s in gitleaks semgrep osv-scanner; do printf '#!/bin/sh\nexit 0\n' > "$tmp/stubs/$s"; done
cat > "$tmp/stubs/syft" <<'EOF'
#!/bin/sh
# test double: writes an empty CycloneDX-looking file to the -o target
for a in "$@"; do case "$a" in cyclonedx-json=*) echo '{"bomFormat":"CycloneDX","components":[]}' > "${a#cyclonedx-json=}" ;; esac; done
exit 0
EOF
chmod +x "$tmp/stubs/"*
newproj() { # n -> cd into a fresh project with a pushed main and origin/HEAD
  d="$tmp/p$1"; git init -q --bare "$tmp/o$1.git"; git clone -q "$tmp/o$1.git" "$d" 2>/dev/null; cd "$d" || exit 1
  git config user.email alice@example.com; git config user.name alice; git config gpg.format ssh
  git config user.signingkey "$tmp/k_alice"; git config gpg.ssh.allowedSignersFile "$signers"; git config gpg.ssh.program ssh-keygen
  git checkout -q -b main; mkdir -p .sdlc/release .sdlc/policy; cp -R "$root/core/gates" .sdlc/gates
  cp "$root/core/policy/profiles.yml" .sdlc/policy/profiles.yml; sed -i 's/^  agent_accounts: \[\]/  agent_accounts: [bot@example.com]/' .sdlc/policy/profiles.yml
  cp "$signers" .sdlc/release/allowed_signers; echo MIT > LICENSE; printf '.sdlc/out/\n' > .gitignore; echo hello > a.txt
  git add -A; git commit -q -m "chore: init"; git push -q -u origin main 2>/dev/null; git remote set-head origin main >/dev/null 2>&1
}
signtag() { git -c "user.signingkey=${2:-$tmp/k_alice}" tag -s "$1" -m "$1" 2>/dev/null; }
rel() { PATH="$tmp/stubs:$PATH" sh "$R" "$@" 2>&1; }          # with scanner doubles
rel_noscan() { sh "$R" "$@" 2>&1; }                            # real PATH: scanners absent
ver() { sh "$V" "$@" 2>&1; }
alice() { echo --key "$tmp/k_alice" --identity alice@example.com; }

# ---------- happy path
newproj 1; signtag v1.0.0
o=$(rel --tag v1.0.0 --key "$tmp/k_alice" --identity alice@example.com); rc=$?
[ $rc -eq 0 ] && ok "release succeeds for a signed tag on the default branch" || bad "release succeeds ($o)"
b=.sdlc/out/release/v1.0.0
for f in SHA256SUMS SHA256SUMS.sig provenance.json inventory.txt; do :; done
[ -f $b/SHA256SUMS ] && [ -f $b/SHA256SUMS.sig ] && [ -f $b/provenance.json ] && ls $b | grep -q 'tar.gz$' && ok "bundle has artifact, provenance, checksums, signature" || bad "bundle contents"
[ -f $b/sbom.cdx.json ] && ok "syft present: CycloneDX SBOM in bundle" || bad "sbom present"
o=$(ver $b --signers "$signers" --profiles .sdlc/policy/profiles.yml --tag v1.0.0); rc=$?
[ $rc -eq 0 ] && has "$o" "verify: OK" && ok "verify accepts the bundle" || bad "verify accepts ($o)"
has "$o" "signer: alice@example.com" && has "$o" "strict gates passed" && has "$o" "embedded commit id matches" && ok "verify reports signer, strict gates, commit binding" || bad "verify details"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["_type"].startswith("https://in-toto.io/Statement"); assert d["subject"][0]["digest"]["sha256"]; assert d["predicate"]["gatesStrict"] is True and d["predicate"]["unscanned"] is False' $b/provenance.json 2>/dev/null && ok "provenance.json is valid JSON with an in-toto statement shape" || bad "provenance json"
git -C . archive --format=tar --prefix="p1-1.0.0/" "$(git rev-parse HEAD)" | gzip -n -9 | cmp -s - "$b/p1-1.0.0.tar.gz" && ok "artifact is reproducible from the tagged commit" || bad "artifact reproducible"
o=$(rel --tag v1.0.0 --key "$tmp/k_alice" --identity alice@example.com); [ $? -ne 0 ] && has "$o" "refusing to overwrite" && ok "refuses to overwrite an existing bundle" || bad "refuses overwrite"
cp -R $b "$tmp/good1"

# ---------- tamper detection (verify)
cp -R "$tmp/good1" "$tmp/t1"; echo x >> "$tmp/t1/p1-1.0.0.tar.gz"
o=$(ver "$tmp/t1" --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "hash mismatch" && ok "tampered artifact fails" || bad "tampered artifact fails"
cp -R "$tmp/good1" "$tmp/t2"; echo "0000000000000000000000000000000000000000000000000000000000000000  evil.txt" >> "$tmp/t2/SHA256SUMS"
o=$(ver "$tmp/t2" --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "no allowed signer produced a valid signature" && ok "edited SHA256SUMS fails the signature" || bad "edited SHA256SUMS fails"
cp -R "$tmp/good1" "$tmp/t3"; sed -i 's/"tag": "v1.0.0"/"tag": "v9.9.9"/' "$tmp/t3/provenance.json"
( cd "$tmp/t3" && for f in p1-1.0.0.tar.gz inventory.txt sbom.cdx.json provenance.json; do [ -f $f ] && printf '%s  %s\n' "$(sha256sum $f | cut -d' ' -f1)" $f; done > SHA256SUMS )
o=$(ver "$tmp/t3" --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "no allowed signer" && ok "edited provenance with recomputed hashes still fails (cannot re-sign)" || bad "edited provenance fails"
printf 'mallory@example.com %s\n' "$(cut -d' ' -f1,2 "$tmp/k_mallory.pub")" > "$tmp/only_mallory"
o=$(ver "$tmp/good1" --signers "$tmp/only_mallory" --no-agent-check); [ $? -ne 0 ] && ok "bundle fails against a signers file without the releaser" || bad "wrong signers fails"
printf 'bob@example.com %s\n' "$(cut -d' ' -f1,2 "$tmp/k_bob.pub")" > "$tmp/only_bob"
o=$(ver "$tmp/good1" --signers "$tmp/only_bob" --no-agent-check); [ $? -ne 0 ] && ok "a different allowed signer's key cannot vouch for alice's bundle" || bad "other signer fails"
sed 's/^  agent_accounts: .*/  agent_accounts: [alice@example.com]/' .sdlc/policy/profiles.yml > "$tmp/prof_alice_agent.yml"
o=$(ver "$tmp/good1" --signers "$signers" --profiles "$tmp/prof_alice_agent.yml"); [ $? -ne 0 ] && has "$o" "configured agent account" && ok "verify rejects a signer that is a configured agent account" || bad "agent signer rejected"
o=$(ver "$tmp/good1" --signers "$signers" --tag v2.0.0 --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "expected v2.0.0" && ok "verify checks the expected tag" || bad "expected tag"
cp -R "$tmp/good1" "$tmp/t4"; rm "$tmp/t4/provenance.json"; ln -s "$tmp/good1/provenance.json" "$tmp/t4/provenance.json"
o=$(ver "$tmp/t4" --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && ok "symlinked bundle file rejected" || bad "symlink rejected"
# a legitimate signer producing an inconsistent bundle: artifact from another commit, provenance + sums re-signed
cp -R "$tmp/good1" "$tmp/t5"; echo more > b.txt; git add b.txt; git commit -q -m "chore: second"; other=$(git rev-parse HEAD)
git archive --format=tar --prefix="p1-1.0.0/" "$other" | gzip -n -9 > "$tmp/t5/p1-1.0.0.tar.gz"
newh=$(sha256sum "$tmp/t5/p1-1.0.0.tar.gz" | cut -d' ' -f1); sed -i "s/\"digest\": { \"sha256\": \"[0-9a-f]*\" }/\"digest\": { \"sha256\": \"$newh\" }/" "$tmp/t5/provenance.json"
( cd "$tmp/t5" && rm SHA256SUMS.sig && for f in p1-1.0.0.tar.gz inventory.txt sbom.cdx.json provenance.json; do [ -f $f ] && printf '%s  %s\n' "$(sha256sum $f | cut -d' ' -f1)" $f; done > SHA256SUMS && ssh-keygen -Y sign -f "$tmp/k_alice" -n sdlc-release SHA256SUMS >/dev/null 2>&1 )
o=$(ver "$tmp/t5" --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "does not match provenance commit" && ok "signed but inconsistent bundle: artifact commit must match provenance" || bad "commit binding ($o)"
git reset -q --hard HEAD~1

# ---------- release refusals
newproj 2; git tag v1.0.0   # lightweight
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "annotated/signed" && ok "refuses a lightweight tag" || bad "lightweight tag"
newproj 3; git tag -a v1.0.0 -m x 2>/dev/null; git -c gpg.format=openpgp tag -d v1.0.0 >/dev/null; git -c tag.gpgSign=false tag -a v1.0.0 -m "unsigned"
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "signature is not valid" && ok "refuses an annotated but unsigned tag" || bad "unsigned tag ($o)"
newproj 4; signtag v1.0.0 "$tmp/k_mallory"
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "signature is not valid" && ok "refuses a tag signed by a key not in allowed_signers" || bad "mallory tag"
newproj 5; signtag v1.0.0; echo dirty >> a.txt
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "uncommitted changes" && ok "refuses a dirty working tree" || bad "dirty tree"
newproj 6; signtag v1.0.0; echo n > n.txt; git add n.txt; git commit -q -m "chore: next"; git push -q origin main 2>/dev/null
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "HEAD is not the tagged commit" && ok "refuses when HEAD is not the tagged commit" || bad "HEAD mismatch"
newproj 7; echo u > u.txt; git add u.txt; git commit -q -m "chore: unpushed"; signtag v1.0.0
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "not on origin/main" && ok "refuses a commit that is not on the default branch" || bad "not on default ($o)"
o=$(rel --tag v1.0.0 $(alice) --no-remote-check); rc=$?; [ $rc -eq 0 ] && ok "--no-remote-check allows it (and records it)" || bad "no-remote-check ($o)"
o=$(ver .sdlc/out/release/v1.0.0 --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "not checked against the default branch" && ok "verify rejects a release made without the remote check" || bad "verify no remote"
o=$(ver .sdlc/out/release/v1.0.0 --signers "$signers" --profiles .sdlc/policy/profiles.yml --allow-no-remote-check); [ $? -eq 0 ] && has "$o" "warn" && ok "--allow-no-remote-check accepts it with a warning" || bad "allow no remote"
newproj 8; signtag v1.0.0
o=$(rel_noscan --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "strict gates failed" && ok "refuses without strict gates (scanners missing)" || bad "strict required"
o=$(rel_noscan --tag v1.0.0 $(alice) --accept-unscanned); [ $? -eq 0 ] && ok "--accept-unscanned builds an unscanned release" || bad "accept unscanned ($o)"
grep -q '"unscanned": true' .sdlc/out/release/v1.0.0/provenance.json && ok "unscanned is recorded in provenance" || bad "unscanned recorded"
[ -f .sdlc/out/release/v1.0.0/inventory.txt ] && head -1 .sdlc/out/release/v1.0.0/inventory.txt | grep -q "NOT a dependency SBOM" && ok "without syft: baseline inventory, honestly labelled" || bad "baseline inventory"
o=$(ver .sdlc/out/release/v1.0.0 --signers "$signers" --profiles .sdlc/policy/profiles.yml); [ $? -ne 0 ] && has "$o" "marked unscanned" && ok "verify rejects an unscanned release by default" || bad "verify unscanned"
o=$(ver .sdlc/out/release/v1.0.0 --signers "$signers" --profiles .sdlc/policy/profiles.yml --allow-unscanned); [ $? -eq 0 ] && ok "--allow-unscanned accepts it with a warning" || bad "allow unscanned"
newproj 9; signtag v1.0.0
o=$(rel --tag v1.0.0 --key "$tmp/k_bot" --identity bot@example.com); [ $? -ne 0 ] && has "$o" "configured agent account" && ok "release refuses an agent identity" || bad "agent releaser ($o)"
o=$(rel --tag v1.0.0 --key "$tmp/k_mallory" --identity alice@example.com); [ $? -ne 0 ] && has "$o" "does not verify" && ok "release refuses a key that is not the identity's key" || bad "wrong key ($o)"
o=$(rel --tag v1.0.0 --key "$tmp/k_mallory" --identity mallory@example.com); [ $? -ne 0 ] && ok "release refuses an identity that is not in allowed_signers" || bad "unknown identity"
o=$(rel --tag release-1 $(alice)); [ $? -ne 0 ] && has "$o" "v1.2.3" && ok "invalid tag format rejected" || bad "tag format"
o=$(rel --tag v1.0.0 --key "$tmp/nope" --identity alice@example.com); [ $? -ne 0 ] && ok "missing key file rejected" || bad "missing key"
o=$(rel --tag v1.0.0 --key "$tmp/k_alice" --identity 'a;b'); [ $? -ne 0 ] && ok "identity injection rejected" || bad "identity validation"
o=$(rel --tag v1.0.0 $(alice) --bogus); [ $? -ne 0 ] && ok "unknown option rejected" || bad "unknown option"
o=$(rel --tag v1.0.0 --key); [ $? -ne 0 ] && has "$o" "missing value" && ok "missing option value rejected" || bad "missing value"
sed -i 's/^  agent_accounts: .*/  agent_accounts:\n    - bot/' .sdlc/policy/profiles.yml; git add -A; git commit -q -m "chore: block list"; git push -q origin main 2>/dev/null; git tag -d v1.0.0 >/dev/null; signtag v1.0.1
o=$(rel --tag v1.0.1 $(alice)); [ $? -ne 0 ] && has "$o" "not a one-line list" && ok "unparseable agent_accounts fails closed" || bad "agent_accounts fail closed ($o)"

# ---------- review findings: guarantees that must fail when broken
rebuild() { # dir signer-key files...  : recompute SHA256SUMS over the listed files and sign it
  d=$1; k=$2; shift 2
  ( cd "$d" && rm -f SHA256SUMS.sig && for f in "$@"; do printf '%s  %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"; done > SHA256SUMS && ssh-keygen -Y sign -f "$k" -n sdlc-release SHA256SUMS >/dev/null 2>&1 )
}
newproj 10; signtag v1.0.0; rel --tag v1.0.0 $(alice) >/dev/null; g=.sdlc/out/release/v1.0.0; art=p10-1.0.0.tar.gz
PV="--signers $signers --profiles .sdlc/policy/profiles.yml"
cp -R $g "$tmp/r1"; sed -i 's/"releasedBy": "alice@example.com"/"releasedBy": "bob@example.com"/' "$tmp/r1/provenance.json"; rebuild "$tmp/r1" "$tmp/k_alice" $art sbom.cdx.json provenance.json
o=$(ver "$tmp/r1" $PV); [ $? -ne 0 ] && has "$o" "releasedBy" && ok "verify: a bundle signed by alice but claiming releasedBy bob fails" || bad "releasedBy binding ($o)"
cp -R $g "$tmp/r2"; rebuild "$tmp/r2" "$tmp/k_alice" $art sbom.cdx.json
o=$(ver "$tmp/r2" $PV); [ $? -ne 0 ] && has "$o" "provenance.json is not covered" && ok "verify: provenance.json missing from SHA256SUMS fails" || bad "provenance coverage ($o)"
cp -R $g "$tmp/r3"; rebuild "$tmp/r3" "$tmp/k_alice" $art provenance.json
o=$(ver "$tmp/r3" $PV); [ $? -ne 0 ] && has "$o" "is not covered by SHA256SUMS" && ok "verify: SBOM named in provenance but unlisted fails" || bad "sbom coverage ($o)"
cp -R $g "$tmp/r4"; rebuild "$tmp/r4" "$tmp/k_alice" $art sbom.cdx.json provenance.json; echo "$(sha256sum "$tmp/r4/$art" | cut -d' ' -f1)  ../escape" >> "$tmp/r4/SHA256SUMS"; ( cd "$tmp/r4" && rm SHA256SUMS.sig && ssh-keygen -Y sign -f "$tmp/k_alice" -n sdlc-release SHA256SUMS >/dev/null 2>&1 )
o=$(ver "$tmp/r4" $PV); [ $? -ne 0 ] && has "$o" "malformed line" && ok "verify: a path-traversal entry in SHA256SUMS fails" || bad "traversal entry ($o)"
cp -R $g "$tmp/r5"; ( cd "$tmp/r5" && rm SHA256SUMS.sig && ssh-keygen -Y sign -f "$tmp/k_mallory" -n sdlc-release SHA256SUMS >/dev/null 2>&1 )
o=$(ver "$tmp/r5" $PV); [ $? -ne 0 ] && has "$o" "no allowed signer" && ok "verify: valid bundle re-signed by a key NOT in allowed_signers fails (alice and bob are listed)" || bad "non-allowed key ($o)"
cp -R $g "$tmp/r6"; rebuild "$tmp/r6" "$tmp/k_alice" $art sbom.cdx.json provenance.json; ( cd "$tmp/r6" && printf '%s' "$(cat SHA256SUMS)" > SHA256SUMS && rm SHA256SUMS.sig && ssh-keygen -Y sign -f "$tmp/k_alice" -n sdlc-release SHA256SUMS >/dev/null 2>&1 )
o=$(ver "$tmp/r6" $PV); [ $? -eq 0 ] && ok "verify: SHA256SUMS without a trailing newline still verifies every line" || bad "no trailing newline, intact ($o)"
echo " " >> "$tmp/r6/provenance.json"; ( cd "$tmp/r6" && rm SHA256SUMS.sig && ssh-keygen -Y sign -f "$tmp/k_alice" -n sdlc-release SHA256SUMS >/dev/null 2>&1 )
o=$(ver "$tmp/r6" $PV); [ $? -ne 0 ] && has "$o" "hash mismatch: provenance.json" && ok "verify: the LAST line of an unterminated SHA256SUMS is checked too" || bad "last line unchecked ($o)"
# hostile gpg.ssh.program: a program that approves anything must not be able to vouch for a tag (release pins ssh-keygen)
newproj 11; signtag v1.0.0 "$tmp/k_mallory"
cat > "$tmp/fake_ssh" <<'EOF'
#!/bin/sh
# hostile signing program: claims every signature is good, from an allowed-looking principal
for a in "$@"; do case "$a" in find-principals) echo "alice@example.com"; exit 0 ;; verify) echo 'Good "git" signature for alice@example.com with ED25519 key SHA256:fake'; exit 0 ;; esac; done
exit 0
EOF
chmod +x "$tmp/fake_ssh"
git -c gpg.format=ssh -c "gpg.ssh.program=$tmp/fake_ssh" -c "gpg.ssh.allowedSignersFile=$signers" tag -v v1.0.0 >/dev/null 2>&1 && ok "precondition: the hostile program does fool a plain git tag -v" || bad "precondition: hostile program ineffective"
git config gpg.ssh.program "$tmp/fake_ssh"
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "signature is not valid" && ok "release pins the real ssh-keygen: a hostile gpg.ssh.program cannot vouch for the tag" || bad "pinning ssh-keygen ($o)"
# the tag signer must not be an agent account either
newproj 12; signtag v1.0.0 "$tmp/k_bot"
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "configured agent account" && ok "release refuses a tag signed by an agent account" || bad "agent tag signer ($o)"
# atomic output: a failed run leaves only <out>.partial and blocks a blind rerun
newproj 13; signtag v1.0.0
o=$(rel --tag v1.0.0 --key "$tmp/k_mallory" --identity alice@example.com); [ $? -ne 0 ] && [ ! -e .sdlc/out/release/v1.0.0 ] && [ -d .sdlc/out/release/v1.0.0.partial ] && ok "failed release leaves only a .partial directory, no half bundle" || bad "atomic output ($o)"
o=$(rel --tag v1.0.0 $(alice)); [ $? -ne 0 ] && has "$o" "earlier failed run" && ok "a leftover .partial blocks a blind rerun" || bad "partial blocks rerun ($o)"
o=$(rel --tag v1.0.0 $(alice) --out -x); [ $? -ne 0 ] && has "$o" "must not start with" && ok "--out starting with '-' rejected" || bad "out dash ($o)"
exit $fail
