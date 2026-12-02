# Twitch 32.3 native frontend port

## Identity and recovery

The last device-confirmed 32.2 source is `0e55539f2e8ce75bd7f37357327e32975f9710b1`. The pending chat inset correction, 20-degree first-chatter badge and system Picture in Picture implementation were preserved separately at `c5c3b00e727d7f61786f4175b299323fafdbaf17` before donor migration. Those new changes have no physical-device result yet. Published history and the local 32.2 donor are retained.

The new admission target is Twitch 32.3, bundle `tv.twitch`, build `263300305312515369`, minimum iOS 16.4. Donor SHA-256: `5d65b98bf493dedae7b39f4827d178a832d66ee0107f92325636a3cfcfe79d1e`. The exact image identities and original HBC hash are pinned in [the donor contract](../../native/twitch32.json). Donor-dependent inspection and assembly remain local; Apple CI receives owned component sources only.

## Native boundaries

Exported Swift services were resolved from the new images; Objective-C selectors retain checked method encodings and exact entry prefixes. The profile query removed `includeChannelSafetyStatus`. Its initializer now consumes the country String nullable in x6/x7 and the viewer-state Bool nullable on the stack, with the metatype in x20. The adapter removes the obsolete Bool argument. The donor-executed allocator fixture verifies an 81-byte object, the exact stored argument offsets and the returned instance. The generated Clang ABI fixture separately checks the caller lowering. Country remains nil and viewer state remains explicitly enabled.

The cursor value witness was matched by its unique size/stride/flags and unchanged enum witness functions. Actual feed, content-label and profile getter fixtures were relocated to the new donor and executed under the host ARM64 emulator. No new Swift layout or witness behavior is inferred from a type name.

## Runtime observations

React and Hermes executable sections changed substantially in 32.3. All 25 observations remain present; private entries were relocated through inspected callers, Objective-C identity, exported symbols, code comparison and vtables. In particular, the Hermes factory's API vtable resolves to the runtime constructor at `0x2b610`; implementation allocation at `0x2d5d0` calls `0x19bfdc`, which calls the engine probe at `0x19c04c` -> `0x19c4d8`. A donor test checks these relationships. Existing startup/deferred factory, bundle delegate and worklet-to-Hermes call relationships remain admission requirements.

Probe trampolines assemble in both native and original-startup modes. Safe instruction prefixes, writable monitor slots and image identities remain checked before packaging. The permitted native holder singleton remains distinct from guarded RN/Hermes creation. Previous 32.2 positive-control calibration does not establish observation on the new probe contract: repeat the development-only original-UI cold launch on the device, followed by the automatic return to native.

## Validation and remaining work

All 187 Ubuntu tests passed, covering host code, generated ARM64 ABI, exact 32.3 donor admission, negative ABI admission, native value witnesses/getters and both instrumentation launch modes. These are host and binary-inspection results. The PiP fixture uses an AVKit stand-in to check reuse of the existing player without another source request; it does not establish system PiP operation. Apple compilation, all nine mandatory simulator coordinate gates, component receipts and verification are still required. Local packaging follows a successful Apple build; no 32.3 IPA or device success is claimed here.

For device acceptance, repeat authenticated launch/restoration, profile Home/About and panels, follows/refresh, muted previews, theatre takeover, chat/send and quality settings. Check the chat gutter while controls and keyboard change, the first-chatter badge, and automatic external PiP on backgrounding from theatre and MiniPlayer. Return to the app must restore inline ownership of the same player; paused playback, preview-only playback, account loss and unsupported PiP must retain their safe suspension/teardown behavior. Confirm zero guarded runtime counts after playback and lifecycle changes, with matching positive-control observations and no instrumentation failures. Keep the previous working 32.2 IPA until acceptance succeeds.

## Apple validation and local IPA candidate

[Codemagic build 6b0f8f037db6af2a27666441](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0f8f037db6af2a27666441) passed for `a5979ab4fca933872928cdf0208811d5052a0c5c` on the M2 runner with Xcode 26.6 (17F113), Swift 6.3.3, and iPhoneOS SDK 26.5. All nine mandatory simulator coordinate tests and the playback fixture passed, including the simulated PiP handoff. Component verification and the Apple-compiled ABI checks passed again on Ubuntu.

- Component archive SHA-256: `3229f5785153783cb87cc5c1e30914a90b5f1251778c0dd798fae90b0d7dbd82`.
- Component manifest SHA-256: `7bf39236c7622e181ae083a63227395d9aa856ab7e9492566b2cd90584d81161`.
- Native proof ID: `23eb34a60a5309cf79706cc32fbf4b19680dc69c73161608dc86207588a38900`.

Local assembly verified 148 Swift ABI entries, all 25 runtime probes, the unchanged original HBC, and all retained donor entries. The package passed a ZIP integrity test. The native IPA and its `artifacts.json` manifest are in `artifacts/native-frontend/twitch-32.3-a5979ab/device/` outside the repository. `StreamsideNativeProof-Twitch32-native.ipa` is 198,510,074 bytes with SHA-256 `64beb5d83ccf05e05409edd190153720aad2f611271266dcb5744a4632295413`. The source and packaging revisions match the successful Apple run. Feather signing and physical-device validation remain pending.
