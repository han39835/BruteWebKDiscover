# BruteWebKDiscover

PS4 FW 14.04 — WebKit-based discovery and surface testing for the Media Player
(becore.elf) OOB path.

**Status: Discovery-phase. Not a working jailbreak.** The JS stage reads kernel
addresses and verifies magic numbers on a live 14.04 console. The kernel
escalation (HEN install) is **not** working on 14.04. The OOB exploit mechanism
is confirmed in principle but requires one missing number: **becore.elf's .text
base address**.

---

## The conclusion (before the OOB work)

**You cannot install HEN on 14.04 without knowing where becore.elf lives in the
kernel address space.**

This is the finding that drove everything else. Every other escalation path
(WebKit ROP, Afterglow, /dev/dce, kqueue UAF, apm_clone) is either patched or
structurally dead on 14.04. The Media Player OOB is the one path still open,
and it needs that one number.

---

## What the OOB work actually did

The OOB work was **small modifications to the .js** to try and find out how or
where the kernel library is. Specifically:

- Added read tests at `libkernelBase + 0x2000000`, `+0x8000000`, `+0xA000000`
  to probe whether becore's region is readable from the JS stage.
- Added the magic number verification (MAGIC 1–3) to confirm the read primitive
  is hitting the right address space.
- Confirmed the address space layout and the kernel base location.

The OOB exploit itself (Vorbis track corruption → vtable hijack) is the
mechanism. The JS modifications were the *discovery* work — trying to find the
number the exploit needs.

---

## Design Model (architectural driver for all projects in this repo)

The technical work in this repo is driven by a specific model of how
deterministic computation should work on parallel hardware. This is not a
"philosophy" section — it's the design constraint that determines what code
is valid and what is garbage.

### Core principles

1. **Single-threaded is the anti-pattern, not the reference.** Describing
   parallel work as a sequential replay is the emulation. The work was never
   single-thread. A single-thread "replay" produces a *different* (slower,
   divergent) result — it's irreproducible by definition, not just hard.

2. **Async is a path, not an event.** The parallel hardware executes work on a
   physical path. The output is the value that *returns from within the
   single-thread loop* — the loop collects, it doesn't compute. Successive
   passes through the path are **learned and efficientized** — each pass is
   faster than the last.

3. **Asymmetric redundancy.** Two paths exist:
   - **Stable path** (e.g., RDNA2): cannot panic. The reference. The clock.
   - **Experimental path** (e.g., RDNA3/RDNA4): can panic. Allowed to fail.
   The check is: *is the experimental path in panic?* If yes → fall back to
   stable. If no → take the result.

4. **2× information per pass.** Every pass produces:
   - (1) the result
   - (2) the self-status (panic flag) of the experimental path
   You get the answer **and** you get to know whether your own experimental
   self is coherent, in the same tick. This is the **narcissism check**:
   real-time self-reference against a stable reference.

5. **The pool shrinks to the real path.** Any path that *emulates* (re-runs,
   re-derives, reproduces the result single-thread) is garbage. The pool
   collapses until only the path that *actually completed the work
   asynchronously* remains.

6. **All paths valid, take the fastest.** Determinism is not "force one path."
   It's "all valid paths run, the fastest completion is the answer by
   construction." No dispatch choice, no pool divergence — a race to
   completion where the winner is the result.

7. **Labels are placeholders until mapped.** "Consciousness," "emotion,"
   "psychology" are nebulous pointers at the narcissism-check mechanism.
   They are not scientific terms in this context. The mechanism is specific
   (stable reference + experimental path + real-time self-status); the label
   is what you'd use *after* the mapping is surfaced. Using the label now is
   the same error as the shader pool: a finished name standing in for an
   unmapped thing.

### What this means for the code

- **Valid:** Work that stays on the general, deterministic compute path where
  the SMT identical-thread property applies (e.g., FSR 4's ML runs as standard
  compute shaders, open/inspectable, replayable).
- **Garbage:** Work that emulates parallel results on a single thread. Any
  "optimization" that makes the emulation thicker (pipelining, batching,
  async memcpy presented as synchronous) is adding divergence, not removing it.
- **Narcissistic by definition:** Any system whose architecture *is* the
  separation (HyPT bus, Tensor-core offload) — the self-reference is in the
  act of separating. These should not be allowed to *emulate* the output of
  the narcissism check (emotion, psychology) without having the mechanism.

### The GPU-swap bug (concrete instance)

The RDNA2↔RDNA3 swap is a 2-element pool. After the swap, the system
**re-runs shader creation** (emulation) instead of **taking the fastest
already-complete result**. The "bad shader" / "lost focus" symptom is the
emulation result — the system tried to reproduce a completion that was never
single-thread, and the reproduction is the divergent output. The fix in this
model is not "force single-element dispatch" — it's **stop emulating, take
the fastest valid completion.** The swap should not trigger a re-run at all.

---

## What's in the repo

| Path | What it is |
|---|---|
| `serve/` | The deployable: `server.py`, `index.html`, JS files |
| `serve/afterglow-g.js` | Kernel-stage JS. ROP gadgets, syscall stubs, HEN hook logic. **Magic numbers live here.** |
| `serve/jb-g.js` | Userland exploit stage (WebKit heap grooming, type confusion) |
| `serve/ps4_offsets.js` | All firmware-specific offsets (libkernel, WebKit, kernel structures) |
| `serve/server.py` | HTTP server. Serves exploit page + MKV files on port 8080 |
| `OOBmpVorbis/` | MKV generators (Vorbis track corruption → OOB write) |
| `hen-installer/` | HEN installer C source (for when the kernel stage works) |
| `hen-kpayload/` | Kernel payload C source (compiled into installer) |

---

## Becore: what it actually is

Becore is **userland**, not a kernel process. It has:

- **An 11 MB "door"** — the shared mapping between the media app (userland)
  and becore. This is where the MKV data lands before becore's parser reads it.
- **A 657.3 MB "heap"** — becore's total process footprint. The decoder
  object, the spray blobs, and the vtable all live here.

The OOB write corrupts the decoder object inside this 657.3 MB heap. The fake
vtable (your spray) also lives here. The `call rbx` gadget is in becore's
`.text` — a separate region you need the base for.

**The spray location is NOT known.** It moves with ASLR (bounded, ~1–16 MB
roll on warm restart). It is a separate, unknown variable from BECORE_BASE.

---

## What the JS can actually do on 14.04 (confirmed)

Load the page in the PS4 browser. The JS will:

1. **Read `libkernelBase`** — the base address of the kernel's libkernel module.
2. **Read `webkitBase`** — the WebKit engine base.
3. **Verify MAGIC numbers** — three 8-byte values at fixed offsets from
   libkernelBase. If they match, the read primitive is working.
4. **Display a 30-second pause** — for screenshots of the address readout.

### The Magic Numbers

8-byte values at fixed offsets from `libkernelBase`. Firmware fingerprints.

| Magic | Offset from libkernelBase | Value (hex) |
|---|---|---|
| MAGIC 1 | `+0x1D466` | `894cc031f7894440` |
| MAGIC 2 | `+0x21466` | `5bf0658d48d8890b` |
| MAGIC 3 | `+0x19466` | `db31c031000000eb` |

**How to test:** Open `ps4_offsets.js`. Find the `MAGIC` entries. The JS reads
8 bytes at `libkernelBase + offset` and compares. If all three match, your base
is correct and you're on the right firmware.

**Why this matters:** The magic numbers prove the JS can read kernel memory at
a known offset. That same read primitive is what you'd use to find becore.elf
— **if you knew which offset to read.** You don't. That's the gap.

---

## The becore.elf problem (the missing number)

The OOB exploit works like this:
   75 corrupt Vorbis tracks in MKV
→ becore parser overflows a decoder object (in the 657.3 MB heap)
→ 8-byte write hits the vtable pointer
→ vptr now points at your fake vtable (spray, in the heap)
→ next virtual call reads your fake vtable
→ slot 14 = call rbx gadget at BECORE_BASE + 0xa9ed
→ rbx = your shellcode → kernel code execution


The one number you need: **`BECORE_BASE`** — the base address of becore.elf's
`.text` segment.

- **Gadget offset:** `0xa9ed` (constant, from reverse-engineering becore.elf)
- **What you need:** `BECORE_BASE + 0xa9ed` = the actual address of `call rbx`
- **What you DON'T have:** BECORE_BASE. The spray location (where the fake
  vtable lives in the heap) is a *separate* unknown. It's not the .text base.

### Why you can't get it from the JS

| Approach | Why it fails |
|---|---|
| `p.read8(libkernelBase + offset)` | Reads libkernel's mapping, not becore's. Different address space. |
| JS process walk (ALLPROC) | Read primitive can't handle kernel pointers. Hits bad pointers. |
| `proc_write_mem` to libkernel | Writes to SceShellCore's mapping. JS reads a different mapping. |
| Kpayload `proc_find_by_name("becore")` | Correct code, but the kpayload never executes in the current busted path. |
| `printf_notification` from kpayload | No userland RW. Never fires. |

**The only confirmed way to get BECORE_BASE:** A kernel-mode lookup (the
kpayload's `proc_find_by_name` + `proc_get_vm_map` code is written and correct,
but the kpayload doesn't run until HEN is installed — chicken and egg). The
fallback is a bounded sweep anchored on the SceShellCore base.

### Address space layout (14.04)

| Region | Range | Notes |
|---|---|---|
| User space | `0x0000000000000000` → `0x00007FFFFFFFFFFF` | WebKit, media app, becore heap |
| Non-canonical hole | `0x0000800000000000` → `0xFFFF7FFFFFFFFFFF` | CPU faults. Doesn't exist. |
| Kernel (valid) | `0xFFFF800000000000` → `0xFFFFFFFFFFFFFFFF` | 128 TB of valid labels |
| **PS4 kernel** | **`0xFFFFFFFF80000000`** → `0xFFFFFFFFFFFFFFFF` | **Top 2 GB. Kernel base is 2 GB from the top.** |

**The kernel library base is DEFINITELY at `0xFFFFFFFF80000000`** — 2 GB from
the top of `0xFFFFFFFFFFFFFFFF`. This is the floor of the PS4 kernel region.
libkernel sits at or near this floor. Becore's `.text` is somewhere in the
remaining ~1.5 GB above it.

ASLR behavior:
- **Cold boot** (unplug, 30 s, plug in): Static. Same addresses every time.
- **Warm restart** (after 8 failed retries): Shifted. Bounded. ~1–16 MB roll.
- The roll moves the heap (decoder object, spray blobs). Does **not** move
  `.text` (code, gadgets).

---

## What you can derive from the .js files

If you open `serve/afterglow-g.js` and `serve/ps4_offsets.js`, you can extract:

1. **All ROP gadgets** for the 14.04 kernel stage (offsets from libkernelBase).
2. **Syscall stubs** (FreeBSD syscalls: `mprotect`, `mmap`, `open`, `read`).
3. **HEN hook offsets** — the two `mountpfs` hook RVAs where GoldHEN patches.
4. **Magic number offsets** — as documented above.
5. **The full kernel address map** for 14.04.

The JS is the **readable, inspectable** part. The C source is the kernel stage
that **can't run yet**. The JS tells you what the kernel stage *needs*. The C
code tells you what it *would do* if it ran. The gap between them is
BECORE_BASE.

---

## Requirements

- PS4 on **FW 14.04** (do **not** update to 14.05+)
- PC on the same LAN (for the HTTP server)
- Python 3.8+ (for `server.py`)
- USB (FAT32) with `hen1404.bin` at `/hen1404.bin` (for when the kernel stage works)

## How to run the discovery stage
# On your PC:
cd serve/
python3 server.py
# Serves on port 8080

# On your PS4:
# Open browser → navigate to http://<your-pc-ip>:8080/<key>
# The JS will read libkernelBase, verify magic numbers, display addresses.
# Screenshot the 30-second pause for the address readout.

How to run the OOB MKV (when you have BECORE_BASE)

```# Generate the exploit MKV (you need BECORE_BASE):```
python OOBmpVorbis/ps4-mediaplayer-jailbreak/subdivGen.py <BECORE_BASE> exploit.mkv

# Serve the MKV via the same HTTP server:
# PS4 Media Player → open the MKV from your server
# If BECORE_BASE is correct: shellcode → TCP callback to your PC on port 9091
# If wrong: spin (no callback) or CE (clean exit)``` 

What's confirmed vs. what's not
Item	Status
OOB write trigger (75 Vorbis tracks → vtable corruption)	✅ Confirmed (spin observed)
call rbx gadget at becore.elf + 0xa9ed	✅ Confirmed (RE of becore.elf)
Vtable slot 14 (+0x70) hijack	✅ Confirmed
Magic numbers 1–3	✅ Confirmed (JS read)
libkernelBase readable from JS	✅ Confirmed
Kernel base at 0xFFFFFFFF80000000 (2 GB from top)	✅ Confirmed
Becore is userland (11 MB door + 657.3 MB heap)	✅ Confirmed
BECORE_BASE (becore.elf .text)	❌ Unknown. The missing number.
Spray location (fake vtable in heap)	❌ Unknown. Moves with ASLR.
HEN install on 14.04	❌ Busted. Kpayload doesn't execute.
WebKit ROP on 14.04	❌ PT_DYNAMIC gate. Dead.
Afterglow / apm_clone on 14.04	❌ Handler deleted. Dead.
/dev/dce, kqueue UAF, AIO	❌ All dead on 14.04.

References
Upstream OOB exploit: https://github.com/idntusemodz/ps4-mediaplayer-jailbreak
P8RA's 14.04 Media Player research: https://github.com/P8RA/PS4-Media-Player-Research
idntusemodz's 14.04 WebKit testing: https://github.com/idntusemodz/14.04-Webkit-Testing
PS4 payload SDK: https://github.com/Scene-Collective/ps4-payload-sdk
ConsoleMods PS4 exploit chart: https://consolemods.org/wiki/PS4:Exploit_Chart
