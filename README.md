# BruteWebKDiscover

PS4 FW 14.04 — WebKit-based discovery and surface testing for the Media Player (becore.elf) OOB path.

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
## Full Chain — How HEN Actually Gets Loaded

This is NOT a single script. It's a pipeline with 4 stages. Each stage
depends on the previous one. If any link breaks, HEN does not load.
┌─────────────────────────────────────────────────────────────────┐
│ STAGE 1: GENERATE (your PC) │
│ │
│ python gen_bruteforce.py │
│ → outputs subdiv_mkv/*.mkv (75× A_VORBIS tracks each) │
│ → each MKV targets a different candidate ASLR base │
│ │
│ You need to pick ONE MKV (or sweep them all via USB) │
└────────────────────────────┬────────────────────────────────────┘
│
▼
┌─────────────────────────────────────────────────────────────────┐
│ STAGE 2: DELIVER (PS4) │
│ │
│ Put the chosen .mkv on a FAT32 USB stick │
│ → PS4 → Media Player → open the MKV │
│ │
│ The PS4's Vorbis parser loads all 75 tracks into the heap. │
│ Track 75 overflows outer_ctx + 0x308 → corrupts vtable ptr. │
│ (The PS4 does NOT need to "play" the audio. Loading is enough.)│
└────────────────────────────┬────────────────────────────────────┘
│
▼
┌─────────────────────────────────────────────────────────────────┐
│ STAGE 3: EXPLOIT (inside PS4 userland) │
│ │
│ Next virtual call → hits corrupted vtable slot 14 (+0x70) │
│ → jumps to call rbx gadget (becore.elf + 0xa9ed) │
│ → ROP chain fires: │
│ • writes BOOTSTRAP_1404 (142 bytes) to kernel space │
│ • patches LSTAR MSR → userland can now execute kernel code│
│ │
│ ⚠️ If ASLR base was wrong: nothing happens. PS4 is fine. │
│ You just try the next MKV from the brute set. │
└────────────────────────────┬────────────────────────────────────┘
│
▼
┌─────────────────────────────────────────────────────────────────┐
│ STAGE 4: HEN (kernel → userland) │
│ │
│ Kernel shellcode (now running via LSTAR redirect): │
│ • reads /dev/mmcblk0p2 (USB) │
│ • finds hen1404.bin at root of FAT32 │
│ • maps it into kernel space │
│ • calls its entry point │
│ │
│ HEN is now running. PS4 is jailbroken. │
└─────────────────────────────────────────────────────────────────┘   

## What you actually do (in order)

1. **Generate** the brute set on your PC
2. **USB stick** (FAT32) with:
   - One (or several) `.mkv` files from `subdiv_mkv/`
   - `hen1404.bin` at the root of the stick
3. **Plug USB into PS4** (on FW 14.04, NOT 14.05)
4. **Open Media Player** → open the MKV
5. **If it works:** PS4 reboots into HEN
6. **If it doesn't:** try the next MKV. Repeat until one hits the correct ASLR base.

## What you do NOT need

- No TCP listener (that was for diagnostics only)
- No network
- No DLNA
- No "running" the PS4 in any special mode
- No patching the PS4 filesystem beforehand

## What CAN go wrong

| Symptom | Cause |
|---------|-------|
| PS4 plays the MKV normally, nothing happens | Wrong ASLR base. Try next MKV. |
| PS4 crashes / reboots to PS UI | Partial hit — ROP fired but LSTAR patch failed. MSR offset may be wrong for your console. |
| PS4 shows "unsupported file" | MKV container is malformed. Regenerate. |
| HEN doesn't load after successful exploit | `hen1404.bin` missing from USB root, or wrong filename. |   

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

## What's in the repo

| Path | What it is |
|---|---|
| `serve/` | The deployable: `server.py`, `index.html`, JS files |
| `serve/afterglow-g.js` | Kernel-stage JS. Contains ROP gadgets, syscall stubs, HEN hook logic. **This is where the magic numbers live.** |
| `serve/jb-g.js` | Userland exploit stage (WebKit heap grooming, type confusion) |
| `serve/ps4_offsets.js` | All firmware-specific offsets (libkernel, WebKit, kernel structures) |
| `serve/server.py` | HTTP server. Serves the exploit page + MKV files on port 8080 |
| `OOBmpVorbis/` | MKV generators (Vorbis track corruption → OOB write) |
| `hen-installer/` | HEN installer C source (for when the kernel stage works) |
| `hen-kpayload/` | Kernel payload C source (compiled into installer) |

---

## Becore: what it actually is

Becore is **userland**, not a kernel process. It has:

- **An 11 MB "door"** — the shared mapping between the media app (userland)
  and becore. This is where the MKV data lands before becore's parser reads it.
- **A 657.3 MB "heap"** — becore's total process footprint. The decoder object,
  the spray blobs, and the vtable all live here.

The OOB write corrupts the decoder object inside this 657.3 MB heap. The fake
vtable (your spray) also lives here. The `call rbx` gadget is in becore's
`.text` — a separate region you need the base for.

**The spray location is NOT known.** The 128-file sweep confirmed a spin at a
specific address, but that address is the *heap* location of the spray blob,
not a stable base. It moves with ASLR (bounded, ~1–16 MB roll on warm restart).
You need `BECORE_BASE` (the `.text` base) to compute the gadget address. The
spray address is a separate, unknown variable.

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

```bash
# On your PC:
cd serve/
python3 server.py
# Serves on port 8080

# On your PS4:
# Open browser → navigate to http://<your-pc-ip>:8080/<key>
# The JS will read libkernelBase, verify magic numbers, display addresses.
# Screenshot the 30-second pause for the address readout.

How to run the OOB MKV (when you have BECORE_BASE)
# Generate the exploit MKV (you need BECORE_BASE):
python OOBmpVorbis/ps4-mediaplayer-jailbreak/subdivGen.py <BECORE_BASE> exploit.mkv

# Serve the MKV via the same HTTP server:
# PS4 Media Player → open the MKV from your server
# If BECORE_BASE is correct: shellcode → TCP callback to your PC on port 9091
# If wrong: spin (no callback) or CE (clean exit)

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
