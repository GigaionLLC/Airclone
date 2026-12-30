# Apple engines: the measured proof

The Mac App Store, iPhone and iPad apps carry four rclone engine libraries (1.76.1, 1.75.2,
1.74.4 and 1.73.5); only the chosen one is opened at start. These are the numbers from
[`engine-versions-proof.yml`](../../.github/workflows/engine-versions-proof.yml), run
52840983838 on commit `2237d226` (2026-12-30). Five starts in a row in each environment
chose `1.76.1 -> 1.75.2 -> 1.74.4 -> 1.73.5 -> 1.76.1`; every start held all four
libraries, listed 20 files and copied them equal.

## Start time and memory

### iPhone simulator only

These five starts ran on an iPhone iOS Simulator in a debug build of
`app/tool/engine_proof_main.dart`. **Simulator memory is not comparable with a phone**:
the reading is the simulator process and is noisy (v1.75.2 shows a lower reading after
the engine started than before). Do not use this table for phone memory limits.

| chosen | start | RSS before (MB) | RSS at start (MB) | change (MB) | RSS after list+copy (MB) | in-app rc methods |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| v1.76.1 | 0.277 s | 500 | 524 | +24 | 533 | 91 |
| v1.75.2 | 0.343 s | 545 | 534 | -11 | 543 | 95 |
| v1.74.4 | 0.248 s | 548 | 575 | +27 | 584 | 92 |
| v1.73.5 | 0.227 s | 550 | 574 | +24 | 583 | 91 |
| v1.76.1 again | 0.243 s | 550 | 579 | +29 | 587 | 91 |

Starts took 0.227-0.343 s on the simulator.

### Mac App Store build: sandboxed on the CI Mac

| chosen | start | RSS before (MB) | RSS at start (MB) | change (MB) | RSS after list+copy (MB) | in-app rc methods |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| v1.76.1 | 6.183 s | 101 | 143 | +42 | 145 | 86 |
| v1.75.2 | 5.513 s | 100 | 144 | +44 | 146 | 84 |
| v1.74.4 | 5.062 s | 100 | 142 | +42 | 144 | 81 |
| v1.73.5 | 5.216 s | 100 | 142 | +42 | 144 | 80 |
| v1.76.1 again | 5.537 s | 100 | 146 | +46 | 149 | 86 |
| current-version-only copy | 5.577 s | 97 | 146 | +49 | 148 | 86 |

Opening the chosen engine added 42-46 MB RSS (mean 43.2 MB), and the list and copy
added 2-4 MB more. The same app with only the current dylib started in 5.577 s and
added 49 MB, inside the same range: the unopened libraries add no measurable start
time or resident memory.

## Sizes

### iPhone and iPad: unsigned device archive

Measured on the Release device archive (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`,
the app's own main), zipped as `Payload/Runner.app` with `zip -qry9`:

| | bytes | MiB |
| :--- | ---: | ---: |
| IPA with every version (unsigned) | 114,976,211 | 109.6 |
| IPA with the current version only | 48,633,740 | 46.4 |
| added by the three older engines | 66,342,471 | 63.3 |
| unpacked app with every version | 323,664 KiB | 316.1 |

Per engine framework binary (`size -m` `__TEXT` bytes, file size, `gzip -9` bytes):

| framework binary | `__TEXT` (bytes) | size (bytes) | gzip -9 (bytes) |
| :--- | ---: | ---: | ---: |
| `RcloneEngine_1_73_5` | 50,429,952 | 63,062,992 | 21,242,399 |
| `RcloneEngine_1_74_4` | 51,216,384 | 64,045,664 | 21,579,921 |
| `RcloneEngine_1_75_2` | 56,098,816 | 69,829,984 | 23,400,630 |
| `RcloneEngine` (1.76.1) | 57,278,464 | 69,938,112 | 23,448,986 |

The three older binaries' gzip sizes add to 66,222,950 bytes, within 0.2% of the
66,342,471-byte IPA difference. All four `__TEXT` segments total 215,023,616 bytes,
well under Apple's 500 MB executable limit.

### Mac App Store build

| dylib | size (bytes) | gzip -9 (bytes) |
| :--- | ---: | ---: |
| `librclone-1.73.5.dylib` | 149,349,712 | 50,772,861 |
| `librclone-1.74.4.dylib` | 151,569,648 | 51,544,079 |
| `librclone-1.75.2.dylib` | 164,755,008 | 55,671,419 |
| `librclone.dylib` (1.76.1) | 165,779,824 | 56,009,298 |

| app | unpacked | zipped (`ditto -c -k --keepParent`) |
| :--- | ---: | ---: |
| every version | 723,828 KiB | 259,643,631 B |
| current version only | 269,060 KiB | 100,648,312 B |
| added | 454,768 KiB | 158,995,319 B (151.6 MiB) |

## What these numbers do not say

- **Phone and tablet memory and start time were not measured.** These results are from
  the iOS Simulator on an iPhone; a real iPhone or iPad has not run this build.
- **Store-processed sizes were not measured.** The IPA is unsigned and the Mac app is a
  CI test-signed build; Apple re-signs and may thin what it delivers.
- The `airclone-ios-unsigned` artifact of run 52845909196 could not be read without a
  GitHub sign-in: its download answered HTTP 401 and the job page says "Sign in to view
  logs". Its public metadata gives a 47,957,008-byte artifact zip; the contents were not
  measured.
