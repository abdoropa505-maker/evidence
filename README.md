# Evidence

Three pieces of work. Each entry says what it claims, where you can see it happen, the command that reproduces it, and what it does not prove.

Every number on this page comes from the artifact linked beside it. Nothing here is a claim about how good the work is.

| # | Entry | Artifact |
| --- | --- | --- |
| 1 | iDroid kernel: the cdhash comes from the strongest CodeDirectory, the way XNU does it | [tiann/iDroid#6357](https://github.com/tiann/iDroid/pull/6357) |
| 2 | iDroid kernel: an open can reach a file the container check did not judge. Found, tested, closed | [tiann/iDroid#6353](https://github.com/tiann/iDroid/pull/6353) |
| 3 | Central Agent Brain: back up, delete the whole directory, restore, compare digests | [run log](artifacts/backup-restore-20270101T080521Z.txt) and [script](artifacts/backup-restore-scenario.sh) |

Checked on 2027-01-01.

---

## 1. iDroid kernel: the cdhash comes from the strongest CodeDirectory

**Claim.** XNU chooses which CodeDirectory a cdhash comes from by hash strength, not by slot order. `hashPriorities[]` in `bsd/kern/ubc_subr.c` is SHA1, SHA256_TRUNCATED, SHA256, SHA384, and `cs_validate_csblob()` keeps the candidate with the highest `hash_rank()`. iDroid's parser only ever took the cdhash from a SHA-256 directory, so a binary signed with SHA-384 answered `csops(CS_OPS_CDHASH)` with 20 zero bytes while `csops(CS_OPS_STATUS)` still reported `CS_VALID`, and a binary carrying both SHA-256 and SHA-384 got the SHA-256 hash where XNU answers with the SHA-384 one. The change ranks the directories the way XNU does and takes the cdhash with that directory's own hash.

**Artifact.**

- Pull request: https://github.com/tiann/iDroid/pull/6357, open, 5 commits, 3 files, +423 −47, head `e61ada69638a4a9f57127187d583a8ffcf5d929d`
- Automated review: the first review passed all stages with 1 Minor and 1 Nit. The follow-up review on this head reports "All stages passed" and "No reportable code issues found." Both reviews are read-only; they do not run the code.
- CI on that head: 17 checks, 11 passed, 6 skipped, 0 failed, including `guest` and `local`. Per-check record: https://github.com/tiann/iDroid/commit/e61ada69638a4a9f57127187d583a8ffcf5d929d/checks
- XNU reference: https://github.com/apple-oss-distributions/xnu/blob/f6217f891ac0bb64f3d375211650a4c1ff8ca1ea/bsd/kern/ubc_subr.c#L225-L244, `hashPriorities[]` and `hash_rank()`
- Test: `tests/host/codesigntest.cpp`, 137 checks, 0 failures

Before and after, on synthetic signatures:

| case | before | after |
| --- | --- | --- |
| SHA-384 only | `has_cdhash=0`, cdhash `0000000000000000000000000000000000000000` | `has_cdhash=1`, cdhash `3ce032592aaef0c64c48e54d7e89642cd89bdbbb` |
| SHA-256 + SHA-384 | `has_cdhash=1`, cdhash `edd243ca0096037d8d73c1e139b3c05f1bdcd197` (SHA-256) | `has_cdhash=1`, cdhash `3ce032592aaef0c64c48e54d7e89642cd89bdbbb` (SHA-384) |

The expected value was computed outside the code, with `hashlib.sha384(cd).hexdigest()[:20]` on the same synthetic CodeDirectory: `3ce032592aaef0c64c48e54d7e89642cd89bdbbb`.

**Reproduce.**

```sh
git clone --filter=blob:none https://github.com/tiann/iDroid.git
cd iDroid
git fetch origin pull/6357/head:pr6357
git checkout pr6357
c++ -std=gnu++20 -O2 -fno-exceptions -fno-rtti tests/host/codesigntest.cpp -o /tmp/cs && /tmp/cs
```

It prints 137 lines that start with `ok `, none that start with `not ok`, and ends with `codesigntest: PASS`.

**What it does not prove.**

- The kernel was built, not booted. Nothing here says how a real guest behaves with it. What a device would show: the guest boots, apps launch, and for a running process `csops(CS_OPS_CDHASH)` equals the cdhash Security.framework derives from that process's file.
- It does not explain any report of a signature being rejected, and no such report was measured with this change.
- XNU rejects a signature that carries two CodeDirectories of the same hash type. This change keeps the first one, as before. Matching that rejection is not part of it.
- The pull request is open, not merged.

## 2. iDroid kernel: an open can reach a file the container check did not judge

**Claim.** `do_open_impl()` asks the sandbox policy about the resolved path string and then opens that same string by name. The host looks every name up again, so another thread of the same app can put a symbolic link where a path component was, between the check and the open: the check answers about the app's own file and the open reaches another app's container, or a host file outside the guest root. A host test shows the case is real and that a guard on the open closes it. The change that held the folder across the open is closed, not merged.

**Artifact.**

- Pull request: https://github.com/tiann/iDroid/pull/6353, closed, not merged. 6 commits, 6 files, +398 −3, head `da0fd3c53655a237bf844c6a94d733763ab2e4c5`. The branch and its pull ref are still readable.
- Test: `tests/host/opentoctou.cpp`, new in the branch. It shows the unguarded open reaching another app's file and a host file outside the guest root, and then that the pinned folder stops it.
- The closing comment, written on the pull request at 2027-01-01T08:27:56Z, gives the reason: the change reaches existing open paths (the locked-open helper, `/.vol` file-ID opens, the PTY master, and the descriptor budget), and there was no environment to run the guest tests that cover them. It was closed rather than guessed at on CI.

**Reproduce.**

```sh
git clone --filter=blob:none https://github.com/tiann/iDroid.git
cd iDroid
git fetch origin pull/6353/head:pr6353
git checkout pr6353
g++ -std=gnu++20 -O2 -fno-exceptions -fno-rtti -o /tmp/oc \
    tests/host/opentoctou.cpp kernel/path.cpp kernel/darwin.cpp
/tmp/oc
```

It prints 12 lines that start with `PASS`, none that start with `FAIL`, and ends with `opentoctou: the open reaches the file the check judged`. Among them:

```
PASS: the folder the last component is in pins
PASS: the unguarded open reaches another app's file, so the case is real
PASS: a folder that became a link is refused, not held
PASS: the other app's file is not truncated
PASS: the host file outside the guest root is not truncated
opentoctou: the open reaches the file the check judged
```

With the pin removed, that is `pin_folder()` returning no folder, the same test prints 4 lines that start with `FAIL`, 5 with `PASS`, exits 1, and its last line becomes `opentoctou: a name changed under the check still reaches its target`.

**What it does not prove.**

- Closed, not merged. Nothing on this page says the project should take it.
- The guard was never run against the four existing open paths it touches. That is the reason it was closed, and it is still true.
- Nothing was run on a device or inside a guest. The test is a host test on x86-64.
- Both sides of the swap run under the same user as the host process: `kernel/bsd_fs.cpp:1537-1538` says the guest's owner and mode are the ones that count, because "every guest user is the one host user", and `kernel/bsd.cpp:464` says guest processes share the host UID. So this is a path-handling bug between containers, not a crossing of a user boundary.
- It changes behaviour: a name that changes under the open answers `ELOOP` or `ENOENT` after the retries, where the open used to succeed.
- The guard measured 2.59 times the cost of a plain open on a ten-component path: 2018 ns/op against 5229 ns/op over 20,000 iterations.

## 3. Central Agent Brain: back up, lose the directory, restore, compare

**Claim.** `brainctl backup` writes one archive: the database, the security log and the anchors, with a manifest holding every member's sha256 and a digest over every row of every table. `brainctl restore` rebuilds the brain from that archive and prints the expected and the actual value of each check side by side. In the run below the whole directory was deleted, the restore went into an empty directory, and the digest over every row of every table was the same before and after.

**Artifact.** Two files in this repository:

- [artifacts/backup-restore-scenario.sh](artifacts/backup-restore-scenario.sh), the script that runs the sequence and prints the numbers.
- [artifacts/backup-restore-20270101T080521Z.txt](artifacts/backup-restore-20270101T080521Z.txt), the log of one run on 2027-01-01T08:05:22Z, Linux x86-64, go1.26.6.

| check | value |
| --- | --- |
| archive sha256 | `16408edf928a12daa25a6d1c87c6adb91d8b22bf5feb33c32d48113ba60c84ef` |
| state digest before the loss | `877fadbd26fddffa535163f2cd65882d5c6d46fdfbfc0237753948dfc17a4361` |
| state digest after the restore | `877fadbd26fddffa535163f2cd65882d5c6d46fdfbfc0237753948dfc17a4361` |
| checks after restore | 42 run, 0 failed |
| audit head and seq | `cc514fdcc6e8ae6ab11a8e73eccb12abdcbe686c23485ec72733dfee1ffeae1d`, 7, the same on both sides |
| a damaged archive | restore exits 1, "the archive is damaged: nothing was restored", target not created |

**Reproduce.**

```sh
brainctl backup        --db brain.db --out brain.brainbak
brainctl backup-verify --from brain.brainbak
brainctl restore       --from brain.brainbak --to DIR
scripts/backup-restore-scenario.sh out.txt   # the whole sequence above, run from the repository root
```

**What it does not prove.**

- **The source is private.** The script and the log are published here, but the program they run is not, so this run cannot be reproduced independently. You can read the procedure and the numbers it printed. You cannot execute them. That is the limit of this entry.
- A backup does not make the original trustworthy. If the database was tampered with before the backup, the archive is a faithful copy of a tampered database. The off-machine anchor that would catch that is not configured.
- Whoever holds both the database and the archive can replace both.
- Nothing is scheduled. The command is run by hand.

---

Nothing on this page is supported by anything except the link beside it. If a link stops working or a number stops matching, that entry is wrong until it is fixed.
