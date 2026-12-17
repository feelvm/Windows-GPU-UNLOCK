# RTX 3060 Laptop (10de:2560) port — working notes

Target machine: **Lenovo Legion 5 17ACH6H (`82JY`)**, BIOS `GKCN65WW`,
Ryzen 7 5800H (iGPU currently disabled by firmware: no `1002:` device on PCI),
**RTX 3060 Laptop GPU `10de:2560` / subsystem `17aa:3a81`**, GA106M, **6 GiB**,
VBIOS `94.06.13.40.81`, bus `01:00.0`, Windows 11 Enterprise 26300, driver `621.47`.
The internal 1920x1080@144 panel is driven by the RTX itself (discrete/dGPU mode).

Status: **phase 1 — read-only probe capture.** Nothing here authorises a write to the GPU yet.

| Phase | What | State |
|---|---|---|
| 0 | Toolchain (LLVM 20.1.8), 5 firmware assets, stock tests | done (local only, ignored by git) |
| 1 | Admit `10de:2560` to the generic read-only probe + envelope; build probe | **done, needs 2 cold USB boots** |
| 2 | Add this laptop's `nvgop` hash + laptop console/EDID/ownership guards to the generator | pending captures |
| 3 | Generate local profile, 22 host jobs, build USB unlock package | pending |
| 4 | One supervised unlock boot, benchmark, compatibility report | pending |

## What this branch changes (vs upstream `main` 482596e)

- `internal-boot/boot/probe.c`: the generic probe's `ProbeEnvelope` deep-read identity list now includes `0x256010deU`.
- `internal-boot/unlock/gpu-family.h`: GA106 admits the exact `10de:2560` + `0x1800` MiB tuple next to `10de:2504` + `0x3000`.
- `research/profile/proven.json`: `256010de` added to `probe_device_ids`; GA106 `pci_memory` gains `"256010de": ["1800"]`, citing issue #144
  (Dell G15 5511, same `10de:2560` / `0xb76000a1` / 6144 MiB, reported local clean unlock + Windows return + ~1.9x FP16/BF16 GEMM).
- Tests updated: `test_family_admission.py`, `test_local_topology.py` (synthetic nvgop version for `2560` is `60010`), `test_gpu_families.py`, `test_probe_generic.c`.
- The `nvgop` version/hash for this Lenovo VBIOS is **not known yet** — it is read by the probe in phase 1 and added in phase 2.

Checks run: `python -I -m unittest discover -s research/profile -p "test_*.py"` (136 tests OK),
`internal-boot/unlock/tests/test_gpu_families.py --clang <llvm>\clang.exe` (13 tests OK),
`internal-boot/boot/test-diagnostic.ps1 -Clang <llvm>\clang.exe` (all probe host checks OK).

## Built probe

`internal-boot/boot/build/probe-generic/BOOTX64.EFI` — 32,256 bytes,
SHA-256 `2ab9235bedb6dc932cdcd2f65cfaa0612cfb2e91ebba2957758fc5e81c3e8a77`,
bus mode `auto`, Windows ESP GUID pinned to `{3e6b4d10-ac6b-428c-950d-4344866d36b6}` (this machine's ESP).
It is read-only: PCI config reads, 16 BAR0 register reads, 1 MiB PROM read + hash/dump, loaded-image dumps,
then chain-loads Windows Boot Manager from the ESP. No GPU writes, no firmware variables.

Rebuild (the ESP GUID is this machine's; `Get-Partition | Where-Object IsSystem | Select Guid`):

```powershell
$llvm = 'C:\Users\feel\AppData\Local\Temp\opencode\tools\clang+llvm-20.1.8-x86_64-pc-windows-msvc\bin'
powershell -NoProfile -ExecutionPolicy Bypass -File .\research\profile\build-probe.ps1 `
  -WindowsEspGuid '{3e6b4d10-ac6b-428c-950d-4344866d36b6}' -Clang "$llvm\clang.exe" -LldLink "$llvm\lld-link.exe" -Python python
```

## What you (the operator) need to do

### Before the first boot

1. **BitLocker**: in an elevated PowerShell run `manage-bde -status C:`. If protection is on, have the recovery key at hand and
   suspend it across the capture boots: `Suspend-BitLocker -MountPoint "C:" -RebootCount 0` (and `Resume-BitLocker` when done).
   (Secure Boot will be turned off, which changes the TPM measurements.)
2. **BIOS**: disable Secure Boot (F2 at boot → Security → Secure Boot → Disabled). Keep UEFI boot, CSM/Legacy off.
   **Do not change the graphics mode** (leave the laptop in the current discrete/dGPU mode, iGPU off) during captures and unlock boots.
3. **USB stick**: a FAT32 stick, USB bus, not the system/boot disk, 64 MB+ free. (A small FAT32 partition on the USB HDD works too.)
   Plug it in, note its drive letter (e.g. `E`), then:

```powershell
# Repo root: C:\Users\feel\.t3\scratch\2026-12-17-https-github-com-windows-gpu-0747087d
# (`.\laptop\stage-probe.ps1` is relative to that folder; run `cd` there first, or use the absolute path.)
& 'C:\Users\feel\.t3\scratch\2026-12-17-https-github-com-windows-gpu-0747087d\laptop\stage-probe.ps1' -Drive E
```

### Capture (twice, each after a FULL shutdown)

4. Full shutdown: `shutdown /s /t 0` (not Restart — Fast Startup is already off: `HiberbootEnabled=0`).
5. Power on, press the Lenovo boot-menu key (F12), choose the **USB UEFI** entry.
   Expected: brief console text ("GPU console diagnostic only…"), progress, then Windows starts normally (or returns to the boot order).
   The stick gets `RTX3090-UNLOCK\DIAG00.TXT`, `PROM.BIN`, `IMG00..nn.BIN`.
6. Full shutdown again, boot the stick the same way once more → `DIAG01.TXT` (PROM/IMG are rewritten with the same content).
   If a boot misses (no `capture-complete=1`), just do another full-shutdown boot; the probe picks the next free `DIAGnn.TXT`.
7. Plug the stick back into Windows and run:

```powershell
& 'C:\Users\feel\.t3\scratch\2026-12-17-https-github-com-windows-gpu-0747087d\laptop\collect-captures.ps1' -Drive E
```

   This copies the complete `DIAGnn.TXT` files and the current `IMGnn.BIN` / `PROM.BIN` into `research/profile/local/capture/` (git-ignored).

Then stop: phase 2 starts from those files.

## Expected shape of phase 2 (from issue #144, the Dell G15 5511 with the same GPU)

- The captured `nvgop` version + `.text` hash (e.g. `60010` or another `600xx`; the Dell was `6000d`) must be added to `proven.json`
  and `firmware-profile`-style pins; `make-profile.py` currently only accepts five reviewed `nvgop` hashes.
- The panel is driven by the target GPU, so the release path needs the target-console variant (the reviewed release detaches the
  console GOP and expects the console elsewhere): `-AllowTargetConsole`-style allowance + direct `bootmgfw.efi` handoff, and a dead
  console is expected after release.
- Laptop firmware driver identities may differ from the reviewed ones: EDID owner (`BY_DRIVER` on `EdidDiscovered`, possibly a
  version-16 driver with a non-MouseFile GUID), `BY_CHILD_CONTROLLER` edges from the single PciIo owner, pathful + pathless GOP
  handles, and possibly a non-AMI console text/GOP driver GUID. Each is a guard in `make-profile.py` (`analyze`) to review against
  the actual capture — do not relax blindly.
- If the capture shows PCI `COMMAND` without memory decode (`cfg[1] & 2 == 0`) or `BME` set, the probe's deep read is refused
  (inventory only). The Dell G15 had `COMMAND=0x0000`; this Lenovo probably has MEM on because `nvgop` drives the panel — the
  DIAG tells. If it is 0, a reversible memory-decode pre-step (like #36/#219) is needed.

## After the unlock works

- Report with a compatibility issue (profile.json values, boot log, benchmark) — never the PROM or driver images.
- Unlock is volatile: reboot/sleep reverts it; re-run the USB stick per boot; laptops can also lose it if the dGPU runtime-powers
  down (RTD3), see the keep-alive scripts in Dorlander/rtx3070-laptop-gpu-unlock.
