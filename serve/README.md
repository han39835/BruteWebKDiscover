# 14.04 WebKit — PS4 firmware 14.04 ready

> PlayStation 4 firmware **14.04** jailbreak — WebKit RCE + kernel r/w chain (14.04 primary)

**Primary target:** 14.04  
**Fallback:** 14.02 (offsets + hen1402_184.bin)

---

## Status

| Stage | Status |
|---|---|
| WebKit UAF (Math.expm1) | PASS |
| Kernel read primitive | PASS |
| Kernel patch preflight | PASS (14.04 tables) |
| dipsw spray / UAF | in progress |
| uid 0 + RWX mmap | pending |

---

## Supported firmware

| Firmware | Support |
|---|---|
| **14.04** | primary — K_1404, BOOTSTRAP_1404, hen1404.bin |
| 14.02 | fallback — hen1402_184.bin |

UA detection in `afterglow-g.js` selects K offsets + bootstrap + payload automatically.

---

## Usage

### Self-host

Python 3.10+

```bash
python server.py 8080
```

Open the printed URL on the PS4 browser (FW 14.04).

Optional Cloudflare tunnel:

```bash
set CF_TUNNEL=https://your-tunnel.trycloudflare.com
python server.py 8080
```

Windows: run `START_HEN_1404.bat`

### GitHub Pages

Host the folder static; ensure both `hen1404.bin` and `hen1402_184.bin` are served.

---

## Files

| File | Purpose |
|---|---|
| `afterglow-g.js` | Main exploit chain (WebKit → kernel r/w) — 14.04 path |
| `core.js` | WebKit exploit primitives |
| `jb-g.js` | Jailbreak payload dispatcher |
| `sp_hx_krw.js` / `sp_hx_tables.js` | Kernel r/w spray |
| `ps4_offsets.js` | Firmware offset tables (14.04 block present) |
| `patchset.bin` | Kernel patch blob |
| `hen1404.bin` | HEN payload for 14.04 |
| `hen1402_184.bin` | HEN payload for 14.02 / fallback |
| `server.py` | Exploit HTTP host (no external prepare_hen required) |

---

## Credits

- Afterglow exploit chain — well0nez  
- Kernel offset research — yxbxO  
- 14.04 port — iDntUseModz / PhantomHEN  

For research on hardware you own.
