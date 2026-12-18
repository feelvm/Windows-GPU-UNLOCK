# RTX 3060 Laptop (10de:2560) port — working notes

Target machine: **Lenovo Legion 5 17ACH6H (`82JY`)**, BIOS `GKCN65WW`,
Ryzen 7 5800H (iGPU disabled by firmware: no `1002:` device on PCI),
**RTX 3060 Laptop GPU `10de:2560` / subsystem `17aa:3a81`**, GA106M, **6 GiB** (`0x1800` MiB),
VBIOS `94.06.13.40.81`, bus `01:00.0`, Windows 11 Enterprise 26300, driver `621.47`.
The internal 1920x1080@144 panel is driven by the RTX itself (discrete/dGPU mode).

| Phase | What | State |
|---|---|---|
| 0 | Toolchain (LLVM 20.1.8), 5 firmware assets, stock tests | done (local only, ignored by git) |
| 1 | Admit `10de:2560` to the probe + envelope; build probe; 2 cold USB captures | **done** (DIAG00/DIAG01 in `research/profile/local/capture`) |
| 2 | Generator + splitter-console topology (ConPlatformDxe / GraphicsConsoleDxe / ConSplitterDxe) | **done** (commit `b0b7b1b`) |
| 3 | Local profile `LOCAL-256010de-3a8117aa-f8b2cab4`, 22 host jobs pass, USB package built & staged on F: | **done** |
| 4 | Supervised unlock boot + benchmark + compatibility report | **run 2 (wrapper `a80a4faf…`, 01:43) SUCCEEDED: clean transaction, Windows booted, FP16 tensor ≈ 59 TFLOPS @ ~2.08 GHz (≈ unlocked full rate)**; stock baseline + upstream report pending |

## What the captures showed (2026-12-17)

- `seg=0 bus=1 dev=0 fun=0`, `cfg[1]=0x00100003` (IO+MEM on, BME off), class/rev `030000a1`, BAR0 `0xd0000000`, subsystem `3a8117aa`.
- Cold state: chip `0xb76000a1` (GA106), memory `0x1800` (6144 MiB), `gfw=0x8b8f/0x3ff/0x10`, WPR2 0, PLM `0xffffff8f`, `SS0=0x05220014`, `SS1=0x7` (power-on state).
- `PROM.BIN` sha256 `f8b2cab4…3e552`; `nvgop-ga1xx` version `0x6000a`, image `0x2be40`, `.text` sha256 `8924ba48…0b276` — the already-reviewed `6000a` hash (issue #102).
- Two GOPs: pathful RTX child `0xb5650b18` (GOP/TextOut/EdidDiscovered) + pathless `ConsoleOutHandle` `0xb57c9598` with a **non-zero mirrored framebuffer**.
- Active owners on the RTX child: TextOut `BY_DRIVER` = **ConPlatformDxe** (`51ccf399…`, 0x1b80, v0xa, Stop +0x880);
  GOP `BY_DRIVER` = **GraphicsConsoleDxe** (`cccb0c28…`, 0x5e00, v0xa); ConsoleOut device (`d3b36f2c…`) `BY_DRIVER` + `BY_CHILD`→console = **ConSplitterDxe** (`408edcec…`, 0x8a20, v0xa).
  No `BY_DRIVER` EDID owner (`GU_NO_EDID_DRIVER=1`).
- On the second boot the Gfx and ConSplitter binding `Stop` pointers were both `0xc9a5dce4` (outside their images), while the first boot had normal in-image pointers: these two Stop offsets are not pinned (checkStop=0).

## Commits on branch `laptop-2560-6gb`

- `3b9cd3e` probe: deep-read `10de:2560` in the generic probe.
- `fb96d02` profile: admit the GA106 `2560` / `0x1800` MiB tuple.
- `ab417d7` laptop: staging/collection helpers and notes.
- `799fe09` profile: allow reviewed `nvgop 6000a` on the `2560` tuple (per-card `pci_nvgop`).
- `b0b7b1b` headless: EDK2 ConSplitter console support (generator, prepare/release/policy, fixtures/mocks).
- `d80aae0` laptop: absolute paths in README commands.

New defines emitted by `make-profile.py` for this topology: `GU_LOCAL_CONSOLE_SPLITTER 1`,
`GU_CONSOLE_TEXT_FILE_INITIALIZER`, `GU_CONSOLE_GFX_FILE_INITIALIZER`,
`GU_CONSOLE_SPLITTER_FILE_INITIALIZER`, `GU_CONSOLE_SPLITTER_PROTOCOL_INITIALIZER`,
`GU_CONSOLE_SPLITTER_SIZE`, `GU_CONSOLE_SPLITTER_VERSION`; `GU_CONSOLE_GFX_STOP` is 0 (unpinned).

## Checks run

- `python -I -m unittest discover -s research/profile -p "test_*.py"` — 136 tests OK.
- `internal-boot/unlock/tests/test_gpu_families.py --clang <llvm>\clang.exe` — 13 tests OK.
- `internal-boot/boot/test-diagnostic.ps1 -Clang <llvm>\clang.exe` — probe host checks OK.
- `research/profile/check-compatibility.py research/profile/local/capture` — `candidate` (observations/images/prom pass).
- `research/profile/test-profile.ps1 -Assets .\assets -Clang <llvm>\clang.exe` — **all 22 host jobs pass**; wrote `research/profile/local/test-results.json`.
- Fixed-profile wrapper/handoff syntax builds for H610M / B660PLUS / B650M / B660M OK.

## Rebuild the local profile and package

```powershell
$llvm = 'C:\Users\feel\AppData\Local\Temp\opencode\tools\clang+llvm-20.1.8-x86_64-pc-windows-msvc\bin'
$repo = 'C:\Users\feel\.t3\scratch\2026-12-17-https-github-com-windows-gpu-0747087d'
cd $repo
python -I research\profile\make-profile.py research\profile\local\capture research\profile\build\fwsec-locate.exe
powershell -NoProfile -ExecutionPolicy Bypass -File .\research\profile\test-profile.ps1 -Assets .\assets -Clang "$llvm\clang.exe" -Python python
powershell -NoProfile -ExecutionPolicy Bypass -File .\research\headless\build-usb.ps1 -WindowsEspGuid '{3e6b4d10-ac6b-428c-950d-4344866d36b6}' -HardwareProfile local -Clang "$llvm\clang.exe" -LldLink "$llvm\lld-link.exe" -Python python
```

`stage-usb.ps1 -Drive F -Assets .\assets` must run **elevated** on this machine: after the first reboot Windows
hides the ESP-typed FAT32 partition (`GPUUNLOCK`, disk 2 partition 3, 1 GiB) from non-admin sessions
(`Get-Volume` does not list it and `F:\` is access-denied), while the firmware still sees it as `USB HDD: GPUUNLOCK`.

## Unlock boot (phase 4, operator)

1. Secure Boot stays **off**; graphics mode stays discrete/dGPU-only. If BitLocker was suspended, keep it suspended
   (`Suspend-BitLocker -MountPoint "C:" -RebootCount 0`) and keep the recovery key.
2. **Full shutdown** (`shutdown /s /t 0`). Power on → **F12** → **USB HDD: GPUUNLOCK**.
3. Expected sequence: "SINGLE RTX HEADLESS UNLOCK" banner (5 s Esc window) → read-only cold check → screen text stops
   updating at `pre-release-cold-ss0` → console drivers detached, GPU display child + ConSplitter virtual console removed →
   nvgop released + FLR/unlock → child autoloads (3 s Esc window) → Windows Boot Manager started directly, no reset.
   The panel is dark/static during the unlock; Windows' NVIDIA driver re-initializes the display (~15–30 s).
4. If the screen stops with `STOP` / nothing happens for > 1 min: hold power, power off, remove the stick and boot Windows
   normally. Never retry in the same power session (the unlock is volatile; a full power cycle restores stock state).
5. Back in Windows, copy the whole `RTX3090-UNLOCK` folder off the stick (elevated shell) before re-staging; logs:
   - wrapper: `HLSnnnnnn.TXT` (prepare/release stages, `detach-*`, `verify-*`, `windows-*`)
   - child: `AUTOnnnnnn\REPORT.TXT` (`FINAL status=… stage=… attempted=1 driver_release=1 clean=1`, selectors `SS0=88888888 SS1=8`).
6. Measure stock vs unlocked with a cuBLAS/torch 4096 GEMM (FP16/BF16/TF32/FP32), e.g. the scripts in
   `Dorlander/rtx3070-laptop-gpu-unlock` or `docs\BENCHMARK.en.md`.

Expected on this GPU class (Dell G15 #144, same `10de:2560`): FP16/BF16 GEMM ≈ 1.9–2×, TF32 ≈ +68 %, FP32/bandwidth flat.
This Legion's 130 W limit may cap the gain below 2×. Sleep/reboot reverts the unlock; the dGPU idle power-down (RTD3)
can revert it too (keep-alive scripts exist in `Dorlander/rtx3070-laptop-gpu-unlock`).

## Run 1 (2026-12-18 00:57, wrapper `0b6ad2de…`) — stalled in prepare, diagnosed

Stick log `HLS000000.TXT` (copied to `C:\Users\feel\AppData\Local\Temp\opencode\stick-logs`):

```text
pre-release-cold-check status=0
gpu-console-graph-v1 … capture-complete=1          (first graph, 650 handles)
console-prepare-preflight status=0                  Displays + Snapshot + Consumers + Alive all passed
detach-rtx-textout-intent status=0
detach-rtx-textout-return status=0                  DisconnectController(RTX child, ConPlatformDxe) returned SUCCESS
detach-textout-verified status=0x8000000000000006   EFI_NOT_READY: graph mismatch -> FullRelease failed -> Stop() hangs
```

Diff of the two captured graphs (before / after that call): exactly three edges disappeared —
`(Rtx, TextOut, ConPlatformDxe, BY_DRIVER)`, `(Rtx, ConsoleOutDevice d3b36f2c, ConSplitterDxe, BY_DRIVER)`
and `(Rtx, ConsoleOutDevice, ConSplitterDxe, BY_CHILD→console)`; `d3b36f2c` was also uninstalled from the
RTX child. So stopping ConPlatformDxe uninstalls the ConsoleOut device protocol, and the firmware
disconnects ConSplitterDxe from the RTX child in the **same stage 1**. No GPU write/unlock happened
(failure was before any release), so the machine stayed stock; `Stop()` just spins (why it "stalled").

Fix (`da8403f`): `prepare-console.c Removed()` expects the ConSplitter edges to disappear at stage 1
for `GU_CONSOLE_SPLITTER`; `full-release.c` preflight expects zero active edges on the child again
(splitter block in `FullConsumers`/`FullExpected` reverted); mocks simulate the cascade. All 22
local-profile host jobs pass again. New wrapper `a80a4faf…`, child unchanged `ec1c68b6…`.
Staging the new wrapper on F: needs an elevated copy (`stage-usb.ps1`); F: is hidden from non-admin sessions.

## Run 2 (2026-12-18 01:43, wrapper `a80a4faf…`) — SUCCESS

Stick logs: `HLS000001.TXT` (wrapper) and `AUTO000000\REPORT.TXT` (child), copied to
`C:\Users\feel\AppData\Local\Temp\opencode\stick-logs`.

Wrapper events (all `status=0`): `console-prepare-preflight` → `detach-rtx-textout-*` + verified →
`detach-rtx-graphics-console-*` + verified → `stage2a-success` → `headless-console-pre-release-verification` →
`headless-display-child-consumers-preflight` → `no-edid-driver-on-this-firmware` → `nvidia-code-profile` →
`full-release-preflight` → `detach-nvidia-*` + `nvidia-detach-verified` → `pci-decode-restore-result` →
`full-release-ready-for-original-unlock` → `full-preparation-result` → `automatic-unlock-start-Esc-cancels` →
`original-unlock-return` → `full-windows-start` → `windows-preclose-verify-begin` → `verify-complete` →
`windows-close-files-next-then-final-verify-and-StartImage`.

Child (`AUTO000000\REPORT.TXT`, key lines):

```text
cold state: chip=0xb76000a1 plm=0xffffff8f gfw=0x8b8f/0x3ff/0x10 WPR2_HI=0 SS0=0x5220004 SS1=0x7
entry selectors: latched_once=1 SS0=0x5220004 SS1=0x7 SS0target=0x88888888 SS1policy=full SS1target=0x8
FWSEC fuse: raw=0x3 version=2 ; FWSEC signature selection: versions=0x7 fuse_version=2 sig_bytes=384
Bus Master enabled: command=0x7 attributes=0x700 matched=1
selector intent: SS0target=0x88888888 SS1entry=0x7 SS1target=0x8 (one SS1 write)
pre-FLR selectors: ss0=0x88888888 expected=0x88888888 ss1=0x8 expected=0x8
PCIe FLR returned: result=0
post-FLR SEC2 reset released, GSP halted, BME=0 pending=0 WPR2=1ffffe00:00000000 SS0=88888888 SS1=00000008
restore PCI command: actual=0x3 original=0x3 mask=0x6
transaction result=0 containment=0 started=1 quiesced=1 fault=0 retained=0 maps=0 FLR=1
FINAL status=0 stage=transaction attempted=1 driver_release=0 clean=1
```

Windows booted at 01:43:06 (same power session, no reset). In that session:

- `dorlander/tensor_bench.py` (CUDA Driver API FP16 `mma.sync.m16n8k16`, f32 accumulate, 30 SMs):
  **58.6 / 59.0 TFLOPS**, SM clock sampled ~2077–2092 MHz, ~89–94 W, ~63 °C.
  Per SM per clock: 59.0e12/(30 × 2.085e9) ≈ 943 FLOP/clk/SM ≈ the unlocked full issue rate
  (3070 Laptop reference: ~897 unlocked @1500, ~500 locked). Locked at 2.08 GHz would be ≈ 30 TFLOPS.
- `torch`/`numpy`/`nvcc` are not installed on this machine; the bench uses only `nvcuda.dll` + Python ctypes.

Next: rerun the same bench after a normal stock boot for an on-machine before/after pair (expected locked ≈ 25–30 TFLOPS),
then file the compatibility report (profile.json values, HLS/AUTO logs, numbers; no PROM/assets).

## Known risks for the first boot (untested paths)

- After `DisconnectController(RtxPci, nvgop)` Insyde's cascade may or may not remove the ConSplitter virtual console
  exactly as modeled. The wrapper's `AmdOnly()` and the child's `GuHeadlessCheck()` for the splitter topology tolerate
  the console disappearing, but if a console-related guard fails the log's stage names the gate (`verify-…`, `display`,
  `console-prepare-preflight`, `headless-display-child-consumers-preflight`, `detach-nvidia-return`, …).
- If the child refuses after the release (e.g. `display` stage), nothing was written to the GPU: power off and boot
  Windows normally; the stick keeps the full log.
- The collector script `laptop/collect-captures.ps1` cannot read `F:\` in a non-admin session (same hidden-ESP issue);
  run it elevated or copy the folder from an elevated shell.
