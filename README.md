# Evidence

Five entries, and one thing we do not claim. Each entry says what it claims, where you can see it happen, the command that reproduces it, and what it does not prove.

Every number on this page comes from the artifact linked beside it. Nothing here is a claim about how good the work is.

| # | Entry | Artifact |
| --- | --- | --- |
| 1 | iDroid kernel: the cdhash comes from the strongest CodeDirectory, the way XNU does it | [tiann/iDroid#6357](https://github.com/tiann/iDroid/pull/6357) |
| 2 | iDroid kernel: an open can reach a file the container check did not judge. Found, tested, closed | [tiann/iDroid#6353](https://github.com/tiann/iDroid/pull/6353) |
| 3 | Central Agent Brain: back up, delete the whole directory, restore, compare digests | [run log](artifacts/backup-restore-20270101T080521Z.txt) and [script](artifacts/backup-restore-scenario.sh) |
| 4 | iDroid: eight changes merged on 2 January, and the host test that came with each | table below |
| 5 | iDroid kernel: a read open answers by the guest's mode, and the refusal keeps a record lock | [tiann/iDroid#5906](https://github.com/tiann/iDroid/pull/5906) |

Entries 1 to 3 were checked on 2027-01-01, entries 4 and 5 on 2027-01-02.

---

## 1. iDroid kernel: the cdhash comes from the strongest CodeDirectory

**Claim.** XNU chooses which CodeDirectory a cdhash comes from by hash strength, not by slot order. `hashPriorities[]` in `bsd/kern/ubc_subr.c` is SHA1, SHA256_TRUNCATED, SHA256, SHA384, and `cs_validate_csblob()` keeps the candidate with the highest `hash_rank()`. iDroid's parser only ever took the cdhash from a SHA-256 directory, so a binary signed with SHA-384 answered `csops(CS_OPS_CDHASH)` with 20 zero bytes while `csops(CS_OPS_STATUS)` still reported `CS_VALID`, and a binary carrying both SHA-256 and SHA-384 got the SHA-256 hash where XNU answers with the SHA-384 one. The change ranks the directories the way XNU does and takes the cdhash with that directory's own hash.

**Artifact.**

- Pull request: https://github.com/tiann/iDroid/pull/6357, merged on 2027-01-02T02:15:07Z by tiann into `main`, merge commit `5cd97f30449e14afb4681fe71bb16be1829d649e`. 5 commits, 3 files, +423 −47, head `e61ada69638a4a9f57127187d583a8ffcf5d929d`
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
- Merged on 2 January, after the newest release (v0.15.2, published 2027-01-01T13:41:23Z), so no release carries it yet.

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

## 4. iDroid: eight changes merged on 2 January

**Claim.** Eight pull requests of mine were merged into tiann/iDroid on 2 January 2027, between 02:08:55Z and 02:15:32Z, all by the project's owner tiann. Five change the kernel, one changes the installer, one adds a test, one changes a documentation file. Seven of the eight carry a test that names the behaviour the change is about.

**Artifact.**

| PR | what changed | files | test in the same change | merged (UTC) | merge commit |
| --- | --- | --- | --- | --- | --- |
| [#6360](https://github.com/tiann/iDroid/pull/6360) | `KNOWN-ISSUES.md`: a note on the ref-key refusal | 1, +3 | none, documentation | 02:08:55 | `7a9f8e02365cd50b883520b2b255c4c38cf0d08f` |
| [#6189](https://github.com/tiann/iDroid/pull/6189) | `tests/host/test_spawn_console.py`: holds the spawn OPEN action to its console exception | 1, +223 | the test itself | 02:09:01 | `7d100fe9428dbef34321384666c1855fad8f1683` |
| [#6282](https://github.com/tiann/iDroid/pull/6282) | installer: an app that links Intents.framework is granted `com.apple.developer.siri` | 5, +275 −31 | `adhocsigntest.cpp`, `signtest.cpp` | 02:14:36 | `6d5d55f0a598d661bb4566d72c148dad23a16b44` |
| [#6227](https://github.com/tiann/iDroid/pull/6227) | `kernel/mach.cpp`: `task_name_for_pid` answers only the task itself, root, a caller with the same real and effective uid, or the entitlement | 2, +91 −5 | `taskporttest.cpp` | 02:14:42 | `a69b6d58c2274f5c47cbba63d6e616dcce7be23f` |
| [#6357](https://github.com/tiann/iDroid/pull/6357) | `kernel/codesign.cpp`: the cdhash from the strongest CodeDirectory (entry 1) | 3, +423 −47 | `codesigntest.cpp` | 02:15:07 | `5cd97f30449e14afb4681fe71bb16be1829d649e` |
| [#6365](https://github.com/tiann/iDroid/pull/6365) | `kernel/proc.cpp`: `idroid-anisetted`, the name the package installs, is a protected daemon | 2, +3 −3 | `locktest.cpp` | 02:15:12 | `08dfe61cc6805e653f5c7ec689d75f9bdcfbd4b5` |
| [#6411](https://github.com/tiann/iDroid/pull/6411) | `kernel/iosurface.cpp`: the lead an `IOSurfaceOffset` puts before the rows is backed on top of the size the creator gave, not taken out of it | 2, +28 −7 | `iosurfacetest.cpp` | 02:15:19 | `79db3231e748cd8c5fd76fd7de622ae7ed118473` |
| [#6444](https://github.com/tiann/iDroid/pull/6444) | `kernel/mig.cpp`: `host_get_special_port`, `host_set_special_port` and `host_get_io_main` are served only from the host or host_priv port, and a set only from root | 2, +98 −6 | `specialporttest.cpp` | 02:15:32 | `00ad8a9f028c26389e32578731856d15ba55eec4` |

**Reproduce.** The host tests are built for aarch64 Linux; the whole suite is:

```sh
git clone --filter=blob:none https://github.com/tiann/iDroid.git
cd iDroid
git checkout 00ad8a9f028c26389e32578731856d15ba55eec4
IDROID_TARGET=local scripts/test-host.sh
```

Each C++ test prints a line only when a check fails (`FAIL <what>: <got>, not <want>`) and the run ends with `done`; a failure exits non-zero. The Python test in #6189 is `python3 -m unittest discover -s tests/host -p 'test_*.py'`.

**What it does not prove.**

- Merged means the project's owner took the change. It does not say the change is right, and it says nothing about a device: every test here is a host test, and no guest was booted and no device ran any of this.
- A test that ships with a change does not show the change was needed. None of these tests was run against the code from before its change here.
- The check runs after these merges are not part of this entry: most were cancelled when the next merge landed, and the `checks` job on #6365's merge commit reports a failure whose log we did not read.
- #6360 changes no behaviour: it is a line in a list of known issues.

## 5. iDroid kernel: a read open answers by the guest's mode, and the refusal keeps a record lock

**Claim.** Every guest process shares one Linux uid, so the mode the firmware records for a file is kept beside it in `user.idroid.mode` and the kernel applies it itself. `access(2)` answered by that mode and a write open checked it; a read open did not, so `open(path, O_RDONLY)` on another app's `0600` store returned a descriptor while `access(path, R_OK)` said `EACCES`. The change answers a read open by the same mode. A host test shows the refusal, and shows that refusing the open does not release a record lock the caller already holds on the file.

**Artifact.**

- Pull request: https://github.com/tiann/iDroid/pull/5906, open, not merged. 3 commits, 4 files, +169 −10, head `daa3e93fd7aecca606c417c08bd57bb5191e28ef`
- The change in `kernel/bsd.cpp`: `write_denied()` becomes `mode_denied()`, which takes the bit asked of the class (4 read, 2 write, 1 execute); `write_denied()` stays as a wrapper over it with 2, so its four call sites are unchanged. `checked_write_open()` checks the descriptor after a read open too and closes it when the mode refuses, skipped for `O_PATH`, which opens no data, and for a process the sandbox already exempts.
- The check is decided on the pinned `O_PATH` descriptor, before any data descriptor exists. Closing any descriptor of an inode releases every POSIX record lock the process holds on it, so a check that opened and closed a data descriptor would have dropped the caller's locks.
- Test: `tests/host/modeopentest.cpp`, new, +133. It runs four cases through the syscall layer: the app's own file opens for reading; another app's `0600` store is refused with `EACCES` and `access(2)` answers the same; the owner opens its own file and takes a write record lock with `fcntl`; after another app is refused that file, a forked child's `F_GETLK` still reports the lock held.
- CI on that head: 17 checks, 11 passed, 6 skipped, 0 failed (fetched 2027-01-02).
- Review: three reviews on 30 December asked for changes to the approach. The comment of 2027-01-02T08:01:10Z says the three points are answered and the regression test is in. No review has run since.

**Reproduce.**

```sh
git clone --filter=blob:none https://github.com/tiann/iDroid.git
cd iDroid
git fetch origin pull/5906/head:pr5906
git checkout pr5906
IDROID_TARGET=local scripts/test-host.sh
```

On aarch64 Linux, that builds and runs the host tests including `modeopentest`. The test prints a line only when a check fails and ends with `done`; the run as a whole ends with locktest's `done`.

**What it does not prove.**

- Host test, no device. Nothing here shows a guest booting and an app's `open(2)` being refused on a phone. That is what a device would show.
- The lock is a POSIX record lock on the host inode, taken through `fcntl` by the test's own process and read by a child it forks. It says the refusal does not close the descriptor that holds the lock. It says nothing about record locks taken by guest processes.
- The change covers ordinary read opens only: `O_PATH` opens and sandbox-exempt processes are skipped on purpose, and nothing here says those paths are safe.
- Open, not merged, and not reviewed since the commit that answers the review.
- The test is new with the change; nobody here ran it against the code from before the change.

---

## What we do not claim

**A test that passes with and without the change proves nothing.** On 2 January a patch for [steelbrain/metal2vulkan](https://github.com/steelbrain/metal2vulkan) was to free a pass's framebuffers before the render pass object they were made with, and a test came with it. The test was run on base `9d1c797c` with only the test applied, and again with the fix applied. It passed both times: exit 0, "1 passed; 0 failed", 3.72 s and 5.09 s, on lavapipe (LLVM 22.1.2). With both lists cut to two entries, the third pass evicts the first pass and the first framebuffer at the same moment, so the free order the test asserts holds either way. The test never reaches the case the fix changes. The patch was dropped and nothing was sent to the project.

That one cannot be re-run from outside: the runs are in a private repository, so they answer only to the account that holds it. What is published here is the outcome, not the artifact.

---

Nothing on this page is supported by anything except the link beside it, except the entry above, which says where it cannot be checked. If a link stops working or a number stops matching, that entry is wrong until it is fixed.
